# app/models/conversation.rb
class Conversation < ApplicationRecord
  audited
  belongs_to :job
  has_many   :messages, -> { order(:created_at) }, dependent: :destroy

  before_create :generate_conversation_token

  def mark_viewed!
    # Only transition unread messages. An overlapping view cannot reopen a
    # message another operator just resolved.
    messages.unread.update_all(read_at: Time.current, response_pending: true)
  end

  def resolve_replies!(ids)
    # Respond only to messages shown to this operator. A newer reply may
    # have arrived while the form was open.
    messages.needing_response.where(id: ids).update_all(
      read_at: Arel.sql("COALESCE(read_at, CURRENT_TIMESTAMP)"), response_pending: false
    )
  end

  private

  def generate_conversation_token
    begin
      self.conversation_token = SecureRandom.urlsafe_base64(8)
    end while Conversation.exists?(conversation_token: conversation_token)
  end
end
