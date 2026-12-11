module Admin
  class AutomationsController < BaseController
    before_action { authorize! :manage, AutomationPolicy }
    before_action { @page_title = "Automations" }
    before_action :read_draft, only: [:preview, :update]
    rescue_from ActiveRecord::StaleObjectError, with: :show_latest_settings

    def show
      @policy = AutomationPolicy.current
      @failed_deliveries = ApplicationMailDeliveryJob.failed_count
      load_due_counts
    end

    def preview
      @policy = AutomationPolicy.current
      apply_draft
      return render :show, status: :unprocessable_content unless @policy.valid?

      @preview = true
      load_due_counts
      render :show
    end

    def update
      AutomationPolicy.transaction do
        @policy = AutomationPolicy.for_update!
        apply_draft
        @policy.save!
      end
      redirect_to admin_automations_path, notice: "Automation settings saved.", status: :see_other
    rescue ActiveRecord::RecordInvalid => error
      @policy = error.record
      render :show, status: :unprocessable_content
    end

    private

    def read_draft
      attributes = params.expect(automation_policy: %i[
        lock_version
        quote_reminder_enabled quote_reminder_days quote_reminder_message
        auto_cancel_enabled auto_cancel_days auto_cancel_message
        pickup_reminder_enabled pickup_reminder_days pickup_reminder_message
        auto_abandon_enabled auto_abandon_days auto_abandon_message
      ])
      @version = attributes.expect(:lock_version).to_s
      @changes = attributes.except(:lock_version).to_h
      valid_flags = @changes.all? { |key, value| !key.end_with?("_enabled") || %w[0 1 false true].include?(value.to_s) }
      head :bad_request unless @version.match?(/\A\d+\z/) && valid_flags && @changes.present?
    end

    def apply_draft
      raise ActiveRecord::StaleObjectError.new(@policy, "update") unless @policy.lock_version.to_s == @version

      @policy.assign_attributes(@changes)
    end

    def load_due_counts
      @due_counts = ScheduledAutomations.new(policy: @policy, today: Date.current).due_counts
    end

    def show_latest_settings
      show
      flash.now[:alert] = "Another administrator updated these settings. Review the latest values below and reapply your changes."
      render :show, status: :conflict
    end
  end
end
