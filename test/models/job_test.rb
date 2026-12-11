require "test_helper"

class JobTest < ActiveSupport::TestCase
  test "completing previously untyped work records the sole process for statistics" do
    job = create_print_job(status_code: "approved")
    assert_nil job.print_type_code
    ensure_print_type("resin").update!(active: false)

    job.save!
    assert_nil job.reload.print_type_code
    assert_difference -> { PrintJobReport.new(start_date: Date.current, end_date: Date.current).fdm_count } do
      Current.set(staff_user: create_staff_user) { job.update!(actual_weight: 32) }
    end
    assert_equal "fdm", job.reload.print_type_code
    assert_equal "ready_for_pickup", job.status.code
  end

  test "editing older work preserves its recorded material and completed history" do
    resin = ensure_print_type("resin")
    resin_printer = Printer.create!(name: "Legacy resin printer", print_type: resin, pickup_location: ensure_pickup_location)
    historical = create_print_job(status_code: "archived")
    with_printer = create_print_job(attrs: { assigned_printer: resin_printer })
    with_printer.update_column(:print_type_code, nil)
    with_material = create_print_job
    with_material.update_column(:resin_volume_ml, 6)
    resin.update!(active: false)

    [historical, with_printer, with_material].each do |job|
      job.reload.update!(notes: "Reviewed the job")
      assert_nil job.reload.print_type_code
    end
  end

  test "setting pickup_date archives the job" do
    job = create_print_job(status_code: "ready_for_pickup")
    archived = Status.find_by!(code: "archived")

    job.update!(pickup_date: Date.current)

    assert_equal archived.id, job.reload.status_id
  end

  test "transition to in progress records the starting staff user and timestamp" do
    job = create_print_job(status_code: "approved")
    staff = create_staff_user(email: "starter@tadl.org")

    Current.staff_user = staff
    job.update!(status: Status.find_by!(code: "in_progress"))

    job.reload
    assert_equal staff.id, job.started_by_id
    assert_not_nil job.started_at
  ensure
    Current.staff_user = nil
  end

  test "transition to ready for pickup records the finishing staff user and timestamp" do
    job = create_print_job(status_code: "in_progress")
    staff = create_staff_user(email: "finisher@tadl.org")

    Current.staff_user = staff
    job.update!(status: Status.find_by!(code: "ready_for_pickup"))

    job.reload
    assert_equal staff.id, job.finished_by_id
    assert_not_nil job.finished_at
  ensure
    Current.staff_user = nil
  end

  test "staff cancellation outside automation still queues its email" do
    job = create_print_job(status_code: "approved")
    staff = create_staff_user(email: "canceller@tadl.org")

    Current.staff_user = staff
    assert_no_difference -> { ActionMailer::Base.deliveries.size } do
      assert_enqueued_jobs 1, only: ApplicationMailer.delivery_job do
        job.update!(status: Status.find_by!(code: "cancelled"))
      end
    end
  ensure
    Current.staff_user = nil
  end

  test "setting actual weight records completion staff and timestamp" do
    job = create_print_job(status_code: "in_progress")
    staff = create_staff_user(email: "actual-finisher@tadl.org")

    Current.staff_user = staff
    job.update!(actual_weight: 12.5)

    job.reload
    assert_equal Status.find_by!(code: "ready_for_pickup").id, job.status_id
    assert_equal staff.id, job.finished_by_id
    assert_not_nil job.finished_at
  ensure
    Current.staff_user = nil
  end

  test "setting resin volume records completion staff and timestamp" do
    job = create_print_job(
      status_code: "in_progress",
      attrs: { print_type: ensure_print_type("resin", name: "Resin") }
    )
    staff = create_staff_user(email: "resin-finisher@tadl.org")

    Current.staff_user = staff
    job.update!(resin_volume_ml: 8.5)

    job.reload
    assert_equal Status.find_by!(code: "ready_for_pickup").id, job.status_id
    assert_equal staff.id, job.finished_by_id
    assert_not_nil job.finished_at
  ensure
    Current.staff_user = nil
  end

  test "rejects zip typed stl uploads" do
    job = create_print_job

    job.model_files.attach(
      io: file_fixture("test-model.stl").open,
      filename: "test-model.stl",
      content_type: "application/zip"
    )

    assert_not job.valid?
    assert_includes job.errors[:model_files].first, "must be STL (.stl) or 3MF (.3mf)"
  end

  test "accepts zip typed 3mf uploads" do
    job = create_print_job

    job.model_files.attach(
      io: file_fixture("test-model.3mf").open,
      filename: "test-model.3mf",
      content_type: "application/zip"
    )

    assert job.valid?
  end

  test "model URLs must be complete HTTP or HTTPS URLs" do
    job = create_print_job
    ["javascript:alert(1)//https://example.org/model", "ftp://example.org/model",
     "https:", "https://", "https://example.org/model with spaces"].each do |url|
      job.url = url
      assert_not job.valid?, "Should reject #{url.inspect}"
      assert_includes job.errors[:url], "must be a valid HTTP or HTTPS URL"
    end

    ["https://example.org/model?part=1#preview", "http://example.org/model", nil].each do |url|
      job.url = url
      assert job.valid?, "Should allow #{url.inspect}"
    end
  end
end
