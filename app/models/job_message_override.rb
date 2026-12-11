class JobMessageOverride
  PREVIEW_FIELDS = %i[status_id category_id pickup_location assigned_printer_id print_type_code slicer_weight
                      actual_weight resin_volume_ml pickup_date].freeze
  LABELS = {
    "cancellation" => "Cancellation message", "rejection" => "Rejection message",
    "quote" => "Cost estimate", "completion" => "Pickup message", "resin_completion" => "Resin pickup message"
  }.freeze

  attr_reader :messages

  def initialize(digest:, messages:)
    @digest = digest
    @messages = messages
  end

  def self.revision(job)
    job.updated_at_in_database.iso8601(6)
  end

  def self.digest(job, defaults)
    "#{revision(job)}/#{Digest::SHA256.hexdigest([job.id, defaults].to_json)}"
  end

  def stale_record?(job)
    @digest.present? && @digest.to_s.partition("/").first != self.class.revision(job)
  end

  def matches?(job, defaults)
    @digest == self.class.digest(job, defaults) && messages.keys.sort == defaults.keys.sort
  end

  def error_for(job, defaults)
    return "Review the current automation messages before saving." unless matches?(job, defaults)
    messages.each do |kind, body|
      label = LABELS.fetch(kind)
      return "#{label} must be plain text." unless body.is_a?(String)
      return "#{label} cannot be blank." if body.blank?
      return "#{label} must be at most #{AutomationMessage::MAX_LENGTH} characters." if body.length > AutomationMessage::MAX_LENGTH
      return "#{label} must be plain text." if body.match?(/<[A-Za-z!\/?%]|[\x00-\x08\x0B\x0C\x0E-\x1F]/)
    end
    nil
  end
end
