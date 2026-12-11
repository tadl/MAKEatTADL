class JobContribution < ApplicationRecord
  belongs_to :job
  belongs_to :staff_user
end
