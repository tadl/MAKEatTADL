# app/controllers/inbound_controller.rb
class InboundController < ActionController::API
  require 'email_reply_parser'
  WEBHOOK_TTL = 15.minutes

  # pull in the Rails CSRF protection callbacks
  include ActionController::RequestForgeryProtection

  # use the normal exception strategy everywhere…
  protect_from_forgery with: :exception

  # …but turn it off for Mailgun’s inbound webhook
  skip_before_action :verify_authenticity_token, only: :mailgun

  # POST /inbound/mailgun
  def mailgun
    return head :service_unavailable unless webhook_signing_key.present?
    return head :unauthorized unless valid_mailgun_signature?

    recipient   = params[:recipient]
    from_header = params[:from]

    # 1) extract conversation token
    token = recipient.to_s[/\Amake\+([^@]+)@/, 1]
    return head :bad_request unless token

    # 2) find the conversation
    conversation = Conversation.find_by(conversation_token: token)
    return head :not_found unless conversation

    # 3) parse out actual email address of sender
    #    Mailgun gives `"Name <email@domain>"` in `params[:from]`
    from_email = Mail::Address.new(from_header).address rescue nil
    return head :bad_request unless from_email

    # 4) ensure that this email belongs to the patron on this conversation’s job
    job    = conversation.job
    patron = job.patron
    unless patron.email.downcase == from_email.downcase
      return head :unauthorized
    end

    raw_body = params['body-plain']
    return head :unprocessable_content unless raw_body.is_a?(String) && raw_body.present?

    cleaned = EmailReplyParser.parse_reply(raw_body)
    return head :unprocessable_content if cleaned.blank?

    MailgunDelivery.record_once!(timestamp: params[:timestamp], token: params[:token]) do
      conversation.messages.create!(body: cleaned, author: patron)
    end

    head :ok
  end

  private

  def webhook_signing_key
    ENV["MAILGUN_WEBHOOK_SIGNING_KEY"].presence || ENV["MAILGUN_SIGNING_KEY"].presence
  end

  def valid_mailgun_signature?
    timestamp = params[:timestamp].to_s
    token     = params[:token].to_s
    signature = params[:signature].to_s
    return false if timestamp.blank? || token.blank? || signature.blank?
    return false if webhook_timestamp_expired?(timestamp)

    digest = OpenSSL::HMAC.hexdigest("SHA256", webhook_signing_key, "#{timestamp}#{token}")
    ActiveSupport::SecurityUtils.secure_compare(digest, signature)
  rescue
    false
  end

  def webhook_timestamp_expired?(timestamp)
    issued_at = Time.zone.at(timestamp.to_i)
    issued_at < WEBHOOK_TTL.ago || issued_at > 5.minutes.from_now
  rescue
    true
  end
end
