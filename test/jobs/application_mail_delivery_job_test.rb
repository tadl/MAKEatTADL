require "test_helper"

class ApplicationMailDeliveryJobTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  test "mail and the triggering record share the same transaction in the durable queue" do
    previous = ApplicationMailDeliveryJob.queue_adapter
    ApplicationMailDeliveryJob.queue_adapter = :solid_queue
    job = create_print_job
    assert_no_difference ["Message.count", "SolidQueue::Job.count", "PatronAccessToken.count"] do
      Job.transaction(requires_new: true) do
        Current.set(staff_user: create_staff_user) { job.update!(slicer_weight: 22) }
        assert_equal 1, SolidQueue::Job.where(class_name: "ApplicationMailDeliveryJob").count
        raise ActiveRecord::Rollback
      end
    end
    assert_nil job.reload.slicer_weight
    assert_difference "SolidQueue::ReadyExecution.count" do
      JobMailer.job_received(job).deliver_later
    end
  ensure
    ApplicationMailDeliveryJob.queue_adapter = previous
  end

  test "a refused connection is retried without immediately attempting a duplicate" do
    interceptor = Object.new
    def interceptor.delivering_email(_mail)
      raise Errno::ECONNREFUSED
    end
    ActionMailer::Base.register_interceptor(interceptor)
    patron = create_patron
    assert_enqueued_emails 1 do
      ApplicationMailDeliveryJob.perform_now("PatronMailer", "access_link", "deliver_now", args: [patron])
    end
    assert_empty ActionMailer::Base.deliveries
  ensure
    ActionMailer::Base.unregister_interceptor(interceptor) if interceptor
  end
end
