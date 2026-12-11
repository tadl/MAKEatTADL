class PrintType < ApplicationRecord
  include ProtectedLookup

  audited
  has_many :jobs,     foreign_key: :print_type_code, primary_key: :code, inverse_of: :print_type
  has_many :printers, foreign_key: :print_type_code, primary_key: :code
  validates :name, :code, presence: true, uniqueness: true
  default_scope { order(:position) }
  scope :active, -> { where(active: true) }

  def system_lookup?
    %w[fdm resin].include?(code_in_database)
  end

  def self.choices_for(existing_code)
    active.or(where(code: existing_code)).reorder(:name).to_a
  end

  def self.only_active_code
    codes = active.limit(2).pluck(:code)
    codes.first if codes.one?
  end

  def self.catalog_default_code
    active.where(code: "fdm").pick(:code) || only_active_code
  end

  def choice_name
    active? ? name : "#{name} (disabled)"
  end

  def show_on_job?
    !active? || self.class.active.where.not(id: id).exists?
  end

  private

  def referenced_by_code?
    Job.exists?(print_type_code: code_in_database) || Printer.exists?(print_type_code: code_in_database)
  end
end

