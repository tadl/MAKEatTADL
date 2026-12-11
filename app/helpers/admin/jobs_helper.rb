module Admin::JobsHelper
  def job_group_tabs
    filters = job_list_filters.except("page")
    group = filters.fetch("scope", "active")
    pending = @statuses.find { |status| status.code == "pending" }
    tabs = []
    if pending
      pending_selected = group == "active" && filters["status_id"] == pending.id.to_s
      tabs << ["Pending", filters.merge("scope" => "active", "status_id" => pending.id), pending_selected]
      filters = filters.except("status_id") if pending_selected
    end
    %w[active inactive ongoing all].each do |scope|
      label = scope == "all" ? "All jobs" : scope.capitalize
      tabs << [label, filters.merge("scope" => scope), group == scope && !pending_selected]
    end
    tabs
  end

  def job_list_back_link
    filters = job_list_filters
    status_id = filters["status_id"]
    if status_id
      status = @job.status_id.to_s == status_id ? @job.status : Status.find_by(id: status_id)
    end
    group = filters["scope"]
    label = if status
      "#{status.name} jobs"
    elsif filters["worked_by"] == "me"
      "Jobs I’ve worked on"
    elsif filters.except("scope", "page", "per_page", "sort", "direction").any?
      "Filtered jobs"
    elsif %w[active inactive ongoing all].include?(group)
      "#{group.capitalize} jobs"
    else
      "Jobs"
    end
    link_to "← #{label}", admin_jobs_path(filters), class: "admin-muted text-sm hover:underline"
  end
end
