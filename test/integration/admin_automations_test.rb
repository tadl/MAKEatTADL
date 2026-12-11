require "test_helper"

class AdminAutomationsTest < ActionDispatch::IntegrationTest
  test "anonymous and patron sessions require staff login for every automation action" do
    assert_requires_login
    patron = create_patron
    post consume_dashboard_token_path, params: { token: patron.access_token }
    assert_redirected_to dashboard_path
    assert_requires_login
  end

  test "admins see a count of failed mail without exposing provider details" do
    sign_in_staff(create_staff_user(admin: true))
    job = SolidQueue::Job.create!(class_name: "ApplicationMailDeliveryJob", queue_name: "default", arguments: {})
    SolidQueue::FailedExecution.create!(job: job, error: { message: "Synthetic provider details" })
    get admin_automations_path
    assert_response :success
    assert_select '[role="alert"]', text: /1 email delivery failed/
    assert_not_includes response.body, "Synthetic provider details"
  end

  test "ordinary staff can read the workflow guide but cannot inspect, preview or change admin settings" do
    policy = AutomationPolicy.for_update!
    policy.update!(quote_reminder_enabled: false, auto_abandon_days: 42)
    sign_in_staff(create_staff_user)
    get admin_help_path
    assert_response :success
    assert_select "a[href='#{admin_automations_path}']", count: 0
    assert_select "tr", text: /Quote reminders\s*Paused/
    assert_select "td", text: /After 42 days from completion/

    original = policy.attributes
    get admin_automations_path
    assert_response :forbidden
    post preview_admin_automations_path, params: draft
    assert_response :forbidden
    patch admin_automations_path, params: draft
    assert_response :forbidden
    assert_equal original, policy.reload.attributes
  end

  test "administrators can review defaults and aggregate counts without creating a settings record" do
    job = create_print_job(status_code: "ready_for_pickup")
    job.update_columns(completion_date: Date.current - 10)
    sign_in_staff(create_staff_user(admin: true))
    assert_no_difference -> { AutomationPolicy.count } do
      get admin_automations_path
    end

    assert_response :success
    assert_select "nav a[aria-current='page'][href='#{admin_automations_path}']", text: "Automations"
    assert_select "h1", text: "Automations"
    assert_select "form[action='#{preview_admin_automations_path}'] fieldset", count: 4
    assert_select "input[type='checkbox'][checked]", count: 4
    assert_select "input#automation_policy_lock_version[value='0']"
    assert_select "textarea#automation_policy_quote_reminder_message", text: AutomationMessage.default(:quote_reminder)
    assert_select "p", text: /1 job eligible today under saved settings/
    assert_select "button[data-turbo-confirm][formaction='#{admin_automations_path}']"
    assert_select "th", text: "Patron replies"
    assert_not_includes response.body, job.patron.email
  end

  test "draft preview shows proposed impact and escaped sample wording without persisting or emailing" do
    job = create_print_job(status_code: "ready_for_pickup")
    job.update_columns(completion_date: Date.current - 4)
    sign_in_staff(create_staff_user(admin: true))
    wording = "Example collection & pickup for job {job_id}."
    assert_no_difference [-> { AutomationPolicy.count }, -> { Audited.audit_class.count }, -> { Message.count }, -> { ActionMailer::Base.deliveries.size }] do
      assert_no_enqueued_jobs do
        post preview_admin_automations_path, params: draft(pickup_reminder_days: "3", pickup_reminder_message: wording)
      end
    end

    assert_response :success
    assert_select "p[role='status']", text: /Unsaved preview/
    assert_select "p", text: /1 job eligible today under proposed settings/
    assert_select "textarea#automation_policy_pickup_reminder_message", text: wording
    assert_select "p", text: /Example collection & pickup for job \d+\./
    assert_includes response.body, "Example collection &amp; pickup for job 123."
    assert_equal "ready_for_pickup", job.reload.status.code
    assert_not_includes response.body, job.patron.email
  end

  test "administrator saves timing, switches and wording together and the guide reflects saved values" do
    staff = create_staff_user(admin: true)
    sign_in_staff(staff)
    patch admin_automations_path, params: draft(quote_reminder_enabled: "0", pickup_reminder_days: "10",
      auto_cancel_days: "22", auto_abandon_days: "40", pickup_reminder_message: "Collect job {job_id}.")
    assert_response :see_other
    assert_redirected_to admin_automations_path
    policy = AutomationPolicy.current
    assert_predicate policy, :persisted?
    assert_not policy.quote_reminder_enabled?
    assert_equal 10, policy.pickup_reminder_days
    assert_equal 22, policy.auto_cancel_days
    assert_equal 40, policy.auto_abandon_days
    assert_equal "Collect job {job_id}.", policy.pickup_reminder_message
    assert_equal staff, policy.audits.last.user

    get admin_help_path
    assert_response :success
    assert_select "tr", text: /Quote reminders\s*Paused/
    assert_select "td", text: /After 22 days in Information requested/
    assert_select "a[href='#{admin_automations_path}']", text: "Manage scheduled rules"
  end

  test "invalid timing or placeholders leaves all settings intact on preview and save" do
    sign_in_staff(create_staff_user(admin: true))
    policy = AutomationPolicy.for_update!
    original = policy.attributes
    payload = draft(auto_abandon_days: "5", auto_cancel_enabled: "1", auto_cancel_message: "{unknown}")
    [[:post, preview_admin_automations_path], [:patch, admin_automations_path]].each do |method, path|
      public_send(method, path, params: payload)
      assert_response :unprocessable_content
      assert_select "[role='alert']", text: /later than the first pickup reminder/
      assert_select "textarea#automation_policy_auto_cancel_message", text: "{unknown}"
      assert_select "h3", text: "Example message", count: 0
      assert_equal original, policy.reload.attributes
    end
  end

  test "stale or malformed edits cannot overwrite newer settings" do
    sign_in_staff(create_staff_user(admin: true))
    policy = AutomationPolicy.for_update!
    policy.update!(auto_cancel_days: 21)
    original = policy.attributes
    [[:post, preview_admin_automations_path], [:patch, admin_automations_path]].each do |method, path|
      public_send(method, path, params: draft(auto_cancel_days: 18))
      assert_response :conflict
      assert_select "[role='alert']", text: /updated these settings/
      assert_select "input#automation_policy_auto_cancel_days[value='21']"
      assert_select "input#automation_policy_lock_version[value='#{policy.lock_version}']"
      assert_equal original, policy.reload.attributes

      [nil, "x", ["1"]].each do |version|
        public_send(method, path, params: draft(lock_version: version))
        assert_response :bad_request
      end
      public_send(method, path, params: draft(lock_version: policy.lock_version, auto_cancel_enabled: "sometimes"))
      assert_response :bad_request
      assert_equal original, policy.reload.attributes
    end
  end

  test "preview and save submit buttons work with the rendered form token when CSRF protection is on" do
    sign_in_staff(create_staff_user(admin: true))
    previous = Admin::AutomationsController.allow_forgery_protection
    Admin::AutomationsController.allow_forgery_protection = true
    get admin_automations_path
    assert_response :success
    form = css_select("form[action='#{preview_admin_automations_path}']").sole
    token = form.at_css("input[name='authenticity_token']")["value"]
    save_button = form.at_css("button[formaction]")
    payload = draft(auto_abandon_days: "32").merge(authenticity_token: token)

    post form["action"], params: payload
    assert_response :success
    assert_select "p[role='status']", text: /Unsaved preview/
    post save_button["formaction"], params: payload.merge(save_button["name"] => save_button["value"])
    assert_response :see_other
    assert_redirected_to admin_automations_path
    assert_equal 32, AutomationPolicy.current.auto_abandon_days
  ensure
    Admin::AutomationsController.allow_forgery_protection = previous
  end

  private

  def draft(**changes)
    { automation_policy: { lock_version: "0", quote_reminder_days: "8" }.merge(changes) }
  end

  def assert_requires_login
    get admin_automations_path
    assert_redirected_to admin_login_path
    post preview_admin_automations_path, params: draft
    assert_redirected_to admin_login_path
    patch admin_automations_path, params: draft
    assert_redirected_to admin_login_path
    assert_equal 0, AutomationPolicy.count
  end

  def sign_in_staff(staff)
    auth = OmniAuth::AuthHash.new(provider: "google_oauth2", uid: staff.uid,
      info: { email: staff.email, name: staff.name },
      extra: { id_info: { hd: "example.org", email_verified: true } })
    with_env("GOOGLE_DOMAIN" => "example.org") do
      get "/auth/test/callback", env: { "omniauth.auth" => auth }
    end
  end
end
