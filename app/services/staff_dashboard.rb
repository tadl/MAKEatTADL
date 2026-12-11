class StaffDashboard
  attr_reader :statuses, :job_counts, :ready_jobs, :pickup_location_names,
              :response_counts, :mention_counts, :message_jobs, :totals, :pages, :page_counts

  def initialize(staff_user:, params: {})
    @per_page = staff_user.per_page
    @params = params
    @totals = {}
    @pages = {}
    @page_counts = {}
    @statuses = Status.order(:position).to_a
    @job_counts = Job.group(:status_id).count
    @pickup_location_names = PickupLocation.pluck(:code, :name).to_h

    ready_status = statuses.find { |status| status.code == "ready_for_pickup" }
    @totals[:pickup] = job_counts.fetch(ready_status&.id, 0)
    ready = Job.where(status: ready_status).includes(:patron)
      .order(Arel.sql("COALESCE(completion_date, created_at) ASC"), :id)
    @ready_jobs = page(ready, :pickup, totals[:pickup]).to_a
    @response_counts = by_job(Message.needing_response.joins(:conversation), :responses)
    mentions = Notification.unread.where(staff_user: staff_user).joins(message: :conversation)
    @mention_counts = by_job(mentions, :mentions)
    @message_jobs = Job.where(id: response_counts.keys | mention_counts.keys)
      .includes(:patron).index_by(&:id)
  end

  private

  def by_job(scope, key)
    @totals[key] = scope.count
    jobs = scope.distinct.count("conversations.job_id")
    grouped = scope.group("conversations.job_id").order(Arel.sql("MIN(messages.created_at), conversations.job_id"))
    page(grouped, key, jobs).count
  end

  def page(scope, key, size)
    @page_counts[key] = [(size + @per_page - 1) / @per_page, 1].max
    requested = Integer(@params["#{key}_page"], exception: false) || 1
    @pages[key] = requested.clamp(1, page_counts[key])
    scope.offset((pages[key] - 1) * @per_page).limit(@per_page)
  end
end
