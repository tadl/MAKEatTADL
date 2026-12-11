require "test_helper"
require "csv"

class AdminRecordExportsTest < ActionDispatch::IntegrationTest
  setup do
    admin = create_staff_user(email: "exporter@example.org", admin: true)
    auth = OmniAuth::AuthHash.new(provider: "google_oauth2", uid: admin.uid,
      info: { email: admin.email, name: admin.name }, extra: { id_info: { hd: "example.org", email_verified: true } })
    with_env("GOOGLE_DOMAIN" => "example.org") { get "/auth/test/callback", env: { "omniauth.auth" => auth } }
  end

  test "exports preserve filtered order and valid encoding across database batches" do
    staff = ensure_category("Staff")
    codes = (1..Admin::RecordExport::BATCH_SIZE + 3).map { |n| "part-%04d" % n }
    PrintableModel.insert_all!(codes.map do |code|
      { code: code, category_id: staff.id, name: "A & B", notes: "\tsetup, prep\nsecond line" }
    end)
    PrintableModel.create!(category: ensure_category("Assistive"), code: "other", name: "Other model")
    filters = { collection: "staff", sort: "code", direction: "desc" }

    queries = capture_selects do
      get export_admin_printable_models_path(**filters, format: :csv)
    end
    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_match(/attachment.*models-.*\.csv/, response.headers["Content-Disposition"])
    rows = CSV.parse(response.body, headers: true)
    assert_equal codes.reverse, rows["code"]
    assert_equal "'\tsetup, prep\nsecond line", rows[-1]["notes"]
    batches = queries.grep(/FROM "printable_models"/)
    assert_equal 2, batches.size
    assert batches.all? { |sql| sql.include?("LIMIT") }

    get export_admin_printable_models_path(**filters, format: :json)
    assert_response :success
    assert_equal "application/json", response.media_type
    assert_equal codes.reverse, response.parsed_body.pluck("code")

    get export_admin_printable_models_path(**filters, format: :xml)
    assert_response :success
    assert_equal "application/xml", response.media_type
    document = Nokogiri::XML(response.body, &:strict)
    assert_equal codes.reverse, document.xpath("/models/model/code").map(&:text)
    assert_equal "A & B", document.at_xpath("/models/model/name").text
  end

  test "empty exports still provide valid CSV headers and JSON and XML collections" do
    get export_admin_patrons_path(format: :csv)
    assert_equal [%w[ID Name Email Created]], CSV.parse(response.body)

    get export_admin_patrons_path(format: :json)
    assert_equal [], response.parsed_body

    get export_admin_patrons_path(format: :xml)
    assert_empty Nokogiri::XML(response.body, &:strict).at_xpath("/patrons").element_children
  end

  test "status exports load job counts in a single query" do
    create_print_job
    create_scan_job
    queries = capture_selects do
      get export_admin_resources_path(resource: "statuses", format: :json)
    end
    assert_response :success
    assert_equal 1, queries.grep(/FROM "jobs"/).size
    assert_equal 2, response.parsed_body.find { |row| row["code"] == "pending" }["jobs_count"]
  end
end
