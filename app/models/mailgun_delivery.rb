class MailgunDelivery < ApplicationRecord
  def self.record_once!(timestamp:, token:)
    digest = Digest::SHA256.hexdigest("#{timestamp}:#{token}")
    transaction do
      where(expires_at: ..Time.current).delete_all
      receipt = insert_all([{ id: digest, expires_at: 1.day.from_now }], returning: [:id])
      # The receipt and message commit together. Failed processing leaves a retry available.
      yield if receipt.any?
    end
  end
end
