class AddActiveToPrintTypes < ActiveRecord::Migration[8.1]
  def change
    add_column :print_types, :active, :boolean, default: true, null: false
    reversible do |direction|
      direction.up { execute "UPDATE print_types SET active = FALSE WHERE code = 'resin'" }
    end
  end
end
