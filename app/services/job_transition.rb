# Both the message preview and the save path use this decision. Only apply!
# mutates the job, before admission checks and auditing see its final status.
class JobTransition
  attr_reader :messages

  def initialize(job)
    @job = job
    @status_code = job.status&.code
    @messages = {}
    decide
  end

  def apply!
    @job.status = Status.find_by!(code: @status_code) if @status_code != @job.status&.code
    case @status_code
    when "information_requested"
      if @job.will_save_change_to_status_id? || messages.key?("quote")
        @job.information_requested_at = Time.current
        @job.last_quote_reminder_sent_at = nil
      end
    when "in_progress"
      if @job.will_save_change_to_status_id?
        @job.started_by ||= Current.staff_user
        @job.started_at ||= Time.current
      end
    when "ready_for_pickup"
      record_completion(Date.current) if @job.will_save_change_to_status_id? || completion_entered?
    when "archived"
      # A single edit can record both production and collection.
      record_completion(@job.pickup_date) if @job.pickup_date && @job.will_save_change_to_pickup_date? && completion_entered?
    end
  end

  private

  def decide
    if @job.pickup_date.present?
      @status_code = "archived"
      return
    end

    if @job.persisted? && @job.will_save_change_to_status_id?
      case @status_code
      when "cancelled" then messages["cancellation"] = Current.automation_cancellation_message || cancellation_message
      when "rejected" then messages["rejection"] = rejection_message
      end
    end
    return if Job::INACTIVE_STATUS_CODES.include?(@status_code) || @status_code == "ongoing"
    return unless @job.is_a?(PrintJob)

    if @status_code != "ready_for_pickup" && @job.will_save_change_to_assigned_printer_id? && @job.assigned_printer
      @status_code = "in_progress"
    end
    # Pre-filled catalog weights and imported measurements are not edits.
    return if @job.new_record?

    if @status_code != "ready_for_pickup" && first_value?(:slicer_weight) && @job.category&.name == "Patron"
      messages["quote"] = quote_message
      @status_code = "information_requested"
    end
    if completion_entered?
      if resin_volume_entered?
        messages["resin_completion"] = completion_message("resin print")
      else
        messages["completion"] = completion_message("print")
      end
      @status_code = "ready_for_pickup"
    end
  end

  def completion_entered?
    @job.is_a?(PrintJob) && (first_value?(:actual_weight) || resin_volume_entered?)
  end

  def resin_volume_entered?
    first_value?(:resin_volume_ml) && @job.resin_print?
  end

  def first_value?(field)
    change = @job.attribute_change_to_be_saved(field)
    change && change.first.blank? && change.last.present?
  end

  def record_completion(date)
    @job.completion_date ||= date
    @job.finished_by ||= Current.staff_user
    @job.finished_at ||= Time.current
  end

  def quote_message
    <<~TEXT.strip
      Hello,

      The estimated cost for this order is $#{format('%.2f', @job.calculated_slicer_cost)}.
      If that sounds ok, let us know and we’ll add you to the queue.

      Thank you
    TEXT
  end

  def completion_message(print_label)
    location_name = PickupLocation.find_by(code: @job.pickup_location)&.name || @job.pickup_location
    <<~TEXT.strip
      Hello,

      Your #{print_label} is complete and ready for pickup at #{location_name}.
      The total cost is $#{format('%.2f', @job.calculated_actual_cost)}.

      Thank you for using our service!
    TEXT
  end

  def cancellation_message
    job_label = @job.is_a?(PrintJob) ? "print" : "scan"
    <<~TEXT.strip
      Hello,

      We’re writing to let you know your #{job_label} request ##{@job.id} has been cancelled.

      If you have any questions or would like to resubmit, just reply to this message.
    TEXT
  end

  def rejection_message
    job_label = @job.is_a?(PrintJob) ? "print" : "scan"
    <<~TEXT.strip
      Hello,

      We reviewed your #{job_label} request ##{@job.id}, and unfortunately it has been rejected.
      This can happen for a few reasons (e.g., technical limitations, safety concerns, or policy).

      If you’d like help adjusting the model or have questions about next steps, reply here and we’ll be glad to assist.
    TEXT
  end
end
