module Admin
  class SettingsController < BaseController
    before_action { authorize! :manage, PrintRequestSettings }

    def show
      @settings = PrintRequestSettings.current
    end

    def update
      fields = params.expect(print_request_settings: %i[lock_version jobs_per_period period_days concurrent_jobs])
      version = fields.expect(:lock_version).to_s
      changes = fields.except(:lock_version)
      return head :bad_request unless version.match?(/\A\d+\z/) && changes.present?

      PrintRequestSettings.transaction do
        @settings = PrintRequestSettings.lock.find_or_create_by!(id: 1)
        raise ActiveRecord::StaleObjectError.new(@settings, "update") unless version == @settings.lock_version.to_s

        @settings.update!(changes)
      end
      redirect_to admin_settings_path, notice: "Print request limits saved.", status: :see_other
    rescue ActiveRecord::RecordInvalid
      render :show, status: :unprocessable_content
    rescue ActiveRecord::StaleObjectError
      @settings = PrintRequestSettings.current
      flash.now[:alert] = "Another administrator updated these settings. Review the latest values and reapply your changes."
      render :show, status: :conflict
    end
  end
end
