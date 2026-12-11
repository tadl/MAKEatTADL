class PatronAccessToken < ApplicationRecord
  belongs_to :patron

  # A token is issued when the mailer renders, so queued jobs never contain
  # the credential and delivery delays don't shorten the sign-in window.
  def self.issue!(patron)
    raw = SecureRandom.urlsafe_base64(32)
    patron.with_lock do
      create!(patron: patron, token_digest: Digest::SHA256.hexdigest(raw), expires_at: 7.days.from_now)
    end
    raw
  end

  def self.matching(raw)
    return none unless raw.is_a?(String) && raw.match?(/\A[A-Za-z0-9_-]{43}\z/)

    where(token_digest: Digest::SHA256.hexdigest(raw)).where("expires_at > ?", Time.current)
  end

  def self.prune_expired!
    where(expires_at: ..Time.current).delete_all
    Patron.where.not(access_token: nil).where("token_sent_at IS NULL OR token_sent_at <= ?", 7.days.ago)
      .update_all(access_token: nil, token_sent_at: nil)
  end
end
