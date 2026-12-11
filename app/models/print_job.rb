# app/models/print_job.rb
class PrintJob < Job
  include PatronPrintLimits
  self.table_name = 'jobs'

  before_validation :sync_print_type_from_printer, if: :will_save_change_to_assigned_printer_id?
  include SelectablePrintType

  before_validation :recalculate_prices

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

  def resin_print?
    (print_type_code.presence || assigned_printer&.print_type_code) == "resin"
  end

  def calculated_slicer_cost
    material_cost(slicer_weight)
  end

  def calculated_actual_cost
    material = resin_print? && resin_volume_ml.present? ? resin_volume_ml : actual_weight
    material_cost(material)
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
    errors.add(:url, "must be a valid HTTP or HTTPS URL") if url.present? && http_model_url.nil?
  end

  def sync_print_type_from_printer
    self.print_type_code = assigned_printer.print_type_code if assigned_printer&.print_type_code.present?
  end

  def recalculate_prices
    rate_changed = persisted? && (will_save_change_to_category_id? || will_save_change_to_print_type_code?)
    self.slicer_cost = calculated_slicer_cost if rate_changed || will_save_change_to_slicer_weight?
    if rate_changed || will_save_change_to_actual_weight? || (will_save_change_to_resin_volume_ml? && resin_print?)
      self.actual_cost = calculated_actual_cost
    end
  end

  def material_cost(amount)
    return if amount.nil?
    return 0 if %w[Assistive Staff Fidget].include?(category&.name)

    rate, minimum = resin_print? ? [0.35.to_d, 3] : [0.10.to_d, 1]
    [amount * rate, minimum].max.round(2)
  end
end
