class CreatePrintRequestSettings < ActiveRecord::Migration[8.1]
  def change
    create_table :print_request_settings do |t|
      t.integer :jobs_per_period, null: false, default: 0
      t.integer :period_days, null: false, default: 30
      t.integer :concurrent_jobs, null: false, default: 0
      t.integer :lock_version, null: false, default: 0
      t.timestamps

      t.check_constraint "id = 1", name: "print_request_settings_singleton"
      t.check_constraint "jobs_per_period >= 0", name: "print_request_settings_jobs_per_period_nonnegative"
      t.check_constraint "period_days > 0", name: "print_request_settings_period_days_positive"
      t.check_constraint "concurrent_jobs >= 0", name: "print_request_settings_concurrent_jobs_nonnegative"
    end
  end
end
