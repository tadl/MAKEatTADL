require "test_helper"

class AdminJobContributionsTest < ActionDispatch::IntegrationTest
  setup do
    ensure_base_lookups!
    @staff = create_staff_user(name: "First Operator", email: "operator1@example.com")
    @colleague = create_staff_user(name: "Second Operator", email: "operator2@example.com")
    sign_in(@staff)
  end

  test "quotes, printer assignments, and correspondence credit each staff member once" do
    job = create_print_job
    patch admin_job_path(job), params: { job_revision: JobMessageOverride.revision(job.reload), job: { slicer_weight: 22 } }
    assert_redirected_to admin_job_path(job)
    assert_equal [@staff], job.contributors.to_a

    sign_in(@colleague)
    printer = Printer.create!(name: "Test printer", pickup_location: ensure_pickup_location)
    patch admin_job_path(job), params: { job_revision: JobMessageOverride.revision(job.reload), job: { assigned_printer_id: printer.id } }
    assert_redirected_to admin_job_path(job)
    post conversation_admin_job_path(job), params: { conversation: { message_body: "Ready for a test print." } }
    assert_response :redirect
    assert_equal [@staff.id, @colleague.id].sort, job.contributors.reorder(:id).pluck(:id)

    get admin_job_path(job)
    assert_response :success
    assert_select "a[href=?]", admin_jobs_path(scope: "all", worked_by: @staff.id), text: @staff.name
    assert_select "a[href=?]", admin_jobs_path(scope: "all", worked_by: "me"), text: @colleague.name
  end

  test "reading a conversation, a patron reply, and an invalid edit grant no staff credit" do
    job = create_print_job(status_code: "information_requested")
    job.conversation.messages.create!(author: job.patron, body: "A question about the quote")
    get conversation_admin_job_path(job)
    assert_response :success
    assert_predicate job.conversation.messages.last.read_at, :present?

    patch admin_job_path(job), params: { job_revision: JobMessageOverride.revision(job.reload), job: { assigned_printer_id: 999_999_999 } }
    assert_response :unprocessable_content
    patch admin_job_path(job), params: { job_revision: JobMessageOverride.revision(job.reload), job: { notes: job.notes } }
    assert_response :redirect

    job.update_column(:status_id, Status.find_by!(code: "information_requested").id)
    post consume_job_token_job_path(job), params: { token: job.patron.access_token }
    post job_conversation_path(job), params: { message: { body: "I approve the estimate." } }
    assert_response :redirect
    assert_equal "response_received", job.reload.status.code
    assert_empty job.contributors
  end

  test "file uploads and removals each credit their operator and failed uploads do not" do
    job = create_scan_job
    post files_admin_job_path(job), params: { scan_job: { model_files: [model_upload(content_type: "application/zip")] } }
    assert_response :redirect
    assert_empty job.contributors

    post files_admin_job_path(job), params: { scan_job: { model_files: [model_upload] } }
    assert_response :redirect
    assert_equal [@staff.id], job.contributors.pluck(:id)
    sign_in(@colleague)
    delete file_admin_job_path(job, file_id: job.model_files.first.id)
    assert_response :redirect
    assert_empty job.reload.model_files
    assert_equal [@staff.id, @colleague.id].sort, job.contributors.order(:id).pluck(:id)
  end

  test "my jobs spans active and archived jobs and filters compose for coworkers and exports" do
    pickup = create_print_job(status_code: "ready_for_pickup")
    post picked_up_admin_job_path(pickup)
    assert_response :redirect
    shared = create_scan_job
    post conversation_admin_job_path(shared), params: { conversation: { message_body: "Checked scan settings", staff_note_only: "1" } }
    assert_response :redirect
    neighbor = create_print_job
    sign_in(@colleague)
    patch admin_job_path(neighbor), params: { job_revision: JobMessageOverride.revision(neighbor.reload), job: { notes: "Assigned intake" } }
    assert_response :redirect
    patch admin_job_path(shared), params: { job_revision: JobMessageOverride.revision(shared.reload), job: { notes: "Updated the reference" } }
    assert_response :redirect

    @staff.update!(admin: true)
    sign_in(@staff)
    get admin_jobs_path
    assert_select "a[href=?]", admin_jobs_path(scope: "all", worked_by: "me"), text: "Jobs I’ve worked on"
    get admin_jobs_path(scope: "all", worked_by: "me")
    assert_response :success
    assert_equal [shared.id, pickup.id], css_select("tbody th[scope='row']").map { |cell| cell.text.delete_prefix("#").to_i }
    get css_select("tbody th[scope='row'] a").first["href"]
    assert_select "a[href=?]", admin_jobs_path(scope: "all", worked_by: "me"), text: "← Jobs I’ve worked on"

    get admin_jobs_path(scope: "active", worked_by: @colleague.id, type: "PrintJob")
    assert_response :success
    assert_select "tbody th[scope='row']", count: 1, text: "##{neighbor.id}"
    get export_admin_jobs_path(format: "json", scope: "all", worked_by: @colleague.id)
    assert_equal [neighbor.id, shared.id], JSON.parse(response.body).pluck("id")
  end

  test "nightly robot activity leaves the contributor list empty" do
    robot = create_staff_user(email: StaffUser::AUTOMATION_EMAIL)
    job = create_print_job
    Current.set(staff_user: robot) do
      job.update!(status: Status.find_by!(code: "cancelled"))
    end
    assert_equal robot, job.conversation.messages.last.author
    assert_empty job.contributors
  end

  private

  def sign_in(staff)
    auth = OmniAuth::AuthHash.new(provider: "google_oauth2", uid: staff.uid,
      info: { email: staff.email, name: staff.name }, extra: { id_info: { hd: "example.com", email_verified: true } })
    with_env("GOOGLE_DOMAIN" => "example.com") { get "/auth/test/callback", env: { "omniauth.auth" => auth } }
  end
end
