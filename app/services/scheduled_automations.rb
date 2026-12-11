class ScheduledAutomations
  RULES = %i[quote_reminder auto_cancel pickup_reminder auto_abandon].freeze

  attr_reader :policy, :today

  def initialize(policy: AutomationPolicy.current, today: Date.current)
    @policy = policy
    @today = today
  end

  def due_counts
    RULES.to_h { |rule| [rule, due(rule).count] }
  end

  def due(rule)
    scope = case rule
    when :quote_reminder then quote_reminders
    when :auto_cancel then cancellations
    when :pickup_reminder then pickup_reminders
    when :auto_abandon then abandonments
    else raise ArgumentError, "Unknown scheduled rule: #{rule.inspect}"
    end
    # Historical mixed edits can leave a picked-up job in a waiting status.
    scope.where(pickup_date: nil)
  end

  private

  # Compare stored timestamps with midnight in the application time zone. The
  # rules count calendar days, including when a daylight saving change occurs.
  def before_midnight_after(days)
    (today - days + 1).in_time_zone
  end

  def quote_reminders
    return PrintJob.none unless policy.quote_reminder_enabled?

    cutoff = before_midnight_after(policy.quote_reminder_days)
    jobs = PrintJob.with_status("information_requested")
      .joins(:category).where(categories: { name: "Patron" })
      .where("slicer_cost > 0 AND information_requested_at < ?", cutoff)
      .where("last_quote_reminder_sent_at IS NULL OR last_quote_reminder_sent_at < ?", cutoff)
    return jobs unless policy.auto_cancel_enabled?

    jobs.where("information_requested_at >= ?", before_midnight_after(policy.auto_cancel_days))
  end

  def cancellations
    return PrintJob.none unless policy.auto_cancel_enabled?

    PrintJob.with_status("information_requested")
      .where("information_requested_at < ?", before_midnight_after(policy.auto_cancel_days))
  end

  def waiting_for_pickup
    Job.with_status("ready_for_pickup").where.not(completion_date: nil)
  end

  def pickup_reminders
    return Job.none unless policy.pickup_reminder_enabled?

    days = policy.pickup_reminder_days
    jobs = waiting_for_pickup.where(
      "(last_pickup_reminder_sent_at IS NULL AND completion_date <= ?) OR last_pickup_reminder_sent_at < ?",
      today - days, before_midnight_after(days)
    )
    return jobs unless policy.auto_abandon_enabled?

    jobs.where("completion_date > ?", today - policy.auto_abandon_days)
  end

  def abandonments
    return Job.none unless policy.auto_abandon_enabled?

    waiting_for_pickup.where("completion_date <= ?", today - policy.auto_abandon_days)
  end
end
