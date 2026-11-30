require "test_helper"

class AutomationPolicyTest < ActiveSupport::TestCase
  test "reading defaults leaves the database untouched" do
    assert_no_difference -> { AutomationPolicy.count } do
      policy = AutomationPolicy.current
      assert_equal [7, 14, 7, 30], [policy.quote_reminder_days, policy.auto_cancel_days,
        policy.pickup_reminder_days, policy.auto_abandon_days]
      assert ScheduledAutomations::RULES.all? { |rule| policy["#{rule}_enabled"] }
      assert_predicate policy, :valid?
    end
  end

  test "intervals must be whole days and an enabled reminder must precede an enabled status change" do
    policy = AutomationPolicy.current
    [nil, 0, -1, "1.5", "one", 3651].each do |value|
      policy.pickup_reminder_days = value
      assert_not policy.valid?
      assert_predicate policy.errors[:pickup_reminder_days], :present?
    end
    policy.assign_attributes(pickup_reminder_days: 32, quote_reminder_days: 14)
    assert_not policy.valid?
    assert_predicate policy.errors[:auto_cancel_days], :present?
    assert_predicate policy.errors[:auto_abandon_days], :present?
    policy.assign_attributes(auto_cancel_enabled: false, auto_abandon_enabled: false)
    assert_predicate policy, :valid?
  end

  test "a settings change records its author and restoring built-in wording removes the override" do
    editor = create_staff_user(admin: true)
    policy = AutomationPolicy.for_update!
    edited = "First line.\n\nSecond line."
    Audited.audit_class.as_user(editor) do
      policy.update!(auto_cancel_days: 21, quote_reminder_message: edited.gsub("\n", "\r\n"))
    end
    audit = policy.audits.last
    assert_equal editor, audit.user
    assert_equal [14, 21], audit.audited_changes["auto_cancel_days"]
    assert_equal [nil, edited], audit.audited_changes["quote_reminder_message"]
    assert_equal edited, AutomationPolicy.current.message_template(:quote_reminder)

    policy.update!(quote_reminder_message: AutomationMessage.default(:quote_reminder).gsub("\n", "\r\n"))
    assert_nil policy.reload.quote_reminder_message
    assert_equal AutomationMessage.default(:quote_reminder), policy.message_template(:quote_reminder)
  end
end
