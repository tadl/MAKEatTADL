require "test_helper"

class AdminPatronSearchTest < ActionDispatch::IntegrationTest
  test "job patron lookup requires a signed-in job creator" do
    patron = create_patron
    post search_admin_patrons_path, params: { patron_search: patron.email }, as: :json
    assert_redirected_to admin_login_path
    sign_in(admin: false)
    post search_admin_patrons_path, params: { patron_search: patron.email }, as: :json
    assert_response :forbidden
    assert_not_includes response.body, patron.email
  end

  test "search is bounded and prioritizes an exact email even when many records match" do
    sign_in(admin: true)
    target = create_patron(name: "Zed Example", email: "a_b@example.org")
    22.times { |i| create_patron(name: "A Match", email: "match#{i}a_b@example.org") }
    create_patron(name: "A Nonmatch", email: "axb@example.org")

    post search_admin_patrons_path, params: { patron_search: "a" }, as: :json
    assert_response :success
    assert_empty response.parsed_body["patrons"]
    post search_admin_patrons_path, params: { patron_search: " A_B@EXAMPLE.ORG " }, as: :json
    assert_response :success
    assert_includes response.headers["Cache-Control"], "no-store"
    assert_equal true, response.parsed_body["more"]
    matches = response.parsed_body.fetch("patrons")
    assert_equal 20, matches.size
    assert_equal target.attributes.slice("id", "name", "email"), matches.first
    assert matches.all? { |row| row["email"].include?("a_b@example.org") }
    post search_admin_patrons_path, params: { patron_search: "zed" }, as: :json
    assert_equal false, response.parsed_body["more"]
    assert_equal [target.id], response.parsed_body["patrons"].pluck("id")
  end

  test "new jobs load no directory and retain only the selected patron when validation fails" do
    sign_in(admin: true)
    ensure_base_lookups!
    patron = create_patron
    other = create_patron
    get new_admin_job_path
    assert_response :success
    assert_select "#job_patron_id option", count: 1
    assert_not_includes response.body, patron.email
    assert_not_includes response.body, other.email

    post admin_jobs_path, params: { job: { type: "PrintJob", patron_id: patron.id } }
    assert_response :unprocessable_content
    assert_select "#job_patron_id option[selected][value=?]", patron.id, text: /#{Regexp.escape(patron.email)}/
    assert_not_includes response.body, other.email
  end

  private

  def sign_in(admin:)
    staff = create_staff_user(email: "operator@example.com", admin: admin)
    auth = OmniAuth::AuthHash.new(provider: "google_oauth2", uid: staff.uid,
      info: { email: staff.email, name: staff.name }, extra: { id_info: { hd: "example.com", email_verified: true } })
    with_env("GOOGLE_DOMAIN" => "example.com") { get "/auth/test/callback", env: { "omniauth.auth" => auth } }
  end
end
