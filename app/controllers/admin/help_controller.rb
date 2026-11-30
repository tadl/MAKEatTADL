module Admin
  class HelpController < BaseController
    def show
      authorize! :read, :dashboard
      @page_title = "Workflow guide"
      @statuses = Status.reorder(:position, :id)
      @policy = AutomationPolicy.current
    end
  end
end
