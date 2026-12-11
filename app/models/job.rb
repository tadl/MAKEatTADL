# app/models/job.rb
class Job < ApplicationRecord
  self.ignored_columns += %w[print_notify]

  audited
  belongs_to :patron
  belongs_to :status
  belongs_to :category

  belongs_to :assigned_printer,
             class_name: 'Printer',
             optional:   true

  belongs_to :print_type,
             primary_key: :code,
             foreign_key: :print_type_code,
             optional:   true

  belongs_to :printable_model, optional: true

  # Staff tracking
  belongs_to :started_by,  class_name: 'StaffUser', optional: true
  belongs_to :finished_by, class_name: 'StaffUser', optional: true
  has_many :job_contributions
  has_many :contributors, through: :job_contributions, source: :staff_user

  has_many_attached :model_files

  def model_files=(attachables)
    # RailsAdmin sends [""] if nothing was selected, don't clear files in that case!
    return if attachables == [""]
    super(attachables)
  end

  has_one :conversation, dependent: :destroy

  after_create :build_conversation!
  after_save :record_staff_work

  # Archive automatically when pickup_date is set
  after_update :archive_if_picked_up, if: :saved_change_to_pickup_date?

  attr_accessor :message_override
  before_update :prepare_update_messages
  after_update :send_update_messages

  validates :status, presence: true

  # NEW: record what the job originated as (print|scan)
  before_validation :set_origin_default, on: :create
  validates :origin, inclusion: { in: %w[print scan] }

  # ✅ Server-side allowlist for model files
  validate :model_files_must_be_allowed_models

  # Track start/finish events when status changes
  before_save :track_information_request, if: :will_save_change_to_status_id?
  before_update :track_start_and_finish, if: :will_save_change_to_status_id?

  # Scopes for status filtering
  INACTIVE_STATUS_CODES = %w[archived cancelled rejected abandoned].freeze
  scope :with_status, ->(code) {
    joins(:status).where(statuses: { code: code })
  }
  scope :active,   -> { joins(:status).where.not(statuses: { code: INACTIVE_STATUS_CODES }) }
  scope :inactive, -> { joins(:status).where(statuses: { code: INACTIVE_STATUS_CODES }) }
  scope :ongoing,  -> { with_status('ongoing') }
  scope :worked_by, ->(staff_id) { where(id: JobContribution.where(staff_user_id: staff_id).select(:job_id)) }

  # Flexible date-range scopes for stats
  scope :started_between,  ->(start_time, end_time) { where(started_at:  start_time..end_time) }
  scope :finished_between, ->(start_time, end_time) { where(finished_at: end_time ? (start_time..end_time) : start_time..start_time) }

  def http_model_url?
    uri = URI.parse(url.to_s)
    uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    false
  end

  def messages_for_update
    return {} unless will_save_change_to_status_id?

    case status_after_pickup
    when "cancelled" then { "cancellation" => Current.automation_cancellation_message || cancellation_message }
    when "rejected" then { "rejection" => rejection_message }
    else {}
    end
  end

  def record_work_by(staff)
    return unless staff.is_a?(StaffUser) && !staff.email.casecmp?(StaffUser::AUTOMATION_EMAIL)

    JobContribution.insert({ job_id: id, staff_user_id: staff.id }, returning: false)
  end

  private

  def record_staff_work
    if Current.staff_user && (saved_changes.except("updated_at").any? || attachment_changes.any?)
      record_work_by(Current.staff_user)
    end
  end

  # Record the original request type at creation.
  def set_origin_default
    self.origin = is_a?(ScanJob) ? 'scan' : (origin.presence || 'print')
  end

  def build_conversation!
    create_conversation! unless conversation
  end

  def archive_if_picked_up
    if pickup_date.present?
      archived = Status.find_by!(code: 'archived')
      update_column(:status_id, archived.id)
    end
  end

  def track_start_and_finish
    new_code = Status.find(status_id).code

    if new_code == 'in_progress' && started_by_id.nil?
      self.started_by = Current.staff_user
      self.started_at = Time.current
    end

    if new_code == 'ready_for_pickup' && finished_by_id.nil?
      self.finished_by = Current.staff_user
      self.finished_at = Time.current
    end
  end

  def track_information_request
    return unless Status.find(status_id).code == 'information_requested'

    self.information_requested_at = Time.current
    self.last_quote_reminder_sent_at = nil
  end

  def status_after_pickup
    return "archived" if will_save_change_to_pickup_date? && pickup_date.present?

    status&.code
  end

  def cancellation_message
    job_label = is_a?(PrintJob) ? "print" : "scan"
    <<~TEXT.strip
      Hello,

      We’re writing to let you know your #{job_label} request ##{id} has been cancelled.

      If you have any questions or would like to resubmit, just reply to this message.
    TEXT
  end

  def rejection_message
    job_label = is_a?(PrintJob) ? "print" : "scan"
    <<~TEXT.strip
      Hello,

      We reviewed your #{job_label} request ##{id}, and unfortunately it has been rejected.
      This can happen for a few reasons (e.g., technical limitations, safety concerns, or policy).

      If you’d like help adjusting the model or have questions about next steps, reply here and we’ll be glad to assist.
    TEXT
  end

  def prepare_update_messages
    @update_messages = messages_for_update
    return unless message_override

    error = message_override.error_for(self, @update_messages)
    if error
      errors.add(:base, error)
      throw :abort
    end

    @update_messages = @update_messages.keys.index_with { |kind| message_override.messages.fetch(kind) }
  end

  def send_update_messages
    @update_messages.each { |kind, body| send_update_message(kind, body) }
    self.message_override = nil
  end

  def send_update_message(kind, body)
    build_conversation! unless conversation
    message = conversation.messages.create!(body: body, author: Current.staff_user, staff_note_only: false)
    deliver_patron_notification(message, purpose: kind)
  end

  def deliver_patron_notification(message, purpose:)
    delivery = JobMailer.notify_patron(message)
    if Current.synchronous_mail_delivery
      delivered = delivery.deliver_now
      Rails.logger.info(
        "[nightly] Sent #{purpose} email for job ##{id} message_id=#{delivered.message_id}"
      )
      delivered
    else
      delivery.deliver_later
    end
  rescue => error
    if Current.synchronous_mail_delivery
      Rails.logger.error(
        "[nightly] Failed to send #{purpose} email for job ##{id}: " \
        "#{error.class}: #{error.message}"
      )
    end
    raise
  end

  # ---- File validation (STL & 3MF only) ----
  def model_files_must_be_allowed_models
    return unless model_files.attached?

    allowed_exts = %w[.stl .3mf]
    zip_mimes    = %w[application/zip application/x-zip-compressed multipart/x-zip]

    bad = []

    model_files.each do |blob|
      fname = blob.filename.to_s
      ext   = File.extname(fname).downcase
      cty   = (blob.content_type || '').downcase

      # Allow by extension only (robust to octet-stream). ZIP-type MIME is OK only for .3mf.
      ext_ok     = allowed_exts.include?(ext)
      zip_mime   = zip_mimes.include?(cty)
      mime_ok    = !zip_mime || ext == '.3mf'
      valid_file = ext_ok && mime_ok

      bad << fname unless valid_file
    end

    if bad.any?
      errors.add(:model_files, "must be STL (.stl) or 3MF (.3mf) files. Invalid: #{bad.join(', ')}")
    end
  end
end
