class CreateAutomationPolicies < ActiveRecord::Migration[8.1]
  def change
    create_table :automation_policies do |t|
      t.boolean :quote_reminder_enabled, null: false, default: true
      t.integer :quote_reminder_days, null: false, default: 7
      t.boolean :auto_cancel_enabled, null: false, default: true
      t.integer :auto_cancel_days, null: false, default: 14
      t.boolean :pickup_reminder_enabled, null: false, default: true
      t.integer :pickup_reminder_days, null: false, default: 7
      t.boolean :auto_abandon_enabled, null: false, default: true
      t.integer :auto_abandon_days, null: false, default: 30
      t.integer :lock_version, null: false, default: 0
      t.timestamps

      t.check_constraint "id = 1", name: "automation_policies_singleton"
      %w[quote_reminder_days auto_cancel_days pickup_reminder_days auto_abandon_days].each do |column|
        t.check_constraint "#{column} BETWEEN 1 AND 3650", name: "automation_policies_#{column}_range"
      end
      t.check_constraint "NOT (quote_reminder_enabled AND auto_cancel_enabled) OR quote_reminder_days < auto_cancel_days",
        name: "automation_policies_quote_before_cancel"
      t.check_constraint "NOT (pickup_reminder_enabled AND auto_abandon_enabled) OR pickup_reminder_days < auto_abandon_days",
        name: "automation_policies_pickup_before_abandon"
    end
  end
end
