# app/controllers/portal_controller.rb
class PortalController < ApplicationController
  include Pagy::Backend
  helper :portal
  layout 'application'

  EMAIL_REGEX = /\A[^@\s]+@[^@\s]+\.[^@\s]+\z/

  # Need a logged-in patron for dashboard/show/create_message
  before_action :load_patron, only: %i[dashboard show create_message attach_model_files]
  before_action :load_job,    only: %i[show create_message attach_model_files]
  before_action :require_scanning_available, only: %i[submit_scan create_scan_job]
  before_action :require_printing_available, only: %i[submit_print create_print_job]
  helper_method :scanning_available?, :printing_available?

  # Public landing page
  def home
  end

  def attach_model_files
    param_key = @job.model_name.param_key.to_sym
    incoming = [
      Array(params.dig(param_key, :model_files)),
      Array(params.dig(:job, :model_files))
    ].flatten.reject(&:blank?)

    # Split valid/invalid at the controller level (strongest guard for this patch endpoint)
    valid, invalid = incoming.partition do |f|
      ext = File.extname(f.original_filename.to_s).downcase
      cty = (f.content_type || '').downcase
      ext.in?(%w[.stl .3mf]) && !(ext != '.3mf' && %w[application/zip application/x-zip-compressed multipart/x-zip].include?(cty))
    end

    if valid.any?
      @job.model_files.attach(valid)
      flash[:notice] = "Attached #{valid.size} model #{'file'.pluralize(valid.size)}."
    end

    if invalid.any?
      names = invalid.map(&:original_filename).join(', ')
      flash[:alert] = "Rejected invalid model files: #{names}."
    end

    redirect_to job_path(@job)
  end

  #
  # PRINT/FIDGET/ASSISTIVE FORM
  #
  def submit_print
    @type = params[:type]&.downcase.presence || 'patron'
    @job  = PrintJob.new

    if %w[fidget assistive].include?(@type)
      @printable_models = public_printable_models

      return render :"submit_#{@type}"
    end

    if @type == 'staff'
      return render :submit_staff
    end

    render :submit_print
  end

  #
  # SAVE ANY TYPE OF PRINT JOB
  #
  def create_print_job
    @type = params[:type]&.downcase.presence || 'patron'
    @printable_models = public_printable_models if %w[fidget assistive].include?(@type)

    # PATCH: Accept both model_file (old) and model_files (new)
    if params[:job][:model_file].present?
      params[:job][:model_files] ||= []
      params[:job][:model_files] << params[:job].delete(:model_file)
    end

    # Build first so the form can re-render with posted values on validation errors
    @job = PrintJob.new(print_job_params)

    # Validate email early (authoritative server-side)
    email = params.dig(:patron, :email).to_s.strip.downcase
    unless valid_email?(email)
      flash.now[:alert] = "Please enter a valid email address (e.g., name@example.org)."
      return render form_template_for(@type), status: :unprocessable_content
    end

    # STAFF‐ONLY: enforce @tadl.org email
    if @type == 'staff' && !email.ends_with?('@tadl.org')
      flash.now[:alert] = "Please use your work email for staff requests."
      return render :submit_staff, status: :unprocessable_content
    end

    # Catalog requests prefer FDM when the service offers it.
    if @printable_models
      model_id = Integer(params.dig(:job, :printable_model_id), exception: false)
      pm = @printable_models.find_by(id: model_id)
      unless pm
        flash.now[:alert] = "Please select a model from the #{@type} collection."
        return render form_template_for(@type), status: :unprocessable_content
      end

      @job.print_type_code = PrintType.catalog_default_code
      @job.printable_model = pm

      # Pre-fill single-copy weight and default quantity
      if pm.respond_to?(:weight_grams) && pm.weight_grams.present? && @job.slicer_weight.blank?
        @job.slicer_weight = pm.weight_grams
      end
      @job.quantity = 1 if @job.quantity.blank?

      @job.model_files.attach(pm.model_file.blob) if pm.model_file.attached?
    elsif params.dig(:job, :printable_model_id).present?
      flash.now[:alert] = "Please use the appropriate device form to select a catalog model."
      return render form_template_for(@type), status: :unprocessable_content
    end

    # common attrs
    @job.category = Category.find_by!(name: @type.capitalize)
    initial_status_code = %w[fidget assistive staff].include?(@type) ? 'approved' : 'pending'
    @job.status   = Status.find_by!(code: initial_status_code)

    unless verify_recaptcha_with_logging!(model: @job, action: 'submit', min_score: 0.5)
      flash.now[:alert] = @job.errors.full_messages.to_sentence.presence || "reCAPTCHA failed. Please try again."
      return render form_template_for(@type), status: :unprocessable_content
    end

    @patron = find_or_create_patron
    unless @patron
      flash.now[:alert] = "We couldn’t create your account with that email."
      return render form_template_for(@type), status: :unprocessable_content
    end

    @job.patron = @patron

    if @job.save
      JobMailer.job_received(@job).deliver_later
      seed_notes_as_message(@job)
      redirect_to thank_you_path(kind: @type)
    else
      flash.now[:alert] = @job.errors.full_messages.to_sentence
      render form_template_for(@type), status: :unprocessable_content
    end
  end

  #
  # SCAN JOB
  #
  def submit_scan
    @job = ScanJob.new
  end

  def create_scan_job
    # Build first so the form can re-render with posted values on validation errors
    @job = ScanJob.new(scan_job_params)

    unless PickupLocation.active.scanners.exists?(code: @job.pickup_location)
      flash.now[:alert] = "Please select a location that currently offers 3D scanning."
      return render :submit_scan, status: :unprocessable_content
    end

    # Validate email early (authoritative server-side)
    email = params.dig(:patron, :email).to_s.strip.downcase
    unless valid_email?(email)
      flash.now[:alert] = "Please enter a valid email address (e.g., name@example.org)."
      return render :submit_scan, status: :unprocessable_content
    end

    @job.category = Category.find_by!(name: 'Patron')
    @job.status   = Status.find_by!(code: 'pending')

    unless verify_recaptcha_with_logging!(model: @job, action: 'submit', min_score: 0.5)
      flash.now[:alert] = @job.errors.full_messages.to_sentence.presence || "reCAPTCHA failed. Please try again."
      return render :submit_scan, status: :unprocessable_content
    end

    @patron = find_or_create_patron
    unless @patron
      flash.now[:alert] = "We couldn’t create your account with that email."
      return render :submit_scan, status: :unprocessable_content
    end

    @job.patron = @patron

    if @job.save
      JobMailer.job_received(@job).deliver_later
      seed_notes_as_message(@job)
      redirect_to thank_you_path(kind: 'scan')
    else
      flash.now[:alert] = @job.errors.full_messages.to_sentence
      render :submit_scan, status: :unprocessable_content
    end
  end

  # Shared thank you page
  def thank_you
    @kind = params[:kind]
  end

  # “Log in” page (enter your email)
  def token_request
  end

  # Send the magic link, and set secure cookie
  def send_token
    email = params.dig(:patron, :email).to_s.strip.downcase
    unless valid_email?(email)
      flash.now[:alert] = "Please enter a valid email address (e.g., name@example.org)."
      return render :token_request, status: :unprocessable_content
    end

    @patron = Patron.find_by(email: email)
    rate_limited = magic_link_rate_limited?(email: email)
    send_magic_link if @patron && !rate_limited
    redirect_to token_thank_you_path
  end

  # “Check your inbox” confirmation
  def token_thank_you
  end

  # Patron dashboard (list of all jobs)
  def dashboard
    return if render_magic_link_interstitial(:dashboard)

    @pagy, @jobs = pagy(
      @patron.jobs.includes(:status, :assigned_printer).order(created_at: :desc, id: :desc),
      limit: 10
    )
    @pickup_location_names = PickupLocation
      .where(code: @jobs.map(&:pickup_location).compact.uniq)
      .pluck(:code, :name).to_h
  end

  # Show a single job (and its messages)
  def show
    return if render_magic_link_interstitial(:job)

    @messages = @job.conversation&.messages
      &.where(staff_note_only: false)
      &.includes(:author)
      &.with_attached_images || []
    @new_message = Message.new
  end

  def consume_dashboard_token
    consume_magic_link!(:dashboard)
  end

  def consume_job_token
    consume_magic_link!(:job)
  end

  # Patron posts a message
  def create_message
    @conversation = @job.conversation || @job.build_conversation
    @conversation.save if @conversation.new_record?

    @conversation.messages.create!(
      body:   params.dig(:message, :body),
      author: @patron
    )

    redirect_to job_path(@job), notice: 'Your message has been sent.'
  end

  private

  def scanning_available?
    return @scanning_available if defined?(@scanning_available)

    @scanning_available = PickupLocation.active.scanners.exists?
  end

  def require_scanning_available
    return if scanning_available?

    redirect_to root_path, alert: "3D scanning is currently unavailable.", status: :see_other
  end

  def require_printing_available
    return if printing_available?

    redirect_to root_path, alert: "3D printing is currently unavailable.", status: :see_other
  end

  def printing_available?
    return @printing_available if defined?(@printing_available)

    @printing_available = PrintType.active.exists?
  end

  def valid_email?(email)
    email.present? && email.match?(EMAIL_REGEX)
  end

  # DRY: find or build patron from form (email already validated/normalized by caller)
  def find_or_create_patron
    p = params.require(:patron).permit(:first_name, :last_name, :email)
    email = p[:email].to_s.strip.downcase
    return nil unless valid_email?(email)

    patron = Patron.find_or_initialize_by(email: email)
    if patron.new_record?
      patron.name  = "#{p[:first_name]} #{p[:last_name]}".strip
      patron.email = email
      return nil unless patron.save
    end
    patron
  end

  # DRY: regenerate token & send magic link
  def send_magic_link
    @patron.regenerate_access_token!
    PatronMailer.access_link(@patron).deliver_later
  end

  def magic_link_rate_limited?(email:)
    ip_key = "magic-link:ip:#{request.remote_ip}"
    email_key = "magic-link:email:#{email}"

    ip_count = Rails.cache.read(ip_key).to_i
    email_count = Rails.cache.read(email_key).to_i
    limited = ip_count >= 10 || email_count >= 3

    Rails.cache.write(ip_key, ip_count + 1, expires_in: 15.minutes)
    Rails.cache.write(email_key, email_count + 1, expires_in: 15.minutes)

    Rails.logger.warn("Magic link rate limited for #{email} from #{request.remote_ip}") if limited
    limited
  end

  def scan_job_params
    params.require(:job).permit(
      :scan_image,
      :spray_ok,
      :notes,
      :pickup_location
    )
  end

  def seed_notes_as_message(job)
    return if job.notes.blank?

    job.conversation.messages.create!(
      body:   job.notes,
      author: job.patron
    )
  end

  # Load or authenticate the patron, handling ?token=… for both dashboard and show
  def load_patron
    if request.get? && params[:token].present?
      @patron = Patron.find_by(access_token: params[:token])
      unless @patron&.token_valid?
        return redirect_to login_path
      end

    elsif cookies.encrypted[:patron_id].present?
      # cookie-only flow
      @patron = Patron.find_by(id: cookies.encrypted[:patron_id])
      unless @patron
        return redirect_to login_path
      end

    else
      # no token, no cookie → ask them to log in
      return redirect_to login_path
    end
  end

  # Scoped load of this user’s job (STI)
  def load_job
    @job = @patron.jobs.find(params[:id])
  end

  def render_magic_link_interstitial(kind)
    return false unless request.get? && params[:token].present?

    @magic_link_kind = kind
    @magic_link_target_path = kind == :dashboard ? dashboard_path : job_path(params[:id])
    @magic_link_consume_path = kind == :dashboard ? consume_dashboard_token_path : consume_job_token_job_path(params[:id])
    @magic_link_destination_label = kind == :dashboard ? "dashboard" : "job ##{params[:id]}"

    render :magic_link
    true
  end

  def consume_magic_link!(kind)
    token = params[:token].to_s
    patron = Patron.find_by(access_token: token)
    return redirect_to login_path unless patron&.token_valid?

    if kind == :job
      job = patron.jobs.find_by(id: params[:id])
      return redirect_to login_path unless job
    end

    return redirect_to login_path unless patron.consume_access_token!(token)

    cookies.encrypted[:patron_id] = {
      value: patron.id,
      httponly: true,
      expires: 4.hours.from_now.to_time
    }

    redirect_to(kind == :dashboard ? dashboard_path : job_path(params[:id]))
  end

  def form_template_for(type)
    case type
    when 'fidget'    then :submit_fidget
    when 'assistive' then :submit_assistive
    when 'staff'     then :submit_staff
    else                  :submit_print
    end
  end

  def public_printable_models
    PrintableModel.joins(:category)
      .where(categories: { name: @type.capitalize })
      .order(:position)
  end

  def print_job_params
    params.require(:job).permit(
      :url,
      :filament_color,
      :notes,
      :pickup_location,
      :quantity,
      :slicer_weight,
      model_files: []
    )
  end
end
