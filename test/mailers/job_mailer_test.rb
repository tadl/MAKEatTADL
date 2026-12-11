require "test_helper"

class JobMailerTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  test "a queued reply changed to a staff note is never delivered" do
    job = create_print_job
    message = job.conversation.messages.create!(body: "Staff discussion", author: create_staff_user)
    JobMailer.notify_patron(message).deliver_later
    message.update!(staff_note_only: true)
    assert_no_difference "PatronAccessToken.count" do
      assert_no_emails { perform_enqueued_jobs }
    end
  end

  test "job_received falls back to a local sender when mailgun is not configured" do
    job = create_print_job

    with_env("MAILGUN_DOMAIN" => nil) do
      mail = JobMailer.job_received(job)

      assert_equal ["no-reply@localhost"], mail.from
      assert_equal ["no-reply@localhost"], mail.reply_to
    end
  end
end
