module SelectablePrintType
  extend ActiveSupport::Concern

  included do
    before_validation :default_print_type, if: -> { print_type_code.blank? && (new_record? || has_changes_to_save?) }
    validate :print_type_is_available
  end

  private

  def default_print_type
    code = PrintType.only_active_code
    self.print_type_code = code if code && eligible_for_default_print_type?(code)
  end

  def eligible_for_default_print_type?(_code)
    new_record? || will_save_change_to_print_type_code?
  end

  def print_type_is_available
    return unless new_record? || will_save_change_to_print_type_code?

    if print_type_code.present? && !PrintType.active.exists?(code: print_type_code)
      errors.add(:print_type, "is unavailable")
    end
  end
end
