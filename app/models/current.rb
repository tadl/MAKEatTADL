# app/models/current.rb
class Current < ActiveSupport::CurrentAttributes
  attribute :staff_user, :synchronous_mail_delivery, :automation_cancellation_message, :scheduled_automations
  attribute :merging_patrons
end
