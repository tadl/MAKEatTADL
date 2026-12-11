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
    # An empty multipart field must not clear existing attachments.
    return if attachables == [""]
    super(attachables)
  end

  has_one :conversation, dependent: :destroy

  after_create :build_conversation!
  after_save :record_staff_work

  attr_accessor :message_override
  before_save :apply_transition
  after_update :send_update_messages

  validates :status, presence: true

  # Preserve the original request type for reporting.
  before_validation :set_origin_default, on: :create
  validates :origin, inclusion: { in: %w[print scan] }

  validate :model_files_must_be_allowed_models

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

  def http_model_url
    uri = URI.parse(url.to_s)
    uri.to_s if uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    nil
  end

  def messages_for_update
    JobTransition.new(self).messages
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

  def apply_transition
    transition = JobTransition.new(self)
    @update_messages = transition.messages
    if message_override
      error = message_override.error_for(self, @update_messages)
      if error
        errors.add(:base, error)
        throw :abort
      end

      @update_messages = message_override.messages.slice(*@update_messages.keys)
    end
    transition.apply!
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
      PrintJobsTasks.deliver_automation_mail!(delivery, job: self, purpose: purpose)
    else
      delivery.deliver_later
    end
  end

  # ---- File validation (STL & 3MF only) ----
  def model_files_must_be_allowed_models
    return unless model_files.attached?

    bad = model_files.filter_map do |blob|
      blob.filename.to_s unless ModelFilePolicy.allowed?(blob.filename, blob.content_type)
    end
    if bad.any?
      errors.add(:model_files, "must be STL (.stl) or 3MF (.3mf) files. Invalid: #{bad.join(', ')}")
    end
  end
end
