require "test_helper"

class JobTransitionTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    ensure_base_lookups!
    @staff = create_staff_user
  end

  test "terminal decisions take precedence over both material events in previews and saves" do
    { "cancelled" => ["cancellation"], "rejected" => ["rejection"], "abandoned" => [], "archived" => [] }.each do |code, expected|
      job = create_print_job
      job.assign_attributes(status: ensure_status(code), slicer_weight: 21, actual_weight: 18)
      assert job.valid?
      preview = job.messages_for_update
      assert_equal expected, preview.keys

      assert_enqueued_emails expected.size do
        Current.set(staff_user: @staff) { job.save! }
      end
      assert_equal code, job.reload.status.code
      assert_nil job.information_requested_at
      assert_nil job.completion_date
      assert_equal preview.values, job.conversation.messages.pluck(:body)
    end
  end

  test "pickup with a final measurement records completion and archives in one audited change" do
    job = create_print_job(status_code: "in_progress")
    job.assign_attributes(actual_weight: 42, pickup_date: Date.yesterday)
    assert job.valid?
    assert_empty job.messages_for_update

    assert_difference -> { job.audits.count }, 1 do
      assert_no_enqueued_emails do
        Current.set(staff_user: @staff) { job.save! }
      end
    end
    assert_equal "archived", job.reload.status.code
    assert_equal Date.yesterday, job.completion_date
    assert_equal @staff, job.finished_by
    assert_equal 4.20, job.actual_cost
    assert_equal job.status_id, job.audits.reorder(:version).last.audited_changes.fetch("status_id").last
  end

  test "ready jobs stay ready when an estimate is recorded late" do
    job = create_print_job(status_code: "ready_for_pickup")
    assert_no_enqueued_emails { job.update!(slicer_weight: 45) }
    assert_equal "ready_for_pickup", job.reload.status.code
    assert_equal 4.50, job.slicer_cost
  end

  test "preview uses the pending material values even before a failed form has been validated" do
    job = create_print_job
    job.assign_attributes(slicer_weight: 23, actual_weight: 21)
    preview = job.messages_for_update
    assert_includes preview.fetch("quote"), "$2.30"
    assert_includes preview.fetch("completion"), "$2.10"
    assert_equal "pending", job.status.code
    assert_nil job.completion_date
    assert_nil job.slicer_cost
    assert_nil job.actual_cost
  end

  test "ready scans join completion statistics and pickup reminders without sending a material message" do
    job = create_scan_job
    assert_no_enqueued_emails do
      Current.set(staff_user: @staff) { job.update!(status: ensure_status("ready_for_pickup")) }
    end
    assert_equal Date.current, job.reload.completion_date
    assert_equal @staff, job.finished_by
    assert_equal 1, PrintJobReport.new(start_date: Date.current, end_date: Date.current).scan_completed_count
    assert ScheduledAutomations.new(today: Date.current + 7).due(:pickup_reminder).exists?(job.id)
  end

  test "creation respects explicit pickup and completion dates without running material notifications" do
    assert_no_enqueued_emails do
      ready = create_print_job(status_code: "ready_for_pickup", attrs: { completion_date: Date.yesterday })
      assert_equal Date.yesterday, ready.reload.completion_date
      assert_equal Date.current, create_scan_job(status_code: "ready_for_pickup").reload.completion_date
      archived = create_print_job(attrs: { pickup_date: Date.current, actual_weight: 15 })
      assert_equal "archived", archived.reload.status.code
    end
  end

  test "a rejected override inside a row lock creates no audit or job history" do
    job = create_print_job
    assert_no_enqueued_emails do
      assert_no_difference ["Audited::Audit.count", "JobContribution.count", "Message.count"] do
        job.with_lock do
          job.slicer_weight = 27
          assert job.valid?
          digest = JobMessageOverride.digest(job, job.messages_for_update)
          job.message_override = JobMessageOverride.new(digest: digest, messages: { "quote" => " " })
          Current.set(staff_user: @staff) { assert_not job.save }
          assert_includes job.errors[:base], "Cost estimate cannot be blank."
        end
      end
    end
    assert_nil job.reload.slicer_weight
    assert_equal "pending", job.status.code
  end

  test "repricing tracks category, process, and cleared measurements" do
    job = create_print_job(attrs: { print_type_code: "fdm", slicer_weight: 30, actual_weight: 50, resin_volume_ml: 15 })
    assert_equal [3, 5], [job.slicer_cost, job.actual_cost]
    assert_no_enqueued_emails do
      job.update!(category: ensure_category("Staff"))
      assert_equal [0, 0], [job.slicer_cost, job.actual_cost]
      job.update!(category: ensure_category("Patron"))
      assert_equal [3, 5], [job.slicer_cost, job.actual_cost]
      job.update!(print_type_code: "resin")
      assert_equal [10.50, 5.25], [job.slicer_cost, job.actual_cost]
      job.update!(actual_weight: 9)
      assert_equal 5.25, job.actual_cost
      job.update!(slicer_weight: nil, actual_weight: nil, resin_volume_ml: nil)
      assert_nil job.reload.slicer_cost
      assert_nil job.actual_cost
    end
  end

  test "resin volume wins over a simultaneous actual weight and produces one consistent pickup message" do
    job = create_print_job(attrs: { print_type_code: "resin" })
    assert_enqueued_emails 1 do
      Current.set(staff_user: @staff) { job.update!(actual_weight: 20, resin_volume_ml: 15) }
    end
    assert_equal 5.25, job.reload.actual_cost
    assert_includes job.conversation.messages.sole.body, "$5.25"
  end
end
