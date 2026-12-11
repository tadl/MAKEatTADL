# Some lookup identifiers are part of the workflow. Other codes are stored
# directly on jobs and printers, so a rename would orphan their history.
module ProtectedLookup
  extend ActiveSupport::Concern

  included do
    validate :preserve_identifier, on: :update
    before_destroy :prevent_lookup_deletion
  end

  def identifier_field
    :code
  end

  def system_lookup?
    false
  end

  def identifier_locked?
    system_lookup? || referenced_by_code?
  end

  private

  def referenced_by_code?
    false
  end

  def preserve_identifier
    return unless will_save_change_to_attribute?(identifier_field) && identifier_locked?

    errors.add(identifier_field, "is used by the application and cannot be changed")
  end

  def prevent_lookup_deletion
    return unless identifier_locked?

    errors.add(:base, "This record is in use and cannot be deleted.")
    throw :abort
  end
end
