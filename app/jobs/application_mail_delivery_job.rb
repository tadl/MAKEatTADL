class ApplicationMailDeliveryJob < ActionMailer::MailDeliveryJob
  # Production uses the same database connection as the application. Persist
  # the job in the enclosing transaction so a rollback also undoes enqueue.
  self.enqueue_after_transaction_commit = false

  # Only retry failures where the request was refused or never connected.
  # Ambiguous post-send failures require checking delivery before retrying.
  retry_on Net::OpenTimeout, RestClient::Exceptions::OpenTimeout, Errno::ECONNREFUSED, SocketError, RestClient::TooManyRequests,
    RestClient::ServiceUnavailable, wait: :polynomially_longer, attempts: 4
  discard_on ActiveJob::DeserializationError

  def self.failed_count
    SolidQueue::FailedExecution.joins(:job).where(solid_queue_jobs: { class_name: name }).count
  end

  before_perform do
    if Rails.env.production? && !ApplicationMailer.perform_deliveries
      raise "Mail delivery disabled. Check Mailgun configuration before retrying."
    end
  end
end
