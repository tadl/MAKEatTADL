# app/mailers/job_mailer.rb
class JobMailer < ApplicationMailer
  def job_received(job)
    @job          = job
    @patron       = job.patron
    @conversation = @job.conversation || @job.create_conversation!

    @url          = job_url(@job, token: PatronAccessToken.issue!(@patron))

    reply_address = conversation_reply_address(@conversation)

    mail to:      @patron.email,
         from:    reply_address,
         reply_to: reply_address,
         subject: "We’ve received your #{@job.is_a?(PrintJob) ? 'print' : 'scan'} job ##{@job.id}"
  end

  def notify_patron(message)
    # Delivery may happen after staff have reclassified a reply as private.
    return if message.staff_note_only?

    @message      = message
    @conversation = message.conversation
    @job          = @conversation.job
    @patron       = @job.patron

    @url = job_url(@job, token: PatronAccessToken.issue!(@patron))

    # use the conversation’s conversation_token for plus‐addressing
    reply_address = conversation_reply_address(@conversation)

    job_label = @job.is_a?(PrintJob) ? "print" : "scan"

    mail to:      @patron.email,
         from:    reply_address,
         reply_to: reply_address,
         subject: "New message on your #{job_label} job ##{@job.id}"
  end
end
