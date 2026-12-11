# Automations

The staff workflow guide shows what happens when someone submits, edits, or
collects a job. **Administration → Automations** controls the four nightly
rules on the custom admin branch.

## Staff edits and incoming requests

In **Edit job**, administrators can check **message override** above **Save changes**
to see which messages the current edits will generate. They can edit each message
before saving. The saved wording appears in the job conversation and in the email
to the patron. The override applies to that edit only.

| Trigger | Result | Patron notification |
| --- | --- | --- |
| Submit a public print or scan request | Creates a job and conversation; copies request notes into the conversation. Patron requests begin Pending; fidget, assistive, and staff print requests begin Approved. | Receipt email |
| Assign or change a printer | Copies the printer's print type. Moves eligible print jobs to In progress. Leaves cancelled, rejected, archived, ready, abandoned, and ongoing statuses unchanged. | None |
| First estimated weight on an existing Patron print job | Calculates the estimate; sets Information requested; starts a new response window and clears its reminder timestamp. | Quote message and email |
| First actual weight on an existing print job | Calculates cost; sets Ready for pickup and completion date; records finishing staff/time. | Completion message and email |
| First resin volume on an existing resin print job | Calculates cost; sets Ready for pickup and completion date; records finishing staff/time. | Completion message and email |
| Enter or re-enter Information requested | Records the explicit start of the response window and clears its reminder timestamp. | None from the status change alone |
| Patron replies through the portal or inbound email | Changes Information requested to Response received. Other statuses remain unchanged. | None |
| Staff posts a public conversation reply | Adds a patron-visible message. | Message email |
| Staff posts a staff note | Adds a message visible only to staff. | None |
| Staff includes `@username` | Forces the message to be a staff note. Each matching staff account gets a notification and mention email. Repeated mentions in the same message notify once. | None |
| Open a staff conversation | Records the view and clears only that staff member’s mentions. The shared Needs response queue remains open. | None |
| Public staff reply or Mark handled | Clears pending messages shown in this conversation. Later messages stay queued. | Only a public reply sends mail. |
| Change status to Cancelled or Rejected | Adds an explanatory patron-visible message. | Message email |
| Enter a pickup date | Archives the job. The Mark picked up action first checks the job is Ready for pickup. | None |

The preview and save paths use the same job transition rules. Every edit
checks the form revision under a row lock. An existing pickup date keeps the
job archived. Setting a date alongside final weight records completion without
a pickup notice. Cancellation and rejection take precedence over material
messages. Editing measurements on closed work cannot reopen it. On active work
the first estimate and actual measurement can still produce two notices in one
update. A late estimate cannot move a Ready job back to Information requested.

Calculated cost and staff-attribution fields cannot be supplied through the job
edit form. Patron and job type are fixed on existing jobs; attaching scan-result
model files keeps a scan job a scan job.

Setting estimated weight again after it already has a value recalculates its
cost but does not send another initial quote. Likewise, subsequent actual-weight
or resin-volume edits do not send the first-completion notification again.
Changing status to Ready for pickup manually records finishing staff and time
and fills a missing completion date on prints and scans without sending the
material-completion message.

Ongoing jobs suppress the first-weight quote and material-completion notifications.
Pickup-date archival, cancellation and rejection messages, and attribution still
apply when their own conditions are met. Scheduled tasks select other specific
statuses and do not process Ongoing jobs.

## Pricing

The retained pricing rules are FDM at $0.10 per gram with a $1 minimum, and resin
at $0.35 per milliliter with a $3 minimum. Assistive, Staff, and Fidget categories
have a zero cost. Changing category, print process or material updates the
calculated price. Clearing a measurement removes its calculated charge.

## Scheduled maintenance

### Managing rules in the app

An administrator can pause each rule, set its interval in whole calendar days,
and edit the message that goes into the job conversation and patron email.
Each message editor lists its available placeholders. For example, a quote
reminder can include `{estimate}`. The email subject, reply address, and
patron login link come from the mailer.

Use **Preview changes** to see example messages with fictional details and counts of
jobs eligible today under the proposed settings. Saving records the change in
the activity log. The nightly batch reads the saved policy and calendar date
once at startup. Individually invoked tasks read the policy when they start.
Shortening an interval or resuming a paused rule can make existing jobs due.
The workflow guide shows the saved schedule to operational staff.

