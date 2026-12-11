require "test_helper"
require Rails.root.join("db/migrate/20261211161000_create_job_contributions")

class JobContributionBackfillTest < ActiveSupport::TestCase
  test "recovers historical contributors without crediting readers, mention recipients, or the robot" do
    job = create_print_job
    requester, editor, author, moderator, starter, finisher, reader = Array.new(7) { create_staff_user }
    robot = create_staff_user(email: StaffUser::AUTOMATION_EMAIL)
    second_job = Audited.audit_class.as_user(requester) { create_scan_job }
    Audited.audit_class.as_user(editor) { job.update!(notes: "Prepared for printing") }
    job.update_columns(started_by_id: starter.id, finished_by_id: finisher.id)
    message = job.conversation.messages.create!(author: author, body: "Confirmed print settings")
    Audited.audit_class.as_user(moderator) { message.update!(body: "Corrected print settings") }
    Notification.create!(staff_user: reader, message: message)
    patron_message = job.conversation.messages.create!(author: job.patron, body: "Thank you")
    Audited.audit_class.as_user(reader) { patron_message.mark_read! }
    Audited.audit_class.as_user(robot) { job.update!(notes: "Automated update") }
    job.conversation.messages.create!(author: robot, body: "Automated reminder")

    JobContribution.where(job_id: [job.id, second_job.id]).delete_all
    migration = CreateJobContributions.new
    migration.suppress_messages { migration.backfill }

    assert_equal [editor, author, moderator, starter, finisher].map(&:id).sort, job.contributors.order(:id).pluck(:id)
    assert_equal [requester], second_job.contributors.to_a
  end
end
