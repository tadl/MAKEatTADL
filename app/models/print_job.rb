# app/models/print_job.rb
class PrintJob < Job
  include PatronPrintLimits
  self.table_name = 'jobs'

  # Sync print_type when a printer is assigned
  before_validation :sync_print_type_from_printer, if: :will_save_change_to_assigned_printer_id?
  include SelectablePrintType

  # Derived costs (re)computed any time material usage changes
  before_validation :compute_slicer_cost, if: -> { will_save_change_to_slicer_weight? }
  before_validation :compute_actual_cost, if: -> { will_save_change_to_actual_weight? }
  before_validation :compute_resin_cost,  if: -> { will_save_change_to_resin_volume_ml? }

  belongs_to :assigned_printer, class_name: 'Printer', optional: true

  validates :status,         presence: true
  validates :filament_color, length: { maximum: 50 }, allow_blank: true

  validate :url_must_be_http
  validate :available_print_setup

  validates :pickup_location,
            presence: true,
            inclusion: {
              in:  ->(_) { PickupLocation.active.pluck(:code) },
              message: "%{value} is not a valid pickup location"
            }

  validate :url_or_model_file_present, on: :create

  def url_or_model_file_present
    return unless category&.name&.downcase == 'patron'
    if model_files.blank? && url.blank?
      errors.add(:base, "Either a model file or a URL is required for patron jobs")
    end
  end

  def print_time_estimate_hm
    return if print_time_estimate.blank?
    hours   = print_time_estimate / 60
    minutes = print_time_estimate % 60
    hours > 0 ? format("%d:%02d", hours, minutes) : format("%d", minutes)
  end

  def print_time_estimate_hm=(value)
    return if value.blank?
    parts = value.strip.split(':').map(&:to_i)
    minutes = case parts.length
              when 2 then parts[0] * 60 + parts[1] # HH:MM
              when 1 then parts[0]                 # MM
              end
    self.print_time_estimate = minutes
  end

  def messages_for_update
    messages = super
    quote = first_value?(:slicer_weight)
    completion = first_value?(:actual_weight)
    resin_completion = first_value?(:resin_volume_ml)
    return messages unless quote || completion || resin_completion
    return messages if status_after_pickup == "ongoing" || (conversation.nil? && messages.empty?)

    if quote && category&.name == "Patron"
      messages["quote"] = <<~TEXT.strip
        Hello,

        The estimated cost for this order is $#{format('%.2f', slicer_cost)}.
        If that sounds ok, let us know and we’ll add you to the queue.

        Thank you
      TEXT
    end
    messages["completion"] = completion_message("print", actual_weight) if completion
    if resin_completion && resin_print?
      messages["resin_completion"] = completion_message("resin print", resin_volume_ml)
    end
    messages
  end

  private

  def eligible_for_default_print_type?(code)
    return true if super
    return false if completion_date_in_database || finished_at_in_database || pickup_date_in_database
    return false if assigned_printer&.print_type_code.present? && assigned_printer.print_type_code != code
    return false if resin_volume_ml.present? && code != "resin"

    previous_status = will_save_change_to_status_id? ? Status.find_by(id: status_id_in_database) : status
    !%w[ready_for_pickup archived cancelled rejected abandoned].include?(previous_status&.code)
  end

  def available_print_setup
    assigning = will_save_change_to_assigned_printer_id? && assigned_printer.present?
    if (new_record? || assigning) && print_type_code.blank? && !PrintType.active.exists?
      errors.add(:base, "Printing is currently unavailable")
    end
    if assigning && print_type_code.present? && !PrintType.active.exists?(code: print_type_code)
      errors.add(:assigned_printer, "uses an unavailable print type")
    elsif will_save_change_to_print_type_code? && assigned_printer&.print_type_code.present? && print_type_code != assigned_printer.print_type_code
      errors.add(:print_type, "must match the assigned printer")
    end
  end

  def url_must_be_http
    errors.add(:url, "must be a valid HTTP or HTTPS URL") if url.present? && !http_model_url?
  end

  def sync_print_type_from_printer
    return unless assigned_printer

    # Keep print_type in sync
    self.print_type_code = assigned_printer.print_type_code if assigned_printer.print_type_code.present?

    # ✅ Do NOT auto-advance if job is explicitly marked as 'ongoing'
    blocked = %w[cancelled rejected archived ready_for_pickup abandoned ongoing]
    current = status&.code

    if current.blank? || (!blocked.include?(current) && current != 'in_progress')
      self.status = Status.find_by!(code: 'in_progress')
    end
  end

  # Treat Assistive / Staff / Fidget as "free" categories
  def free_category?
    name = category&.name
    name == 'Assistive' || name == 'Staff' || name == 'Fidget'
  end

  def resin_print?
    (print_type&.code || assigned_printer&.print_type&.code) == 'resin'
  end

  def first_value?(field)
    change = attribute_change_to_be_saved(field)
    change && change.first.blank? && change.last.present?
  end

  # Single pricing helper
  # Patron:
  #   - FDM: $0.10/g, min $1.00
  #   - Resin: $0.35/ml, min $3.00
  # Assistive/Staff/Fidget: always $0.00
  def estimated_cost_for(weight_grams_or_volume_ml)
    return 0.00 if free_category?

    w = weight_grams_or_volume_ml.to_f
    type_code = print_type&.code || assigned_printer&.print_type&.code
    rate, minimum = (type_code == 'resin') ? [0.35, 3.00] : [0.10, 1.00]
    [(w * rate), minimum].max.round(2)
  end

  def compute_slicer_cost
    self.slicer_cost = estimated_cost_for(slicer_weight)
  end

  def compute_actual_cost
    self.actual_cost = estimated_cost_for(actual_weight)
  end

  def compute_resin_cost
    return unless resin_print?
    self.actual_cost = estimated_cost_for(resin_volume_ml)
  end

  def completion_message(print_label, quantity)
    location_name = PickupLocation.find_by(code: pickup_location)&.name || pickup_location
    <<~TEXT.strip
      Hello,

      Your #{print_label} is complete and ready for pickup at #{location_name}.
      The total cost is $#{format('%.2f', estimated_cost_for(quantity))}.

      Thank you for using our service!
    TEXT
  end

  def send_update_message(kind, body)
    case kind
    when "quote"
      update_columns(status_id: Status.find_by!(code: "information_requested").id,
        information_requested_at: Time.current, last_quote_reminder_sent_at: nil)
    when "completion", "resin_completion"
      material = kind == "completion" ? actual_weight : resin_volume_ml
      update_columns(status_id: Status.find_by!(code: "ready_for_pickup").id,
        completion_date: completion_date.presence || Date.current, actual_cost: estimated_cost_for(material),
        finished_by_id: finished_by_id || Current.staff_user&.id, finished_at: finished_at || Time.current)
    end
    super
  end
end
