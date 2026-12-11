require "test_helper"
require "csv"

class AdminResourcesTest < ActionDispatch::IntegrationTest
  setup do
    ensure_base_lookups!
    @staff = create_staff_user
  end

  test "administrative resource endpoints require staff authentication" do
    status = ensure_status("pending")
    [
      [:get, admin_resources_path(resource: "statuses")],
      [:get, admin_resource_path(resource: "statuses", id: status.id)],
      [:get, new_admin_resource_path(resource: "statuses")],
      [:get, edit_admin_resource_path(resource: "statuses", id: status.id)],
      [:post, admin_resources_path(resource: "statuses")],
      [:patch, admin_resource_path(resource: "statuses", id: status.id)],
      [:delete, admin_resource_path(resource: "statuses", id: status.id)],
      [:post, bulk_destroy_admin_resources_path(resource: "statuses")],
      [:get, export_admin_resources_path(resource: "statuses", format: :csv)],
      [:get, export_admin_resources_path(resource: "statuses", format: :json)],
      [:get, export_admin_resources_path(resource: "statuses", format: :xml)]
    ].each do |method, path|
      public_send(method, path)
      assert_redirected_to admin_login_path
    end
    assert Status.exists?(status.id)
  end

  test "staff can read lookup records but cannot modify or export them" do
    sign_in_staff(@staff)
    status = ensure_status("pending")

    get admin_resources_path(resource: "statuses")
    assert_response :success
    get admin_resource_path(resource: "statuses", id: status.id)
    assert_response :success
    assert_select "a", text: "Edit record", count: 0

    [
      [:get, new_admin_resource_path(resource: "statuses")],
      [:get, edit_admin_resource_path(resource: "statuses", id: status.id)],
      [:post, admin_resources_path(resource: "statuses")],
      [:patch, admin_resource_path(resource: "statuses", id: status.id)],
      [:delete, admin_resource_path(resource: "statuses", id: status.id)],
      [:post, bulk_destroy_admin_resources_path(resource: "statuses")],
      [:get, export_admin_resources_path(resource: "statuses", format: :csv)]
    ].each do |method, path|
      public_send(method, path)
      assert_response :forbidden, "#{method.upcase} #{path} must require an administrator"
    end
    assert_equal "Pending", status.reload.name
  end

  test "staff cannot access hidden operational and identity tables directly" do
    sign_in_staff(@staff)
    job = create_print_job
    message = job.conversation.messages.create!(author: job.patron, body: "Synthetic message")
    records = { "staff_users" => @staff, "conversations" => job.conversation, "messages" => message, "audits" => job.audits.last }

    records.each do |resource, record|
      get admin_resources_path(resource: resource)
      assert_response :forbidden
      get admin_resource_path(resource: resource, id: record.id)
      assert_response :forbidden
      patch admin_resource_path(resource: resource, id: record.id), params: { record: { admin: true } }
      assert_response :forbidden
      delete admin_resource_path(resource: resource, id: record.id)
      assert_response :forbidden
      get export_admin_resources_path(resource: resource, format: :json)
      assert_response :forbidden
    end
    assert_not @staff.reload.admin?
  end

  test "resource URLs use a static allowlist rather than constantizing user input" do
    sign_in_staff(@staff.tap { |staff| staff.update!(admin: true) })

    %w[StaffUser staff_user users Kernel Object active_storage_blobs].each do |resource|
      get admin_resources_path(resource: resource)
      assert_response :not_found
    end
  end

  test "admin cannot directly create identity message or conversation records" do
    @staff.update!(admin: true)
    sign_in_staff(@staff)

    %w[staff_users messages conversations].each do |resource|
      get new_admin_resource_path(resource: resource)
      assert_response :forbidden
      post admin_resources_path(resource: resource), params: { record: { admin: true, body: "Synthetic message", job_id: 1 } }
      assert_response :forbidden
    end
  end

  test "malformed resource parameter roots return bad request" do
    @staff.update!(admin: true)
    sign_in_staff(@staff)
    status = ensure_status("pending")

    assert_no_difference "Status.count" do
      post admin_resources_path(resource: "statuses"), params: { record: "invalid" }
    end
    assert_response :bad_request

    patch admin_resource_path(resource: "statuses", id: status.id), params: { record: ["invalid"] }
    assert_response :bad_request
    assert_equal "Pending", status.reload.name
  end

  test "admin can edit only the permitted staff role field" do
    @staff.update!(admin: true)
    sign_in_staff(@staff)
    target = create_staff_user(name: "Original Staff", email: "original-staff@example.org")
    uid = target.uid

    patch admin_resource_path(resource: "staff_users", id: target.id), params: { record: {
      admin: "1", name: "Changed Staff", email: "changed@example.org", uid: "changed-uid",
      avatar_url: "https://example.org/changed.png", encrypted_password: "synthetic-password"
    } }

    assert_redirected_to admin_resource_path(resource: "staff_users", id: target.id)
    target.reload
    assert target.admin?
    assert_equal "Original Staff", target.name
    assert_equal "original-staff@example.org", target.email
    assert_equal uid, target.uid

    get new_admin_resource_path(resource: "staff_users")
    assert_response :forbidden
    post admin_resources_path(resource: "staff_users"), params: { record: { admin: true } }
    assert_response :forbidden
  end

  test "lookup creation and updates retain normal model validation" do
    @staff.update!(admin: true)
    sign_in_staff(@staff)

    post admin_resources_path(resource: "filament_colors"), params: { record: { name: "Sample Color", code: "sample_color", rgb: "not-a-color", active: true } }

    assert_response :unprocessable_content
    assert_nil FilamentColor.find_by(code: "sample_color")

    post admin_resources_path(resource: "filament_colors"), params: { record: { name: "Sample Color", code: "sample_color", rgb: "abc", active: true, type: "StaffUser" } }

    color = FilamentColor.find_by!(code: "sample_color")
    assert_redirected_to admin_resource_path(resource: "filament_colors", id: color.id)
    assert_equal "#aabbcc", color.rgb
  end

  test "message administration rejects arbitrary polymorphic author classes" do
    @staff.update!(admin: true)
    sign_in_staff(@staff)
    job = create_print_job
    message = job.conversation.messages.create!(author: job.patron, body: "Original message")

    patch admin_resource_path(resource: "messages", id: message.id), params: { record: { author_type: "Kernel", body: "Changed message" } }

    assert_response :unprocessable_content
    assert_equal "Patron", message.reload.author_type
    assert_equal "Original message", message.body
  end

  test "workflow identifiers are protected even before their first job" do
    @staff.update!(admin: true)
    sign_in_staff(@staff)
    [["statuses", ensure_status("pending"), :code], ["statuses", ensure_status("archived"), :code],
     ["categories", ensure_category("Patron"), :name], ["categories", ensure_category("Staff"), :name],
     ["print_types", ensure_print_type("fdm"), :code]].each do |resource, record, field|
      path = admin_resource_path(resource: resource, id: record.id)
      original = record[field]
      get edit_admin_resource_path(resource: resource, id: record.id)
      assert_select "input[name='record[#{field}]'][readonly][value=?]", original
      patch path, params: { record: { field => "changed" } }
      assert_response :unprocessable_content
      assert_equal original, record.reload[field]
      delete path
      assert_redirected_to path
      assert record.class.exists?(record.id)
    end

    pending = ensure_status("pending")
    patch admin_resource_path(resource: "statuses", id: pending.id), params: { record: { code: "pending", name: "New requests" } }
    assert_response :redirect
    assert_equal "New requests", pending.reload.name
    assert_equal "pending", pending.code
  end

  test "category creation rejects new duplicates but existing duplicates can still be reordered" do
    @staff.update!(admin: true)
    sign_in_staff(@staff)
    duplicate = legacy_duplicate_category("Patron")
    assert_no_difference "Category.count" do
      post admin_resources_path(resource: "categories"), params: { record: { name: " patron " } }
    end
    assert_response :unprocessable_content
    patch admin_resource_path(resource: "categories", id: duplicate.id), params: { record: { name: "Patron", position: 7 } }
    assert_response :redirect
    assert_equal 7, duplicate.reload.position
  end

  test "category deletion never cascades into the library" do
    @staff.update!(admin: true)
    sign_in_staff(@staff)
    category = ensure_category("Custom")
    model = PrintableModel.create!(name: "Example", code: "example", category: category)
    path = admin_resource_path(resource: "categories", id: category.id)
    delete path
    assert_redirected_to path
    assert Category.exists?(category.id)
    assert PrintableModel.exists?(model.id)
    model.update!(category: ensure_category("Staff"))
    delete path
    assert_redirected_to admin_resources_path(resource: "categories")
    assert_not Category.exists?(category.id)
  end

  test "codes stored on jobs and printers cannot be orphaned by a lookup change" do
    location = ensure_pickup_location
    color = FilamentColor.create!(code: "example", name: "Example")
    type = ensure_print_type("custom")
    Printer.create!(name: "Test printer", print_type: type, pickup_location: location)
    create_print_job(attrs: { filament_color: color.code, pickup_location: location.code })

    [location, color, type].each do |record|
      assert_not record.update(code: "changed")
      assert record.errors[:code].present?
      assert_not record.reload.destroy
      assert record.reload.update(active: false)
    end
  end

  test "failed location updates roll back both removed and reassigned printers" do
    @staff.update!(admin: true)
    sign_in_staff(@staff)
    location = ensure_pickup_location
    other = ensure_pickup_location(code: "other", name: "Example branch")
    original = Printer.create!(name: "Original", pickup_location: location)
    moved = Printer.create!(name: "Moved", pickup_location: other)
    path = admin_resource_path(resource: "pickup_locations", id: location.id)
    patch path, params: { record: { code: other.code, printer_ids: ["", moved.id] } }
    assert_response :unprocessable_content
    assert_equal location.id, original.reload.pickup_location_id
    assert_equal other.id, moved.reload.pickup_location_id
    patch path, params: { record: { printer_ids: [original.id, moved.id] } }
    assert_redirected_to path
    assert_equal location.id, moved.reload.pickup_location_id
  end

  test "bulk delete rolls all changes back when one record is still referenced" do
    @staff.update!(admin: true)
    sign_in_staff(@staff)
    unused = ensure_status("unused", name: "Unused", position: -1)
    used = ensure_status("pending")
    job = create_print_job(status_code: used.code)

    post bulk_destroy_admin_resources_path(resource: "statuses"), params: { ids: [unused.id, used.id] }

    assert_redirected_to admin_resources_path(resource: "statuses")
    assert_match "No records were deleted", flash[:alert]
    assert Status.exists?(unused.id)
    assert Status.exists?(used.id)
    assert_equal used.id, job.reload.status_id
  end

  test "resource exports restrict fields and escape formulas after leading whitespace" do
    @staff.update!(admin: true)
    sign_in_staff(@staff)
    target = create_staff_user(name: " =1+1", email: "export-staff@example.org")

    get export_admin_resources_path(resource: "staff_users", format: :csv, q: target.email)

    assert_response :success
    rows = CSV.parse(response.body, headers: true)
    assert_equal %w[id name email admin], rows.headers
    assert_equal "' =1+1", rows.first["name"]
    assert_not_includes response.body, target.uid

    get export_admin_resources_path(resource: "staff_users", format: :json, q: target.email)

    assert_response :success
    record = JSON.parse(response.body).first
    assert_equal %w[admin email id name], record.keys.sort

    get export_admin_resources_path(resource: "staff_users", format: :xml, q: target.email)

    assert_response :success
    assert_includes response.body, "export-staff@example.org"
    assert_not_includes response.body, target.uid
    assert_not_includes response.body, "encrypted_password"
  end

  test "activity records redact nested credentials in views and exports and are read only" do
    @staff.update!(admin: true)
    sign_in_staff(@staff)
    patron = create_patron
    audit = Audited::Audit.create!(auditable: patron, user: @staff, action: "update", version: 10,
      audited_changes: {
        "access_token" => ["synthetic-old-token", "synthetic-new-token"],
        "details" => { "client_secret" => "synthetic-client-secret", "name" => "Visible change" }
      })

    [
      admin_resource_path(resource: "audits", id: audit.id),
      export_admin_resources_path(resource: "audits", format: :csv),
      export_admin_resources_path(resource: "audits", format: :json),
      export_admin_resources_path(resource: "audits", format: :xml)
    ].each do |path|
      get path
      assert_response :success
      assert_includes response.body, "[FILTERED]"
      %w[synthetic-old-token synthetic-new-token synthetic-client-secret].each { |secret| assert_not_includes response.body, secret }
    end

    [
      [:get, new_admin_resource_path(resource: "audits")],
      [:get, edit_admin_resource_path(resource: "audits", id: audit.id)],
      [:post, admin_resources_path(resource: "audits")],
      [:patch, admin_resource_path(resource: "audits", id: audit.id)],
      [:delete, admin_resource_path(resource: "audits", id: audit.id)],
      [:post, bulk_destroy_admin_resources_path(resource: "audits")]
    ].each do |method, path|
      public_send(method, path)
      assert_response :forbidden
    end
    assert Audited::Audit.exists?(audit.id)
  end

  test "disabling resin retires new assignments and preserves historical jobs and printers" do
    resin = ensure_print_type("resin")
    printer = Printer.create!(name: "Historic resin printer", print_type: resin, pickup_location: ensure_pickup_location)
    second_printer = Printer.create!(name: "Other resin printer", print_type: resin, pickup_location: ensure_pickup_location)
    untyped_printer = Printer.create!(name: "Unclassified printer", pickup_location: ensure_pickup_location)
    historical = create_print_job(attrs: { assigned_printer: printer })
    current = create_print_job
    toggle = admin_resource_path(resource: "print_types", id: resin.id)
    sign_in_staff(@staff)
    patch toggle, params: { record: { active: false } }
    assert_response :forbidden
    @staff.update!(admin: true)
    patch toggle, params: { record: { active: false } }
    assert_response :redirect
    assert_not resin.reload.active?

    get edit_admin_job_path(current)
    assert_select "select[name='job[print_type_code]']", count: 0
    assert_select "input[name='job[resin_volume_ml]']", count: 0
    assert_select "select[name='job[assigned_printer_id]'] option[value=?]", printer.id.to_s, count: 0
    patch admin_job_path(current), params: { job_revision: JobMessageOverride.revision(current.reload), job: { assigned_printer_id: printer.id } }
    assert_response :unprocessable_content
    assert_nil current.reload.assigned_printer_id
    patch admin_job_path(current), params: { job_revision: JobMessageOverride.revision(current.reload), job: { print_type_code: "resin" } }
    assert_response :unprocessable_content

    get new_admin_resource_path(resource: "printers")
    assert_select "select[name='record[print_type_code]']", count: 0
    post admin_resources_path(resource: "printers"), params: { record: { name: "New printer", pickup_location_id: ensure_pickup_location.id } }
    assert_response :redirect
    assert_equal "fdm", Printer.find_by!(name: "New printer").print_type_code
    post admin_resources_path(resource: "printers"), params: { record: { name: "Unavailable printer", pickup_location_id: ensure_pickup_location.id, print_type_code: "resin" } }
    assert_response :unprocessable_content
    assert_not Printer.exists?(name: "Unavailable printer")

    get edit_admin_job_path(historical)
    assert_select "select[name='job[print_type_code]'] option[selected]", text: "Resin (disabled)"
    assert_select "input[name='job[resin_volume_ml]']"
    assert_select "select[name='job[assigned_printer_id]'] option[selected]", text: printer.name
    patch admin_job_path(historical), params: { job_revision: JobMessageOverride.revision(historical.reload), job: { assigned_printer_id: second_printer.id } }
    assert_response :unprocessable_content
    patch admin_job_path(historical), params: { job_revision: JobMessageOverride.revision(historical.reload), job: { assigned_printer_id: untyped_printer.id } }
    assert_response :unprocessable_content
    patch admin_job_path(historical), params: { job_revision: JobMessageOverride.revision(historical.reload), job: { notes: "Checked the print" } }
    assert_response :redirect
    assert_equal "resin", historical.reload.print_type_code
    assert_equal printer, historical.assigned_printer

    patch toggle, params: { record: { active: true } }
    get edit_admin_job_path(current)
    assert_select "select[name='job[print_type_code]'] option[value=resin]"
    assert_select "select[name='job[assigned_printer_id]'] option[value=?]", printer.id.to_s
  end

  private

  def sign_in_staff(staff)
    auth = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: staff.uid,
      info: { email: staff.email, name: staff.name, image: "https://example.org/avatar.png" },
      extra: { id_info: { hd: "example.org", email_verified: true } }
    )
    with_env("GOOGLE_DOMAIN" => "example.org") do
      get "/auth/test/callback", env: { "omniauth.auth" => auth }
    end
  end
end
