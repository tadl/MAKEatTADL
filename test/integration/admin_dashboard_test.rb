require "test_helper"

class AdminDashboardTest < ActionDispatch::IntegrationTest
  setup do
    ensure_base_lookups!
    @staff = create_staff_user(email: "dashboard@example.com")
  end

  test "anonymous visitors must sign in to the dashboard statistics and help" do
    [admin_root_path, admin_stats_path, admin_help_path].each do |path|
      get path
      assert_redirected_to "/admin/login"
    end
  end

  test "each busy panel has independent navigation with total counts" do
    @staff.update!(per_page: 25)
    sign_in_staff(@staff)
    26.times do
      job = create_print_job(status_code: "ready_for_pickup")
      job.conversation.messages.create!(author: job.patron, body: "New question")
    end
    get admin_root_path(pickup_page: 2)
    assert_response :success
    assert_select 'section[aria-labelledby="pickup-heading"] tbody tr', count: 1
    assert_select 'section[aria-labelledby="responses-heading"] li', count: 25
    assert_select 'nav[aria-label^="Responses pages"] a[href*="pickup_page=2"][href*="responses_page=2"]', minimum: 2
    assert_select 'nav[aria-label^="Mentions pages"]', count: 0
  end

  test "dashboard shows ready jobs unread patron replies and only this staff user's mentions" do
    sign_in_staff(@staff)
    job = create_print_job(status_code: "ready_for_pickup")
    message = job.conversation.messages.create!(author: job.patron, body: "Synthetic patron reply")
    Notification.create!(staff_user: @staff, message: message)
    other_job = create_print_job
    other_message = other_job.conversation.messages.create!(author: @staff, body: "Synthetic staff note", staff_note_only: true)
    Notification.create!(staff_user: create_staff_user, message: other_message)

    get admin_root_path

    assert_response :success
    assert_select "a[href='#{conversation_admin_job_path(job)}']", count: 3
    assert_select "a[href='#{conversation_admin_job_path(other_job)}']", count: 0
    assert_select "form[action='#{picked_up_admin_job_path(job)}'][method='post']", count: 1
    ongoing = Status.find_by!(code: "ongoing")
    assert_select "a[href='#{admin_jobs_path(status_id: ongoing.id, scope: 'ongoing')}']", count: 1
    assert_nil message.reload.read_at
  end

  test "administrators retain the pickup button" do
    @staff.update!(admin: true)
    sign_in_staff(@staff)
    job = create_print_job(status_code: "ready_for_pickup")

    get admin_root_path

    assert_response :success
    assert_select "form[action='#{picked_up_admin_job_path(job)}'][method='post']", count: 1
    assert_select "form[data-turbo-confirm] button", text: "Mark picked up"
  end

  test "dashboard respects scanning availability and workflow guide is available to staff" do
    sign_in_staff(@staff)
    PickupLocation.update_all(scanner: false)

    get admin_root_path
    assert_response :success
    assert_select "a[href='#{submit_scan_path}']", count: 0

    get admin_help_path
    assert_response :success
    assert_select "h1", text: "Workflow guide"
    assert_select "h2", text: "Automations"
    assert_includes response.body, "14 days"
    assert_includes response.body, "30 days"
  end

  test "staff pickup confirmations show the final price on the overview and job pages" do
    sign_in_staff(@staff)

    [[{ actual_cost: "12.34", slicer_cost: "9.87" }, "Price: $12.34"],
     [{ actual_cost: "0" }, "Price: $0.00"],
     [{ slicer_cost: "9.87" }, "Estimated price: $9.87 (final price not recorded)"],
     [{}, "Price not recorded"]].each do |attributes, price|
      job = create_print_job(status_code: "ready_for_pickup", attrs: attributes.merge(completion_date: Date.new(2026, 11, 16)))
      [admin_root_path, admin_job_path(job)].each do |path|
        get path
        assert_response :success
        assert_select "form[action='#{picked_up_admin_job_path(job)}']" do |forms|
          assert_equal "post", forms.first["method"]
          assert_includes forms.first["data-turbo-confirm"], price
          assert_includes forms.first["data-turbo-confirm"], "Patron: #{job.patron.name}"
          assert_includes forms.first["data-turbo-confirm"], "Pickup location: Woodmere"
          assert_includes forms.first["data-turbo-confirm"], "Completed: Nov 16, 2026"
        end
      end
    end
  end

  test "staff can find the pickup action for ready scans but not unfinished jobs" do
    sign_in_staff(@staff)
    scan = create_scan_job(status_code: "ready_for_pickup")
    unfinished = create_print_job

    [admin_root_path, admin_job_path(scan)].each do |path|
      get path
      assert_response :success
      assert_select "form[action='#{picked_up_admin_job_path(scan)}'][method='post']", count: 1
    end

    get admin_job_path(unfinished)
    assert_response :success
    assert_select "form[action='#{picked_up_admin_job_path(unfinished)}']", count: 0
  end

  private

  def sign_in_staff(staff)
    auth = OmniAuth::AuthHash.new(provider: "google_oauth2", uid: staff.uid,
      info: { email: staff.email, name: staff.name, image: "https://example.com/avatar.png" },
      extra: { id_info: { hd: "example.com", email_verified: true } })
    with_env("GOOGLE_DOMAIN" => "example.com") do
      get "/auth/test/callback", env: { "omniauth.auth" => auth }
    end
  end
end
