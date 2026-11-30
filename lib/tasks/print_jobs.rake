namespace :print_jobs do
  desc "Preview quote reminders and cancellations for unanswered requests"
  task info_requests_preview: :environment do
    PrintJobsTasks.run_rules(%i[quote_reminder auto_cancel], preview: true)
  end

  desc "Send quote reminders and cancel overdue unanswered requests"
  task info_requests_nudge_and_cancel: :environment do
    PrintJobsTasks.run_rules(%i[quote_reminder auto_cancel], preview: false)
  end

  desc "Preview pickup reminders due today"
  task pickup_reminders_preview: :environment do
    PrintJobsTasks.run_rules([:pickup_reminder], preview: true)
  end

  desc "Send pickup reminders for eligible jobs"
  task send_pickup_reminders: :environment do
    PrintJobsTasks.run_rules([:pickup_reminder], preview: false)
  end

  desc "Preview jobs due to be marked abandoned"
  task pickup_abandon_preview: :environment do
    PrintJobsTasks.run_rules([:auto_abandon], preview: true)
  end

  desc "Mark overdue jobs as abandoned and notify patrons"
  task abandon_overdue_pickups: :environment do
    PrintJobsTasks.run_rules([:auto_abandon], preview: false)
  end

  desc "Nightly maintenance: process unanswered requests, pickup reminders, and overdue pickups"
  task nightly_maintenance: :environment do
    PrintJobsTasks.run_nightly_tasks
  end
end
