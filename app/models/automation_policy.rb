class AutomationPolicy < ApplicationRecord
  audited only: %i[
    quote_reminder_enabled quote_reminder_days auto_cancel_enabled auto_cancel_days
    pickup_reminder_enabled pickup_reminder_days auto_abandon_enabled auto_abandon_days
    quote_reminder_message auto_cancel_message pickup_reminder_message auto_abandon_message
  ], on: :update

  validates :quote_reminder_days, :auto_cancel_days, :pickup_reminder_days, :auto_abandon_days,
    numericality: { only_integer: true, in: 1..3650 }
  before_validation :normalize_message_templates
  validate :reminders_precede_status_changes
  validate :valid_message_templates

  def message_template(rule)
    self["#{rule}_message"] || AutomationMessage.default(rule)
  end

  def render_message(rule, job, today: Date.current)
    AutomationMessage.render(rule, message_template(rule), job: job, today: today, policy: self)
  end

  def sample_message(rule)
    AutomationMessage.sample(rule, message_template(rule), policy: self)
  end

  # Reading a fresh installation uses the table's defaults without writing to it.
  def self.current
    find_or_initialize_by(id: 1)
  end

  def self.for_update!
    find_or_create_by!(id: 1)
  end

  private

  def normalize_message_templates
    ScheduledAutomations::RULES.each do |rule|
      field = "#{rule}_message"
      next unless will_save_change_to_attribute?(field) && self[field]

      text = self[field].gsub(/\r\n?/, "\n")
      self[field] = text == AutomationMessage.default(rule) ? nil : text
    end
  end

  def valid_message_templates
    ScheduledAutomations::RULES.each do |rule|
      field = "#{rule}_message"
      error = AutomationMessage.validation_error(rule, self[field])
      errors.add(field, error) if error
    end
  end

  def reminders_precede_status_changes
    if quote_reminder_enabled? && auto_cancel_enabled? && quote_reminder_days && auto_cancel_days &&
        quote_reminder_days >= auto_cancel_days
      errors.add(:auto_cancel_days, "must be later than the first quote reminder")
    end
    if pickup_reminder_enabled? && auto_abandon_enabled? && pickup_reminder_days && auto_abandon_days &&
        pickup_reminder_days >= auto_abandon_days
      errors.add(:auto_abandon_days, "must be later than the first pickup reminder")
    end
  end
end
