# app/models/pickup_location.rb
class PickupLocation < ApplicationRecord
  include ProtectedLookup

  audited
  scope :active,      -> { where(active: true) }
  scope :scanners,    -> { where(scanner: true).order(:position) }
  scope :fdm_printers,   -> { active.where(fdm_printer: true) }
  scope :resin_printers, -> { active.where(resin_printer: true) }

  has_many :printers

  validates :name, presence: true
  validates :code, presence: true, uniqueness: true

  private

  def referenced_by_code?
    Job.exists?(pickup_location: code_in_database)
  end
end
