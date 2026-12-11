require "test_helper"
require "rake"

class PrintJobsTasksTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    @schedule = ScheduledAutomations.new
  end

  test "information request anchor ignores old messages and job creation" do
    job = create_print_job
    staff = create_staff_user
    explicit_anchor = Time.current.change(usec: 0)

    job.conversation.messages.create!(
      body: "An old patron response",
      author: job.patron,
      staff_note_only: false,
      created_at: 3.months.ago
    )
    job.conversation.messages.create!(
      body: "An unrelated old staff message",
      author: staff,
      staff_note_only: false,
      created_at: 3.months.ago
    )
    job.update!(status: Status.find_by!(code: "information_requested"))
    job.update_column(:information_requested_at, explicit_anchor)

    assert_equal explicit_anchor, job.reload.information_requested_at
    assert_not @schedule.due(:auto_cancel).exists?(job.id)
    assert_not @schedule.due(:quote_reminder).exists?(job.id)
  end

  test "information request anchor is missing rather than inferred" do
    job = create_print_job(status_code: "information_requested")
    job.update_column(:information_requested_at, nil)

    assert_not @schedule.due(:auto_cancel).exists?(job.id)
    assert_not @schedule.due(:quote_reminder).exists?(job.id)
  end

  test "cancellation refuses a stale request window" do
    job = create_print_job(status_code: "information_requested")
    staff = create_staff_user
    job.update_column(:information_requested_at, 18.days.ago)
    stale_job = @schedule.due(:auto_cancel).find(job.id)
    job.update_column(:information_requested_at, 15.days.ago)

    assert_not PrintJobsTasks.process_due!(@schedule, :auto_cancel, stale_job, staff)
    assert_equal "information_requested", job.reload.status.code
  end

  test "successful cancellation is audited as the automation user" do
    job = create_print_job(status_code: "information_requested")
    robot = create_staff_user(email: "robot@tadl.org")
    job.update_column(:information_requested_at, 14.days.ago)

    assert_no_enqueued_jobs do
      assert_emails 1 do
        assert PrintJobsTasks.process_due!(@schedule, :auto_cancel, job, robot)
      end
    end

    status_audit = job.audits.reload.reverse.find do |audit|
      audit.audited_changes.key?("status_id")
    end
    assert_equal "cancelled", job.reload.status.code
    assert_equal robot, status_audit.user
  end

  test "abandonment is audited as the automation user" do
    job = create_print_job(
      status_code: "ready_for_pickup",
      attrs: { completion_date: 31.days.ago.to_date }
    )
    robot = create_staff_user(email: "robot@tadl.org")

    assert_no_enqueued_jobs do
      assert_emails 1 do
        PrintJobsTasks.process_due!(@schedule, :auto_abandon, job, robot)
      end
    end

    status_audit = job.audits.reload.reverse.find do |audit|
      audit.audited_changes.key?("status_id")
    end
    assert_equal "abandoned", job.reload.status.code
    assert_equal robot, status_audit.user
  end

  test "pickup reminders stop when a job is eligible for abandonment" do
    job = create_print_job(
      status_code: "ready_for_pickup",
      attrs: { completion_date: 30.days.ago.to_date }
    )

    assert_not @schedule.due(:pickup_reminder).exists?(job.id)
    assert @schedule.due(:auto_abandon).exists?(job.id)
  end

  test "quote reminder tracking does not depend on message wording" do
    job = create_print_job(status_code: "information_requested", attrs: { slicer_cost: 2 })
    job.update_columns(information_requested_at: 10.days.ago, last_quote_reminder_sent_at: 2.days.ago)

    assert_not @schedule.due(:quote_reminder).exists?(job.id)
    job.update_column(:last_quote_reminder_sent_at, 8.days.ago)
    assert @schedule.due(:quote_reminder).exists?(job.id)
  end

  test "quote reminders are delivered before the automation exits" do
    job = create_print_job(
      status_code: "information_requested",
      attrs: { slicer_cost: 4.08 }
    )
    job.update_column(:information_requested_at, 7.days.ago)
    robot = create_staff_user(email: "robot@tadl.org")

    assert_no_enqueued_jobs do
      assert_emails 1 do
        PrintJobsTasks.process_due!(@schedule, :quote_reminder, job, robot)
      end
    end

    assert_not_nil job.reload.last_quote_reminder_sent_at
  end

  test "pickup reminders are delivered before the automation exits" do
    job = create_print_job(
      status_code: "ready_for_pickup",
      attrs: { completion_date: 8.days.ago.to_date, actual_cost: 3.25 }
    )
    robot = create_staff_user(email: "robot@tadl.org")

    assert_no_enqueued_jobs do
      assert_emails 1 do
        PrintJobsTasks.process_due!(@schedule, :pickup_reminder, job, robot)
      end
    end

    assert_not_nil job.reload.last_pickup_reminder_sent_at
  end

  test "the individual tasks and previews use the same configured thresholds as due counts" do
    AutomationPolicy.for_update!.update!(
      quote_reminder_days: 2, auto_cancel_days: 5, pickup_reminder_days: 3, auto_abandon_days: 6,
      quote_reminder_message: "Quote for {job_id}", auto_cancel_message: "Cancelled {job_id}",
      pickup_reminder_message: "Collect {job_id}", auto_abandon_message: "Uncollected {job_id}"
    )
    robot = create_staff_user(email: "robot@tadl.org")
    quote = info_job_waiting(2)
    cancelled = info_job_waiting(5)
    pickup = create_scan_job(status_code: "ready_for_pickup", attrs: { completion_date: 3.days.ago.to_date })
    abandoned = create_print_job(status_code: "ready_for_pickup", attrs: { completion_date: 6.days.ago.to_date })
    info_job_waiting(1)
    create_print_job(status_code: "ready_for_pickup", attrs: { completion_date: 2.days.ago.to_date })
    counts = { quote_reminder: 1, auto_cancel: 1, pickup_reminder: 1, auto_abandon: 1 }

    assert_no_emails do
      assert_no_difference ["Message.count", "Audited.audit_class.count"] do
        assert_equal counts, ScheduledAutomations.new.due_counts
        info = run_task("info_requests_preview")
        assert_includes info, "Job ##{quote.id} — would send quote reminder"
        assert_includes info, "Job ##{cancelled.id} — would cancel unanswered request"
        assert_includes run_task("pickup_reminders_preview"), "Job ##{pickup.id} — would send pickup reminder"
        assert_includes run_task("pickup_abandon_preview"), "Job ##{abandoned.id} — would mark abandoned"
      end
    end

    assert_emails 4 do
      run_task("info_requests_nudge_and_cancel")
      run_task("send_pickup_reminders")
      run_task("abandon_overdue_pickups")
    end

    { quote => "Quote for", cancelled => "Cancelled", pickup => "Collect", abandoned => "Uncollected" }.each do |job, words|
      text = "#{words} #{job.id}"
      message = job.conversation.messages.sole
      assert_equal text, message.body
      assert_equal robot, message.author
      assert_not message.staff_note_only?
      email = ActionMailer::Base.deliveries.find { |delivery| delivery.to.include?(job.patron.email) }
      assert_includes email.text_part.body.decoded, text
    end

    assert_equal "cancelled", cancelled.reload.status.code
    assert_equal "abandoned", abandoned.reload.status.code
    assert_equal counts.transform_values { 0 }, ScheduledAutomations.new.due_counts
    assert_no_emails do
      assert_no_difference "Message.count" do
        assert_includes run_task("nightly_maintenance"), "Nightly maintenance complete"
      end
    end
  end

  test "pausing terminal actions allows reminders to recur beyond the former deadlines" do
    policy = AutomationPolicy.for_update!
    policy.update!(auto_cancel_enabled: false, auto_abandon_enabled: false)
    create_staff_user(email: "robot@tadl.org")
    quote = info_job_waiting(40)
    pickup = create_scan_job(status_code: "ready_for_pickup", attrs: { completion_date: 40.days.ago.to_date })

    assert_emails 2 do
      run_task("info_requests_nudge_and_cancel")
      run_task("send_pickup_reminders")
      run_task("abandon_overdue_pickups")
    end
    assert_equal "information_requested", quote.reload.status.code
    assert_equal "ready_for_pickup", pickup.reload.status.code

    travel 6.days do
      assert_equal({ quote_reminder: 0, auto_cancel: 0, pickup_reminder: 0, auto_abandon: 0 }, ScheduledAutomations.new.due_counts)
    end
    travel 7.days do
      assert_equal({ quote_reminder: 1, auto_cancel: 0, pickup_reminder: 1, auto_abandon: 0 }, ScheduledAutomations.new.due_counts)
      policy.update!(quote_reminder_enabled: false, pickup_reminder_enabled: false)
      assert_equal({ quote_reminder: 0, auto_cancel: 0, pickup_reminder: 0, auto_abandon: 0 }, ScheduledAutomations.new.due_counts)
      assert_no_emails do
        assert_no_difference ["Audited.audit_class.count", "Message.count"] do
          assert_includes run_task("info_requests_nudge_and_cancel"), "Paused"
          assert_includes run_task("send_pickup_reminders"), "Paused"
          assert_includes run_task("abandon_overdue_pickups"), "Paused"
        end
      end
    end
  end

  test "terminal actions remain due with reminders paused, regardless of price or request category" do
    AutomationPolicy.for_update!.update!(quote_reminder_enabled: false, pickup_reminder_enabled: false)
    quote = create_print_job(status_code: "information_requested", category_name: "Staff")
    quote.update_column(:information_requested_at, 14.days.ago)
    pickup = create_scan_job(status_code: "ready_for_pickup", attrs: { completion_date: 30.days.ago.to_date })
    assert_equal({ quote_reminder: 0, auto_cancel: 1, pickup_reminder: 0, auto_abandon: 1 }, ScheduledAutomations.new.due_counts)
    assert_equal [quote.id], ScheduledAutomations.new.due(:auto_cancel).ids
    assert_equal [pickup.id], ScheduledAutomations.new.due(:auto_abandon).ids
  end

  test "a pickup or response after scanning the queue takes precedence over scheduled actions" do
    robot = create_staff_user(email: "robot@tadl.org")
    quote = info_job_waiting(7)
    remind = create_print_job(status_code: "ready_for_pickup", attrs: { completion_date: 7.days.ago.to_date })
    abandon = create_scan_job(status_code: "ready_for_pickup", attrs: { completion_date: 30.days.ago.to_date })
    candidates = { quote_reminder: quote, pickup_reminder: remind, auto_abandon: abandon }.map do |rule, job|
      [rule, @schedule.due(rule).find(job.id)]
    end
    quote.conversation.messages.create!(body: "Sounds good", author: quote.patron)
    remind.update!(pickup_date: Date.current)
    abandon.update!(pickup_date: Date.current)
    assert_no_emails do
      assert_no_difference "Message.count" do
        candidates.each do |rule, stale_job|
          assert_not PrintJobsTasks.process_due!(@schedule, rule, stale_job, robot)
        end
      end
    end
    assert_equal "response_received", quote.reload.status.code
    assert_equal "archived", abandon.reload.status.code
  end

  test "a synchronous mail failure rolls back abandonment and leaves the job eligible for retry" do
    job = create_scan_job(status_code: "ready_for_pickup", attrs: { completion_date: 30.days.ago.to_date })
    robot = create_staff_user(email: "robot@tadl.org")
    interceptor = Object.new
    def interceptor.delivering_email(_mail)
      raise IOError, "Synthetic delivery failure"
    end
    ActionMailer::Base.register_interceptor(interceptor)

    assert_no_emails do
      assert_no_difference ["Message.count", "Audited.audit_class.count"] do
        assert_raises(IOError) { PrintJobsTasks.process_due!(@schedule, :auto_abandon, job, robot) }
      end
    end
    assert_equal "ready_for_pickup", job.reload.status.code
    assert @schedule.due(:auto_abandon).exists?(job.id)
    assert_nil Current.staff_user
  ensure
    ActionMailer::Base.unregister_interceptor(interceptor) if interceptor
  end

  test "a nightly batch keeps its policy and date through to abandonment" do
    policy = AutomationPolicy.for_update!
    create_staff_user(email: "robot@tadl.org")
    settings_change_job = create_print_job(status_code: "ready_for_pickup", attrs: { completion_date: 10.days.ago.to_date })
    midnight_job = create_scan_job(status_code: "ready_for_pickup", attrs: { completion_date: 29.days.ago.to_date })

    assert_emails 2 do
      run_task("nightly_maintenance") do
        Rake::Task["print_jobs:send_pickup_reminders"].enhance do
          policy.update!(auto_abandon_days: 8)
          travel 1.day
        end
      end
    end
    assert_nil Current.scheduled_automations
    [settings_change_job, midnight_job].each do |job|
      assert_equal "ready_for_pickup", job.reload.status.code
      assert_not_nil job.last_pickup_reminder_sent_at
    end

    assert_emails 2 do
      run_task("abandon_overdue_pickups")
    end
    assert_equal "abandoned", settings_change_job.reload.status.code
    assert_equal "abandoned", midnight_job.reload.status.code
  end

  test "nightly maintenance runs every section but fails when one section fails" do
    invoked = []
    task_lookup = lambda do |name|
      fake_task = Object.new
      fake_task.define_singleton_method(:reenable) {}
      fake_task.define_singleton_method(:invoke) do
        invoked << name
        raise "mail delivery failed" if name == "print_jobs:send_pickup_reminders"
      end
      fake_task
    end

    error = nil
    Current.set(scheduled_automations: @schedule) do
      capture_io do
        error = assert_raises(RuntimeError) do
          PrintJobsTasks.run_nightly_tasks(task_resolver: task_lookup)
        end
      end
      assert_same @schedule, Current.scheduled_automations
    end

    assert_equal %w[
      print_jobs:info_requests_nudge_and_cancel
      print_jobs:send_pickup_reminders
      print_jobs:abandon_overdue_pickups
    ], invoked
    assert_match "send_pickup_reminders (RuntimeError)", error.message
  end

  test "one failed delivery leaves that job eligible and continues later reminders and cancellations" do
    create_staff_user(email: StaffUser::AUTOMATION_EMAIL)
    first = info_job_waiting(9)
    second = info_job_waiting(9)
    overdue = info_job_waiting(16)
    interceptor = Object.new
    def interceptor.delivering_email(_mail)
      return if @failed

      @failed = true
      raise IOError, "Synthetic failure"
    end
    ActionMailer::Base.register_interceptor(interceptor)
    assert_emails 2 do
      assert_raises(RuntimeError) { run_task("info_requests_nudge_and_cancel") }
    end
    assert_nil first.reload.last_quote_reminder_sent_at
    assert_empty first.conversation.messages
    assert_not_nil second.reload.last_quote_reminder_sent_at
    assert_equal "cancelled", overdue.reload.status.code
  ensure
    ActionMailer::Base.unregister_interceptor(interceptor) if interceptor
  end

  test "previews work but live rules cannot claim a disabled delivery succeeded" do
    original = ApplicationMailer.perform_deliveries
    job = info_job_waiting(9)
    ApplicationMailer.perform_deliveries = false
    assert_includes run_task("info_requests_preview"), "Job ##{job.id}"
    assert_raises(RuntimeError) { run_task("info_requests_nudge_and_cancel") }
    assert_nil job.reload.last_quote_reminder_sent_at
  ensure
    ApplicationMailer.perform_deliveries = original
  end

  test "old inconsistent pickup records never get reminders or abandonment" do
    job = create_print_job(status_code: "ready_for_pickup", attrs: { completion_date: 10.days.ago.to_date })
    job.update_column(:pickup_date, Date.yesterday)
    assert_not @schedule.due(:pickup_reminder).exists?(job.id)
    job.update_column(:completion_date, 40.days.ago.to_date)
    assert_not @schedule.due(:auto_abandon).exists?(job.id)
  end

  private

  def info_job_waiting(days)
    job = create_print_job(status_code: "information_requested", attrs: { slicer_cost: 4.08 })
    job.update_column(:information_requested_at, days.days.ago.end_of_day)
    job
  end

  def run_task(name)
    capture_io do
      Rake.with_application do
        # Rails already booted through test_helper. Register only these tasks in
        # a fresh registry, including their real prerequisites and nested calls.
        Rake::Task.define_task(:environment)
        load Rails.root.join("lib/tasks/print_jobs.rake")
        yield if block_given?
        Rake::Task["print_jobs:#{name}"].invoke
      end
    end.first
  end
end
