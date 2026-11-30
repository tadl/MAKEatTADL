class AddMessagesToAutomationPolicies < ActiveRecord::Migration[8.1]
  def change
    change_table :automation_policies do |t|
      %w[quote_reminder_message auto_cancel_message pickup_reminder_message auto_abandon_message].each do |column|
        t.text column
        t.check_constraint "char_length(#{column}) BETWEEN 1 AND 4000", name: "automation_policies_#{column}_length"
      end
    end
  end
end
