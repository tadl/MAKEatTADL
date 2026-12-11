class PrintRequestSettings < ApplicationRecord
  audited only: %i[jobs_per_period period_days concurrent_jobs], on: :update

  MAX_INTEGER = 2_147_483_647 # PostgreSQL integer column capacity.
  validates :jobs_per_period, :concurrent_jobs, numericality: { only_integer: true, in: 0..MAX_INTEGER }
  validates :period_days, numericality: { only_integer: true, in: 1..MAX_INTEGER }

  def self.current
    find_or_initialize_by(id: 1)
  end
end
