class Category < ApplicationRecord
  include ProtectedLookup

  SYSTEM_NAMES = %w[Patron Staff Assistive Fidget].freeze

  audited only: :name
  has_many :printable_models, dependent: :restrict_with_error

  normalizes :name, with: ->(name) { name.strip }
  validates :name, presence: true
  # Older installations can have duplicates. Preserve them when reordering.
  validates :name, uniqueness: { case_sensitive: false }, if: :will_save_change_to_name?

  def identifier_field
    :name
  end

  def system_lookup?
    SYSTEM_NAMES.include?(name_in_database)
  end
end
