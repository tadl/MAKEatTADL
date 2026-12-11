namespace :make do
  desc "Check release prerequisites and historical anomalies without changing records or sending mail"
  task release_check: :environment do
    abort "Unapplied migrations. Check the release log." if ActiveRecord::Base.connection_pool.migration_context.needs_migration?

    failures = []
    required = %w[GOOGLE_DOMAIN GOOGLE_CLIENT_ID GOOGLE_CLIENT_SECRET MAILGUN_DOMAIN MAILGUN_API_KEY
                  RECAPTCHA_SITE_KEY RECAPTCHA_SECRET_KEY]
    missing = required.select { |name| ENV[name].blank? }
    missing << "MAILGUN_WEBHOOK_SIGNING_KEY" if ENV["MAILGUN_WEBHOOK_SIGNING_KEY"].blank? && ENV["MAILGUN_SIGNING_KEY"].blank?
    failures << "Missing settings: #{missing.join(', ')}" if missing.any?
    failures << "No administrator" unless StaffUser.where(admin: true).exists?
    failures << "No automation account" unless StaffUser.exists?(email: StaffUser::AUTOMATION_EMAIL)
    failures << "No active pickup location" unless PickupLocation.active.exists?
    failures << "FDM unavailable" unless PrintType.active.exists?(code: "fdm")
    statuses = Status::SYSTEM_CODES - Status.pluck(:code)
    failures << "Missing status codes: #{statuses.join(', ')}" if statuses.any?
    categories = Category::SYSTEM_NAMES - Category.pluck(:name)
    failures << "Missing categories: #{categories.join(', ')}" if categories.any?

    if Rails.env.production?
      failures << "Outbound delivery is disabled" unless ApplicationMailer.perform_deliveries
      processes = SolidQueue::Process.where(last_heartbeat_at: 2.minutes.ago..).distinct.pluck(:kind)
      (%w[Dispatcher Worker] - processes).each { |kind| failures << "No recent Solid Queue #{kind} heartbeat" }
    end

    failed = ApplicationMailDeliveryJob.failed_count
    failures << "#{failed} failed email deliveries" if failed.positive?
    puts "Mail jobs awaiting execution or review: #{SolidQueue::Job.where(class_name: ApplicationMailDeliveryJob.name).count}"
    puts "Nightly eligibility: #{ScheduledAutomations.new.due_counts.inspect}"
    puts "Duplicate category names: #{Category.group(:name).having('COUNT(*) > 1').count.size}"
    puts "Picked up but still active: #{Job.active.where.not(pickup_date: nil).count}"
    puts "Ready without completion date: #{Job.with_status('ready_for_pickup').where(completion_date: nil).count}"
    ready = PrintJob.with_status("ready_for_pickup").includes(:category, :assigned_printer)
    mismatches = ready.find_each.count { |job| job.actual_cost != job.calculated_actual_cost }
    puts "Ready prices differing from current pricing: #{mismatches}"
    puts "Active print types: #{PrintType.active.count}"
    abort failures.join("\n") if failures.any?
    puts "Release prerequisites passed. Review the counts and perform the live checks."
  end
end
