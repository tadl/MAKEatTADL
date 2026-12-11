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
