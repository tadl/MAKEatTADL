module Admin
  class PatronsController < BaseController
    include Admin::Exportable

    SEARCH_LIMIT = 20

    before_action :load_patron, only: %i[show edit update destroy merge]

    def index
      authorize! :read, Patron
      @page_title = "Patrons"
      @query = params[:q].to_s.strip.first(200)
      @patrons = paginate_scope(filtered_patrons.order(Arel.sql("LOWER(patrons.email) ASC"), :id))
      @job_counts = Job.where(patron_id: @patrons.map(&:id)).group(:patron_id).count
    end

    def search
      authorize! :create, Job
      authorize! :read, Patron
      @query = params[:patron_search].to_s.strip.first(254)
      return render json: { patrons: [], more: false } if @query.length < 2

      matches = filtered_patrons
        .order(Arel.sql("LOWER(patrons.email) = ? DESC", @query.downcase), :name, :email, :id)
        .limit(SEARCH_LIMIT + 1).select(:id, :name, :email).to_a
      render json: { patrons: matches.first(SEARCH_LIMIT).as_json(only: %i[id name email]), more: matches.size > SEARCH_LIMIT }
    end

    def show
      authorize! :read, @patron
      @page_title = @patron.name.presence || @patron.email
      @jobs = paginate_scope(@patron.jobs.includes(:status, :category).order(created_at: :desc, id: :desc))
    end

    def new
      authorize! :create, Patron
      @patron = Patron.new
      @page_title = "New patron"
    end

    def create
      authorize! :create, Patron
      @patron = Patron.new(patron_params)
      @page_title = "New patron"

      if @patron.save
        redirect_to admin_patron_path(@patron), notice: "Patron created."
      else
        render :new, status: :unprocessable_content
      end
    rescue ActiveRecord::RecordNotUnique
      @patron.errors.add(:email, "has already been taken")
      render :new, status: :unprocessable_content
    end

    def edit
      authorize! :update, @patron
      @page_title = "Edit patron"
    end

    def update
      authorize! :update, @patron
      @page_title = "Edit patron"

      if @patron.update(patron_params)
        redirect_to admin_patron_path(@patron), notice: "Patron updated."
      else
        render :edit, status: :unprocessable_content
      end
    rescue ActiveRecord::RecordNotUnique
      @patron.errors.add(:email, "has already been taken")
      render :edit, status: :unprocessable_content
    end

    def destroy
      authorize! :destroy, @patron
      @patron.destroy!
      redirect_to admin_patrons_path, notice: "Patron deleted."
    rescue ActiveRecord::RecordNotDestroyed, ActiveRecord::InvalidForeignKey
      redirect_to admin_patron_path(@patron), alert: "This patron could not be deleted. Check their associated records."
    end

    def bulk_destroy
      authorize! :destroy, Patron
      ids = Array(params[:ids]).map(&:to_s).select { |id| id.match?(/\A[1-9]\d*\z/) }.uniq
      if ids.empty? || ids.length > 100
        redirect_to admin_patrons_path, alert: "Select between 1 and 100 patrons to delete."
        return
      end

      deleted = 0
      Patron.transaction do
        Patron.where(id: ids).find_each do |patron|
          authorize! :destroy, patron
          patron.destroy!
          deleted += 1
        end
      end
      redirect_to admin_patrons_path, notice: "#{deleted} #{'patron'.pluralize(deleted)} deleted."
    rescue ActiveRecord::RecordNotDestroyed, ActiveRecord::InvalidForeignKey
      redirect_to admin_patrons_path, alert: "The selected patrons could not be deleted. No patrons were deleted."
    end

    def export
      authorize! :export, Patron
      @query = params[:q].to_s.strip.first(200)
      filename = "patrons-#{Date.current.iso8601}"
      csv = request.format.html? || request.format.csv?
      scope = filtered_patrons.select(:id, :name, :email, :created_at).order(:id)
      records = Admin::RecordExport.new(scope) do |patron|
        { id: patron.id, name: patron.name, email: patron.email,
          created_at: csv ? patron.created_at.iso8601 : patron.created_at }
      end
      case request.format.symbol
      when :html, :csv
        stream_export records.csv(%w[ID Name Email Created]), filename: "#{filename}.csv", type: "text/csv"
      when :json
        stream_export records.json, filename: "#{filename}.json", type: "application/json"
      when :xml
        stream_export records.xml(root: "patrons", skip_types: true), filename: "#{filename}.xml", type: "application/xml"
      else
        head :not_acceptable
      end
    end

    def merge
      authorize! :merge_patron, @patron
      @page_title = "Merge patron"
      @query = params[:q].to_s.strip.first(200)
      @merge_candidates = filtered_patrons.where.not(id: @patron.id)
        .order(Arel.sql("LOWER(patrons.email) ASC"), :id).limit(100)

      return unless request.post?

      winner = Patron.find_by(id: params[:target_patron_id])
      unless winner
        @patron.errors.add(:base, "Choose the patron record to keep.")
        render :merge, status: :unprocessable_content
        return
      end

      result = PatronMergeService.call(winner: winner, loser: @patron)
      redirect_to admin_patron_path(result.winner),
        notice: "Patrons merged. Moved #{result.jobs_moved} #{'job'.pluralize(result.jobs_moved)} and #{result.messages_moved} #{'message'.pluralize(result.messages_moved)}."
    rescue PatronMergeService::MergeError => error
      @patron.errors.add(:base, error.message)
      render :merge, status: :unprocessable_content
    end

    private

    def load_patron
      @patron = Patron.find(params[:id])
    end

    def patron_params
      # Authentication tokens and job ownership are not contact fields.
      params.expect(patron: %i[name email])
    end

    def filtered_patrons
      scope = Patron.all
      if @query.present?
        query = "%#{Patron.sanitize_sql_like(@query)}%"
        scope = scope.where("patrons.name ILIKE :query OR patrons.email ILIKE :query", query: query)
      end
      scope
    end
  end
end
