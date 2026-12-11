class TrackPatronFollowUp < ActiveRecord::Migration[8.1]
  def change
    # Previously read messages stay closed. Unread messages are included by
    # the queue query even if they were written by the previous app version.
    add_column :messages, :response_pending, :boolean, null: false, default: false
  end
end
