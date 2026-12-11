class AddPublicDescriptionToPrintableModels < ActiveRecord::Migration[8.1]
  def change
    add_column :printable_models, :public_description, :text

    # Only copy text already displayed on a public request form. Keep the
    # original notes intact so older app versions continue working at cutover.
    reversible do |direction|
      direction.up do
        # Do not rename legacy categories or remove any on rollback. Existing
        # installations can have several entries with the same name.
        execute <<~SQL
          INSERT INTO categories (name, position, created_at, updated_at)
          SELECT 'Staff', 2, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
          WHERE NOT EXISTS (SELECT 1 FROM categories WHERE name = 'Staff')
        SQL
        execute <<~SQL
          UPDATE printable_models
          SET public_description = notes
          FROM categories
          WHERE printable_models.category_id = categories.id
            AND categories.name IN ('Assistive', 'Fidget')
            AND printable_models.notes IS NOT NULL
        SQL
      end
    end
  end
end
