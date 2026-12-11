require "test_helper"

class PatronPrintLimitsTest < ActiveSupport::TestCase
  setup do
    ensure_base_lookups!
    @patron = create_patron
    @limits = PrintRequestSettings.current
  end

  test "rolling limit counts jobs across patron categories regardless of copies, location or final status" do
    travel_to Time.utc(2026, 12, 14, 12) do
      @limits.update!(jobs_per_period: 1, period_days: 5)
      job = create_print_job(patron: @patron, category_name: "Assistive", status_code: "cancelled", attrs: { quantity: 4 })
      request = job.dup
      request.category = ensure_category("Fidget")
      request.pickup_location = ensure_pickup_location(code: "second", name: "Second branch").code
      assert_not request.save
      assert_includes request.errors[:base].join, "1 per patron in 5 days"
      request.patron = create_patron
      assert request.save

      job.update_column(:created_at, 5.days.ago)
      assert create_print_job(patron: @patron)
    end
  end

  test "very long periods and independent zero values remain usable" do
    create_print_job(patron: @patron, status_code: "archived")
    @limits.update!(jobs_per_period: 1, period_days: PrintRequestSettings::MAX_INTEGER)
    request = @patron.jobs.first.dup
    assert_not request.save
    @limits.update!(jobs_per_period: 0, concurrent_jobs: 1)
    assert request.save
  end

  test "inactive requests can be edited, picked up, reopened or moved only as capacity permits" do
    archived = create_print_job(patron: @patron, status_code: "archived")
    current = create_print_job(patron: @patron, status_code: "ready_for_pickup")
    other = create_print_job(status_code: "pending")
    internal = create_print_job(patron: @patron, category_name: "Staff")
    @limits.update!(concurrent_jobs: 1, jobs_per_period: 1)

    assert_not archived.update(status: ensure_status("approved"))
    assert_includes archived.errors[:base].join, "1 active print job"
    assert_not other.update(patron: @patron)
    assert_not internal.update(category: ensure_category("Patron"))
    assert current.update(notes: "Keep the print at the desk")
    assert current.update(pickup_date: Date.current)
    assert archived.reload.update(status: ensure_status("approved"))
    assert_equal archived.id, @patron.jobs.active.joins(:category).where(categories: { name: "Patron" }).sole.id
  end

  test "reopening archived work with a quote or completion respects capacity before sending" do
    job = create_print_job(patron: @patron, status_code: "archived")
    create_print_job(patron: @patron)
    @limits.update!(concurrent_jobs: 1)

    [[:slicer_weight, 12], [:actual_weight, 11]].each do |field, value|
      assert_no_difference ["Message.count", "Audited::Audit.count"] do
        assert_not job.reload.update(status: ensure_status("approved"), field => value)
        assert_includes job.errors[:base].join, "1 active print job"
      end
      assert_equal "archived", job.reload.status.code
    end
  end

  test "historical material corrections do not reopen archived work or consume a slot" do
    job = create_print_job(patron: @patron, status_code: "archived")
    current = create_print_job(patron: @patron)
    @limits.update!(concurrent_jobs: 1)

    assert_no_difference "Message.count" do
      assert job.update(slicer_weight: 12, actual_weight: 11)
    end
    assert_equal "archived", job.reload.status.code
    assert_equal current, @patron.jobs.active.sole
  end

  test "scans, scan-origin work and internal requests use neither limit" do
    create_scan_job(patron: @patron)
    create_print_job(patron: @patron, attrs: { origin: "scan" })
    @limits.update!(jobs_per_period: 1, concurrent_jobs: 1)
    create_print_job(patron: @patron, category_name: "Staff")
    assert create_print_job(patron: @patron, category_name: "Fidget")
    assert create_print_job(patron: @patron, category_name: "Staff")
    assert create_scan_job(patron: @patron)
  end

  test "merging duplicate patrons keeps accepted work together, then blocks further admissions" do
    other = create_patron
    current = create_print_job(patron: @patron)
    moved = create_print_job(patron: other)
    @limits.update!(concurrent_jobs: 1)
    PatronMergeService.call(winner: @patron, loser: other)
    assert_equal @patron.id, moved.reload.patron_id
    assert_equal 2, @patron.jobs.active.count
    assert_not current.dup.save
  end

  test "an admission holds an exclusive patron row lock until its job transaction ends" do
    @limits.update!(concurrent_jobs: 1)
    # A second PostgreSQL session can see this synthetic account independently of
    # Rails' fixture transaction. All job writes still roll back with the savepoint.
    PG.connect(ApplicationRecord.connection.raw_connection.conninfo_hash.compact) do |peer|
      result = peer.exec_params("INSERT INTO patrons (email, created_at, updated_at) VALUES ($1, now(), now()) RETURNING id",
        [unique_email("limit-lock")])
      patron_id = result.first.fetch("id")
      begin
        ApplicationRecord.transaction(requires_new: true) do
          create_print_job(patron: Patron.find(patron_id))
          # A foreign key's ordinary KEY SHARE lock would allow NO KEY UPDATE.
          assert_raises(PG::LockNotAvailable) do
            peer.exec_params("SELECT id FROM patrons WHERE id = $1 FOR NO KEY UPDATE NOWAIT", [patron_id])
          end
          raise ActiveRecord::Rollback
        end
      ensure
        peer.exec_params("DELETE FROM patrons WHERE id = $1", [patron_id])
      end
    end
  end
end
