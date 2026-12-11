class CreateJobContributions < ActiveRecord::Migration[8.1]
  def change
    create_table :job_contributions, primary_key: %i[staff_user_id job_id] do |t|
      t.references :staff_user, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :job, null: false, foreign_key: { on_delete: :cascade }
    end

    reversible do |direction|
      direction.up { backfill }
    end
  end

  def backfill
    execute <<~SQL
      INSERT INTO job_contributions (job_id, staff_user_id)
      SELECT DISTINCT work.job_id, work.staff_user_id
      FROM (
        SELECT auditable_id AS job_id, user_id AS staff_user_id FROM audits
          WHERE auditable_type IN ('Job', 'PrintJob', 'ScanJob') AND user_type = 'StaffUser'
            AND (action = 'create' OR (action = 'update' AND audited_changes <> '{}'::jsonb))
        UNION ALL
        SELECT job_id, author_id FROM messages JOIN conversations ON conversations.id = messages.conversation_id
          WHERE author_type = 'StaffUser'
        UNION ALL
        SELECT conversations.job_id, audits.user_id FROM audits
          JOIN messages ON messages.id = audits.auditable_id
          JOIN conversations ON conversations.id = messages.conversation_id
          WHERE audits.auditable_type = 'Message' AND audits.user_type = 'StaffUser'
            AND audits.action = 'update' AND audits.audited_changes ?| ARRAY['body', 'staff_note_only']
        UNION ALL
        SELECT id, started_by_id FROM jobs WHERE started_by_id IS NOT NULL
        UNION ALL
        SELECT id, finished_by_id FROM jobs WHERE finished_by_id IS NOT NULL
      ) work
      JOIN jobs ON jobs.id = work.job_id
      JOIN staff_users ON staff_users.id = work.staff_user_id
      WHERE lower(staff_users.email) <> 'robot@tadl.org'
      ON CONFLICT DO NOTHING
    SQL
  end
end