| Rule | Default | Applies to |
| --- | --- | --- |
| Quote reminder | Every 7 days | Patron print job with a positive estimate and an unanswered, dated information request |
| Cancel unanswered request | After 14 days | Print job still in Information requested with a dated request, including jobs without a positive estimate |
| Pickup reminder | Every 7 days | Print or scan job ready for pickup with a completion date |
| Mark abandoned | After 30 days | Print or scan job still ready for pickup with a completion date |

Reminder intervals start at the information request or completion date, then
start again when a reminder is sent. An enabled cancellation or abandonment
takes precedence on its due date. Pausing that status change allows the
corresponding reminders to continue if enabled. When both rules are enabled,
the first reminder must come before the status change.

### Scheduler and delivery

The tracked application configuration requests
`rake print_jobs:nightly_maintenance` daily at `0 12 * * *`. The scheduler's own
timezone and the live installed schedule must be checked on the deployment host;
this document describes repository configuration, not a verified production run.

The batch runs these tasks in order:

1. `print_jobs:info_requests_nudge_and_cancel` handles quote reminders and
   cancellation. Automatic cancellation uses the configured notice. A staff
   member cancelling a job manually uses the existing job-status message.
2. `print_jobs:send_pickup_reminders` handles pickup reminders.
3. `print_jobs:abandon_overdue_pickups` handles abandonment and its notice.

Preview tasks are `print_jobs:info_requests_preview`,
`print_jobs:pickup_reminders_preview`, and `print_jobs:pickup_abandon_preview`.
The CLI previews report eligible job IDs and counts using the same queries
as the admin preview. They do not send messages or change jobs. Live tasks
recheck eligibility under a job lock before acting.

The tasks require the configured automation staff account. They set the current
staff/audit actor to that account and restore the prior context afterward.
Maintenance emails are delivered synchronously before a task process exits.
Reminder timestamps are written only after successful delivery. If a job
fails, later jobs and sections still run. The task reports a failure at the
end. Live rules refuse to run with delivery disabled. Older jobs with a pickup
date never receive overdue reminders or terminal actions.

Database changes for a single job roll back if delivery raises. A mail
provider can accept a message before the transaction commits, so review job and
delivery history before manually retrying a failed section.

## Delivery, links, and inbound email

Ordinary web requests enqueue mail in Solid Queue on the primary database.
The queued row commits with the application write. Puma runs the supervisor,
dispatcher and worker in production. Completed jobs are removed, and failed
deliveries appear as a count under Administration → Automations. Connection
refusals, connection timeouts, name resolution errors, and HTTP 429 and 503
responses receive up to four attempts. Check provider history before retrying
ambiguous failures. Development delivers inline and tests use the test adapter.

Each rendered email receives an independent single-use link valid for seven
days. Only the digest is stored for new links. A second email leaves prior
unused links valid. Sign-out and account email changes revoke remaining links.
The nightly run prunes expired grants. The reply address
contains the conversation token, which must remain stable across interface
changes. Staff mention emails link to the custom staff conversation.

Inbound email requires a valid Mailgun signature and configured signing key.
The receiver rejects expired or future timestamps and acknowledges repeat
deliveries without duplicating messages. It resolves the recipient's
conversation token and requires the sender address to match the job's patron.
Its created patron message follows the same Information requested → Response
received callback as a portal reply.

## Source and verification

Scheduled policy lives in `AutomationPolicy`, eligibility in
`ScheduledAutomations`, and notice wording in `AutomationMessage`.
The Rake tasks invoke `lib/print_jobs_tasks.rb` to apply the rules. Event-based rules live in `app/models/job.rb`,
`app/models/print_job.rb`, `app/models/message.rb`, the mailers, and
`app/controllers/inbound_controller.rb`. Conversation posting and read receipts
live in `app/controllers/admin/jobs_controller.rb`; the public controller retains
submission and magic-link handling.

Regression tests cover model transitions, attribution, response windows,
scheduled delivery/failure behavior, signed inbound email, and the replacement
staff actions. Passing local tests does not establish live mail delivery,
provider login, or production scheduler execution.
