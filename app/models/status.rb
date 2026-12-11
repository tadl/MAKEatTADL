# app/models/status.rb
class Status < ApplicationRecord
  include ProtectedLookup

  SYSTEM_CODES = %w[pending information_requested response_received approved in_progress
                    ready_for_pickup archived ongoing cancelled rejected abandoned].freeze

  audited
  has_many :jobs
  validates :name, :code, presence: true, uniqueness: true
  default_scope { order(:position) }

  def system_lookup?
    SYSTEM_CODES.include?(code_in_database)
  end

  def jobs_count
    jobs.count
  end
end
