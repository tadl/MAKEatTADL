require "test_helper"

class AutomationMessageTest < ActiveSupport::TestCase
  test "each built-in message is valid and previews without reading a job" do
    policy = AutomationPolicy.new(auto_abandon_days: 45)
    queries = capture_selects do
      %i[quote_reminder auto_cancel pickup_reminder auto_abandon].each do |rule|
        assert_nil AutomationMessage.validation_error(rule, AutomationMessage.default(rule))
        message = AutomationMessage.sample(rule, nil, policy: policy)
        assert_predicate message, :present?
        assert_no_match(/[{}]/, message)
      end
      assert_includes AutomationMessage.sample(:auto_abandon, nil, policy: policy), "45 days"
    end
    assert_empty queries
  end

  test "templates reject unknown, misplaced and incomplete placeholders, markup and control characters" do
    assert_nil AutomationMessage.validation_error(:quote_reminder, nil)
    ["", " \n", "x" * 4001, "{job_id", "job_id}", "{{job_id}}", "{job.id}",
     "{price}", "{patron_email}", "<strong>Notice</strong>", "<%= 1 + 1 %>", "Text\0"].each do |text|
      assert_predicate AutomationMessage.validation_error(:quote_reminder, text), :present?
      assert_raises(ArgumentError) { AutomationMessage.sample(:quote_reminder, text, policy: AutomationPolicy.new) }
    end
    assert_nil AutomationMessage.validation_error(:quote_reminder, "x" * 4000)
    assert_nil AutomationMessage.validation_error(:quote_reminder, "Our estimate is < $5.")
  end

  test "pickup wording uses scan type, real elapsed calendar days, and distinguishes a free job from an unpriced job" do
    policy = AutomationPolicy.new(pickup_reminder_days: 4)
    today = Date.new(2026, 6, 1)
    location = ensure_pickup_location(code: "example-pickup", name: "Example {price} Branch")
    job = create_scan_job(status_code: "ready_for_pickup", attrs: { completion_date: today - 1, pickup_location: location.code })
    text = 'Pickup for {job_type} #{job_id} at {pickup_location} after {waiting_time}. Price: {price}. Interval: {policy_days}.'

    result = AutomationMessage.render(:pickup_reminder, text, job: job, policy: policy, today: today)
    assert_equal "Pickup for scan ##{job.id} at Example {price} Branch after 1 day. Price: not yet recorded. Interval: 4.", result
    job.actual_cost = 0
    assert_equal "$0.00", AutomationMessage.render(:pickup_reminder, "{price}", job: job, policy: policy)
  end

  test "repeated estimate placeholders are substituted literally into custom wording" do
    job = create_print_job(attrs: { slicer_cost: 5.75 })
    template = "Estimate {estimate}.\nReply if {estimate} works for you. 100% optional."
    assert_equal "Estimate $5.75.\nReply if $5.75 works for you. 100% optional.",
      AutomationMessage.render(:quote_reminder, template, job: job, policy: AutomationPolicy.new)
  end
end
