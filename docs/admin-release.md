# Admin release · Tuesday, December 15, 2026

The makerspace coordinator reviewed the interface on December 11. The release
candidate also includes fixes made after that review. Use synthetic requests
and an inbox controlled by the release team for acceptance.

## Before merging

- Fetch GitHub and confirm that the candidate contains the latest main commit.
  Recheck changes since the rehearsal, including every new migration. Record
  the candidate SHA and the revision actually running on Dokku.
- Require a passing Rails and browser CI run for the candidate. Run
  `bundle-audit check --update` and `brakeman --no-pager` locally.
- Verify a recent restorable PostgreSQL backup and a matching backup of the
  persistent Active Storage disk. Verify both old and new containers use the
  same storage mount. Check free space, available PostgreSQL connections, and
  memory for Puma plus a queue supervisor, dispatcher and worker.
- Confirm the installed Ruby buildpack supports the pinned Ruby. Verify libvips
  is available for photo variants. The app uses the bundled Tailwind CLI.
- Confirm Google OAuth callback configuration and the allowed Workspace domain,
  reCAPTCHA keys and hostname, Mailgun outbound settings, inbound route and
  webhook signing key, HTTPS host, stable secret key base, administrator access
  and the automation staff account. Check presence without printing secrets.
  Production refuses staff sign-in if `GOOGLE_DOMAIN` is blank.
- Check the existing scheduler and server timezone. The command in `app.json`
  runs at `0 12 * * *` in the scheduler's timezone. Avoid deployment during a
  maintenance run. Keep a single scheduled invocation and prevent overlapping
  old and new versions from changing records during cutover.

## Release and acceptance

1. After approval, merge into main and verify CI on the revision to ship.
   Deploy that revision separately. Dokku predeploy runs `bin/rails db:migrate`
   through Bundler. Preserve existing migration history, including timestamps
   earlier than the Mailgun migration. Never load the schema or seeds over an
   existing database. Check the duration of the staff contribution backfill.
2. Check startup and `/up`, then run these inside the running release.

   ```sh
   bin/rails db:abort_if_pending_migrations
   bin/rails solid_queue:check
   bin/rails make:release_check
   ```

   The last command is read-only and reports aggregate counts. It checks
   configuration presence, required reference data, queue heartbeats and
   failed mail. A passing result still needs live service checks. Investigate
   duplicate categories, active jobs with pickup dates, Ready jobs without
   completion dates and price discrepancies individually. Historical records
   are preserved. Backdating a completion can make an item immediately due
   for a reminder or abandonment. Preview the rules before resuming maintenance.
3. Verify staff and administrator sign-in separately. Confirm ordinary staff
   cannot change settings. Inspect historical jobs, photos, STL previews, saved
   model files and existing public catalog descriptions. Only FDM should be
   active if the installation previously offered FDM and resin. Print limits
   default to unlimited.
4. Submit a small authorized test request through the public CAPTCHA. Verify
   receipt, quote, independent login links, inbound email reply, the shared
   Needs response queue, private notes and manual resolution. Confirm a new
   reply stays visible after someone else opens the conversation. Check the
   pickup confirmation price and verify the job archives. Attempt a stale edit
   from another tab. Check a scan completion against statistics.
5. Review Administration → Automations and the three read-only previews.

   ```sh
   bin/rails print_jobs:info_requests_preview
   bin/rails print_jobs:pickup_reminders_preview
   bin/rails print_jobs:pickup_abandon_preview
   ```

   Keep output private. Check queue drainage and delivery history. Verify the
   next scheduled run completed and investigate any reported failures.

## Failure and rollback

- If migrations, startup, authentication, file access or delivery checks fail,
  pause intake and scheduled writes before deciding between a forward fix and
  a rollback. Keep the database and uploaded files together.
- Prefer a forward fix for queue or configuration issues. The Puma plugin
  runs Solid Queue against the primary PostgreSQL database. It stores failed
  jobs for review and removes completed jobs. Check the provider before any
  manual retry. A timeout can follow successful acceptance. Retry only a
  confirmed failed execution, never the entire queue indiscriminately.
- Before running the previous app, drain or account for outstanding work.
  The old version cannot process the new queue. Preserve the new tables and
  columns. Rolling back migrations can destroy new data.
- The previous public catalog reads the notes field. If anyone edited
  internal printing notes on a public model after launch, restrict public
  catalog access until those notes are protected. New login links require
  the new code. After rollback, affected patrons can request fresh links.
- Redeploy the recorded previous revision only with explicit authorization.
  Check health, authentication, files and delivery again, and reconcile
  requests and emails created during the incident. Restoring a backup is a
  separate recovery decision because it can lose writes after the backup.
