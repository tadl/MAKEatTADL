class CreateMailgunDeliveries < ActiveRecord::Migration[7.1]
  def change
    create_table :mailgun_deliveries, id: :string, limit: 64 do |t|
      t.datetime :expires_at, null: false, index: true
    end
  end
end
