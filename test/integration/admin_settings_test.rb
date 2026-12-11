require "test_helper"

class AdminSettingsTest < ActionDispatch::IntegrationTest
  test "only administrators can see the link, open settings or change the limits" do
    get admin_settings_path
    assert_redirected_to admin_login_path
    patch admin_settings_path, params: settings_params
    assert_redirected_to admin_login_path

    sign_in(create_staff_user)
    get admin_root_path
    assert_select "nav a[href=?]", admin_settings_path, count: 0
    get admin_settings_path
    assert_response :forbidden
    patch admin_settings_path, params: settings_params
    assert_response :forbidden
    assert_equal 0, PrintRequestSettings.count
  end

  test "administrators see unlimited defaults then can save and disable limits" do
    administrator = create_staff_user(admin: true)
    sign_in(administrator)
    assert_no_difference -> { PrintRequestSettings.count } do
      get admin_settings_path
    end
    assert_response :success
    assert_select "nav details[open] a[href=?][aria-current=page]", admin_settings_path, text: "Settings"
    assert_select "form[action=?] #print_request_settings_jobs_per_period[value='0']", admin_settings_path
    assert_select "#print_request_settings_period_days[value='30']"
    assert_select "#print_request_settings_concurrent_jobs[value='0']"

    patch admin_settings_path, params: settings_params
    assert_redirected_to admin_settings_path
    limits = PrintRequestSettings.current
    assert_equal [5, 10, 2], [limits.jobs_per_period, limits.period_days, limits.concurrent_jobs]
    assert_equal administrator, limits.audits.last.user
    follow_redirect!
    assert_select "#print_request_settings_jobs_per_period[value='5']"

    patch admin_settings_path, params: settings_params(lock_version: limits.lock_version, jobs_per_period: 0, concurrent_jobs: 0)
    assert_redirected_to admin_settings_path
    assert_equal [0, 10, 0], limits.reload.values_at(:jobs_per_period, :period_days, :concurrent_jobs)
  end

  test "malformed counts and periods render validation errors without changing the limits" do
    sign_in(create_staff_user(admin: true))
    { jobs_per_period: -1, concurrent_jobs: "2.5", period_days: 0 }.each do |field, invalid|
      patch admin_settings_path, params: settings_params(field => invalid)
      assert_response :unprocessable_content
      assert_select "div[role=alert]"
      assert_equal 0, PrintRequestSettings.count
    end
    patch admin_settings_path, params: settings_params(period_days: "2147483648")
    assert_response :unprocessable_content
    patch admin_settings_path, params: { print_request_settings: { jobs_per_period: "2" } }
    assert_response :bad_request
    assert_equal 0, PrintRequestSettings.count
  end

  test "a stale settings form shows the saved values and keeps the newer edit" do
    sign_in(create_staff_user(admin: true))
    patch admin_settings_path, params: settings_params
    assert_redirected_to admin_settings_path
    patch admin_settings_path, params: settings_params(jobs_per_period: 42)
    assert_response :conflict
    assert_select "#print_request_settings_jobs_per_period[value='5']"
    assert_equal 5, PrintRequestSettings.current.jobs_per_period
  end

  private

  def settings_params(**changes)
    { print_request_settings: { lock_version: 0, jobs_per_period: 5, period_days: 10, concurrent_jobs: 2 }.merge(changes) }
  end

  def sign_in(staff)
    auth = OmniAuth::AuthHash.new(provider: "google_oauth2", uid: staff.uid,
      info: { email: staff.email, name: staff.name }, extra: { id_info: { hd: "example.org", email_verified: true } })
    with_env("GOOGLE_DOMAIN" => "example.org") { get "/auth/test/callback", env: { "omniauth.auth" => auth } }
  end
end
