class Message < ApplicationRecord
  audited
  belongs_to :conversation
  belongs_to :author, polymorphic: true   # StaffUser or Patron (if you choose)

  after_create :mark_requested_if_patron_reply
  after_create -> { conversation.job.record_work_by(author) }, if: -> { author_type == "StaffUser" }
  after_update -> { conversation.job.record_work_by(Current.staff_user) },
    if: -> { saved_change_to_body? || saved_change_to_staff_note_only? }

  has_many_attached :images

  has_many :notifications, dependent: :destroy

  validates :body, presence: true

  scope :unread, -> {
    where(read_at: nil).
    where(author_type: 'Patron')
  }

  scope :needing_response, -> {
    where(author_type: "Patron", staff_note_only: false)
      .where("messages.read_at IS NULL OR messages.response_pending")
  }

  def needs_response?
    author_type == "Patron" && !staff_note_only? && (read_at.nil? || response_pending?)
  end

  def self.mention_names(text)
    # Do not match the domain in an email address. Unknown standalone
    # mentions still make a note private, including dotted usernames.
    text.scan(/(?<![[:alnum:]_+.%\x27-])@(\w+(?:[.-][\w]+)*)/).flatten.map(&:downcase).uniq
  end

  def update_read_at!
    update!(read_at: Time.current)
  end

  alias_method :mark_read!, :update_read_at!

  private

  def mark_requested_if_patron_reply
    return unless author_type == 'Patron'

    job = conversation.job
    if job.status.code == 'information_requested'
      new_status = Status.find_by!(code: 'response_received')
      job.update!(status: new_status)
    end
  end
end
