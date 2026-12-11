class CreatePatronAccessTokens < ActiveRecord::Migration[8.1]
  def change
    create_table :patron_access_tokens do |t|
      t.references :patron, null: false, foreign_key: { on_delete: :cascade }
      t.string :token_digest, limit: 64, null: false, index: { unique: true }
      t.datetime :expires_at, null: false, index: true
    end
  end
end
