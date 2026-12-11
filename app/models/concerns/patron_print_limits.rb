module PatronPrintLimits
  extend ActiveSupport::Concern

  PATRON_CATEGORIES = %w[Patron Fidget Assistive].freeze

  included do
    before_create :enforce_patron_print_limits
    before_update :enforce_patron_print_limits, prepend: true, if: :may_enter_patron_queue?
  end

  private

  def may_enter_patron_queue?
    return false if Current.merging_patrons

    will_save_change_to_status_id? || will_save_change_to_patron_id? ||
      will_save_change_to_category_id? || will_save_change_to_origin? || new_material_measurement?
  end

  def new_material_measurement?
    first_value?(:slicer_weight) || first_value?(:actual_weight) || first_value?(:resin_volume_ml)
  end

  def automation_adds_to_queue?
    # These job-edit automations set Information requested or Ready for pickup after the update.
    !new_record? && new_material_measurement? && messages_for_update.any? { |kind, _body| %w[quote completion resin_completion].include?(kind) }
  end

  def enforce_patron_print_limits
    return unless origin == "print" && PATRON_CATEGORIES.include?(category&.name) && patron_id

    limits = PrintRequestSettings.current
    check_period = new_record? && limits.jobs_per_period.positive?
    final_status = new_record? ? status&.code : status_after_pickup
    check_active = limits.concurrent_jobs.positive? &&
      (!Job::INACTIVE_STATUS_CODES.include?(final_status) || automation_adds_to_queue?)
    return unless check_period || check_active

    requests = PrintJob.joins(:category).where(patron_id: patron_id, origin: "print", categories: { name: PATRON_CATEGORIES })
    active_requests = requests.active
    return if persisted? && active_requests.exists?(id: id)

    # Every admission for this patron waits here until earlier admissions commit.
    # Locking job rows would leave two first submissions with nothing to lock.
    unless Patron.lock.where(id: patron_id).pick(:id)
      errors.add(:base, "This patron account changed. Please try the request again.")
      throw :abort
    end
    if check_period
      now = Time.current
      cutoff = [now - limits.period_days * 1.day.in_seconds, Time.utc(1)].max
      if requests.where("jobs.created_at > ? AND jobs.created_at <= ?", cutoff, now).offset(limits.jobs_per_period - 1).exists?
        errors.add(:base, "The print request limit is #{limits.jobs_per_period} per patron in #{limits.period_days} #{'day'.pluralize(limits.period_days)}. Please try again after the request window has passed.")
      end
    end
    if check_active && active_requests.offset(limits.concurrent_jobs - 1).exists?
      errors.add(:base, "The limit is #{limits.concurrent_jobs} active print #{'job'.pluralize(limits.concurrent_jobs)} per patron. Ready-for-pickup jobs count until picked up.")
    end
    throw :abort if errors.any?
  end
end
