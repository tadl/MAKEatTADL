module PrintJobsTasks
  NIGHTLY_TASK_NAMES = %w[
    info_requests_nudge_and_cancel
    send_pickup_reminders
    abandon_overdue_pickups
  ].freeze

  module_function

  # ---------- Shared helpers ----------

  def robot_user!
    StaffUser.find_by(email: StaffUser::AUTOMATION_EMAIL) ||
      raise("No robot user found (#{StaffUser::AUTOMATION_EMAIL})")
  end

  def with_automation_user(author)
    previous_staff_user = Current.staff_user
    previous_delivery_mode = Current.synchronous_mail_delivery
    Current.staff_user = author
    Current.synchronous_mail_delivery = true
    Audited.audit_class.as_user(author) { yield }
  ensure
    Current.staff_user = previous_staff_user
    Current.synchronous_mail_delivery = previous_delivery_mode
  end

  def deliver_automation_mail!(delivery, job:, purpose:)
    message = delivery.deliver_now
    Rails.logger.info(
      "[nightly] Sent #{purpose} email for job ##{job.id} message_id=#{message.message_id}"
    )
    message
  rescue => error
    Rails.logger.error("[nightly] Failed to send #{purpose} for job ##{job.id} (#{error.class})")
    raise
  end

  def run_nightly_tasks(task_resolver: ->(name) { Rake::Task[name] })
    failures = []

    # Reminders and terminal actions must agree even if settings or the day
    # change between sections of this run.
    Current.set(scheduled_automations: ScheduledAutomations.new) do
      NIGHTLY_TASK_NAMES.each_with_index do |task_name, index|
        puts if index.positive?
        puts "== Nightly: #{task_name} =="
        begin
          task = task_resolver.call("print_jobs:#{task_name}")
          task.reenable
          task.invoke
        rescue => error
          failures << [task_name, error]
          warn "[nightly] #{task_name} failed: #{error.class}"
        end
      end
      begin
        PatronAccessToken.prune_expired!
      rescue => error
        failures << ["expire_access_tokens", error]
      end
    end

    if failures.any?
      summary = failures.map { |name, error| "#{name} (#{error.class})" }.join(", ")
      raise "Nightly maintenance failed: #{summary}"
    end

    puts "\n== Nightly maintenance complete =="
  end

  # Rake previews, live runs, and the staff overview share one eligibility query.
  # Recheck it under a row lock so a second worker or staff edit wins cleanly.
  def process_due!(schedule, rule, job, author)
    request_window = job.information_requested_at if %i[quote_reminder auto_cancel].include?(rule)
    job.with_lock do
      next false unless schedule.due(rule).exists?(id: job.id)
      next false if request_window && request_window != job.information_requested_at

      body = schedule.policy.render_message(rule, job, today: schedule.today)
      with_automation_user(author) { apply_rule!(rule, job, author, body) }
      true
    end
  rescue ActiveRecord::RecordNotFound
    # A candidate can be deleted between enumeration and the locking read.
    raise if Job.exists?(job.id)

    false
  end

  def apply_rule!(rule, job, author, body)
    if rule == :auto_cancel
      # The ordinary cancellation callback writes the message and delivers it.
      Current.set(automation_cancellation_message: body) do
        job.update!(status: Status.find_by!(code: "cancelled"))
      end
      return
    end

    job.update!(status: Status.find_by!(code: "abandoned")) if rule == :auto_abandon
    conversation = job.conversation || job.create_conversation!
    message = conversation.messages.create!(body: body, author: author, staff_note_only: false)
    deliver_automation_mail!(JobMailer.notify_patron(message), job: job, purpose: RULE_LABELS.fetch(rule))
    case rule
    when :quote_reminder then job.update_column(:last_quote_reminder_sent_at, Time.current)
    when :pickup_reminder then job.update_column(:last_pickup_reminder_sent_at, Time.current)
    end
  end

  RULE_LABELS = {
    quote_reminder: "send quote reminder",
    auto_cancel: "cancel unanswered request",
    pickup_reminder: "send pickup reminder",
    auto_abandon: "mark abandoned"
  }.freeze

  def run_rules(rules, preview:)
    schedule = Current.scheduled_automations || ScheduledAutomations.new
    robot = nil
    failures = 0

    puts "#{preview ? 'DRY RUN' : 'LIVE RUN'} for #{schedule.today}"
    rules.each do |rule|
      label = RULE_LABELS.fetch(rule)
      puts label.capitalize
      unless schedule.policy.public_send("#{rule}_enabled?")
        puts "Paused"
        next
      end

      unless preview
        raise "Outbound mail is disabled. No live automation can run." unless ApplicationMailer.perform_deliveries

        robot ||= robot_user!
      end
      count = 0
      schedule.due(rule).find_each do |job|
        if preview
          puts "Job ##{job.id} — would #{label}"
        elsif process_due!(schedule, rule, job, robot)
          puts "Job ##{job.id} — #{label} completed"
        else
          puts "Job ##{job.id} — skipped after eligibility changed"
          next
        end
        count += 1
      rescue StandardError => error
        raise if preview

        # The individual job transaction has rolled back. Continue the batch,
        # then signal failure so the scheduler alerts an operator.
        failures += 1
        warn "[nightly] #{rule} failed for job ##{job.id} (#{error.class})"
      end
      puts "#{preview ? 'Eligible' : 'Completed'}: #{count}"
    end
    raise "Nightly automation failed for #{failures} job(s)" if failures.positive?
  end
end
