class AddPerPageToStaffUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :staff_users, :per_page, :integer, default: 25, null: false
    add_check_constraint :staff_users, "per_page IN (25, 50, 100)", name: "staff_users_per_page_check"
  end
end
