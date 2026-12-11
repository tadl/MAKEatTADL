# app/models/patron.rb
class Patron < ApplicationRecord
  audited except: %i[access_token token_sent_at]
  has_many :jobs, dependent: :destroy
  has_many :patron_access_tokens, dependent: :delete_all

  before_validation { self.email = email.to_s.strip.downcase }

  validates :email,
            presence: true,
            length: { maximum: 254 },
            format: { with: /\A[^@\s]+@[^@\s]+\.[^@\s]+\z/,
                      message: "must look like name@example.org" }

  # Keep links issued by the previous release usable until they expire.
  # Those links used 24 random bytes encoded as 32 URL-safe characters.
  scope :with_legacy_token, ->(raw) {
    if raw.is_a?(String) && raw.match?(/\A[A-Za-z0-9_-]{32}\z/)
      where(access_token: raw).where("token_sent_at > ?", 7.days.ago)
    else
      none
    end
  }

  before_update :clear_legacy_token, if: :will_save_change_to_email?
  after_update -> { patron_access_tokens.delete_all }, if: :saved_change_to_email?

  def self.for_access_token(raw)
    PatronAccessToken.matching(raw).first&.patron || with_legacy_token(raw).first
  end

  # Each write rechecks ownership and expiry. Only one competing POST can win.
  def consume_access_token!(raw)
    patron_access_tokens.matching(raw).delete_all == 1 ||
      Patron.with_legacy_token(raw).where(id: id).update_all(access_token: nil, token_sent_at: nil) == 1
  end

  def expire_token!
    with_lock do
      patron_access_tokens.delete_all
      update!(access_token: nil, token_sent_at: nil) if access_token || token_sent_at
    end
  end

  private

  def clear_legacy_token
    self.access_token = nil
    self.token_sent_at = nil
  end
end
