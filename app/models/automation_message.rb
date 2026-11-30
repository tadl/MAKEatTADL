# frozen_string_literal: true

module AutomationMessage
  MAX_LENGTH = 4000
  PLACEHOLDER = /\{([a-z_]+)\}/
  TOKENS = {
    quote_reminder: %w[job_id job_type estimate policy_days],
    auto_cancel: %w[job_id job_type policy_days],
    pickup_reminder: %w[job_id job_type pickup_location price waiting_time policy_days],
    auto_abandon: %w[job_id job_type pickup_location price waiting_time policy_days]
  }.freeze

  DEFAULTS = {
    quote_reminder: <<~'TEXT'.strip,
      Hello,

      Just checking in — the estimated cost for this order is {estimate}.
      If that sounds ok, reply here and we’ll add you to the print queue.

      Thank you
    TEXT
    auto_cancel: <<~'TEXT'.strip,
      Hello,

      We’re writing to let you know your {job_type} request #{job_id} has been cancelled.

      If you have any questions or would like to resubmit, just reply to this message.
    TEXT
    pickup_reminder: <<~'TEXT'.strip,
      This is just a friendly reminder from MAKE at TADL that your 3D {job_type} job (#{job_id}) is ready for pickup at {pickup_location}.

      It’s been {waiting_time} since your {job_type} was ready. The total cost is {price}.

      If you’ve already picked up your {job_type}, thank you! If not, stop by whenever you’re ready. Let us know if you have questions.
    TEXT
    auto_abandon: <<~'TEXT'.strip,
      Hello,

      Your 3D {job_type} job (#{job_id}) has been ready for pickup for {waiting_time} and has now been marked as abandoned per our policy.
      If this is a mistake, reply here and we’ll work with you on next steps.

      Thank you,
      MAKE@TADL
    TEXT
  }.freeze

  SAMPLE = {
    "job_id" => "123", "job_type" => "print", "estimate" => "$3.50",
    "pickup_location" => "Example Branch", "price" => "$3.25"
  }.freeze

  module_function

  def default(rule)
    DEFAULTS.fetch(rule.to_sym)
  end

  def tokens(rule)
    TOKENS.fetch(rule.to_sym)
  end

  def validation_error(rule, template)
    return if template.nil?
    return "must include a message" if template.blank?
    return "must be at most #{MAX_LENGTH} characters" if template.size > MAX_LENGTH
    return "must be plain text" if template.match?(/<[A-Za-z!\/?%]|[\x00-\x08\x0B\x0C\x0E-\x1F]/)
    if template.gsub(PLACEHOLDER, "").match?(/[{}]/)
      return "has an incomplete placeholder. Use a name in single braces, such as {job_id}"
    end

    names = template.scan(PLACEHOLDER).flatten
    unknown = names.find { |name| !tokens(rule).include?(name) }
    "contains an unavailable placeholder {#{unknown}}" if unknown
  end

  def render(rule, template, job:, policy:, today: Date.current)
    substitute(rule, template) do |name|
      case name
      when "job_id" then job.id.to_s
      when "job_type" then job.is_a?(ScanJob) ? "scan" : "print"
      when "estimate" then price_text(job.slicer_cost)
      when "price" then price_text(job.actual_cost)
      when "pickup_location" then PickupLocation.find_by(code: job.pickup_location)&.name || job.pickup_location
      when "waiting_time" then day_count((today - job.completion_date).to_i)
      when "policy_days" then policy.public_send("#{rule}_days").to_s
      end
    end
  end

  def sample(rule, template, policy:)
    substitute(rule, template) do |name|
      case name
      when "waiting_time" then day_count(policy.public_send("#{rule}_days").to_i)
      when "policy_days" then policy.public_send("#{rule}_days").to_s
      else SAMPLE.fetch(name)
      end
    end
  end

  def substitute(rule, template)
    text = template || default(rule)
    error = validation_error(rule, text)
    raise ArgumentError, error if error

    values = {}
    text.gsub(PLACEHOLDER) do
      name = Regexp.last_match(1)
      values.fetch(name) { values[name] = yield(name) }
    end
  end
  private_class_method :substitute

  def day_count(days)
    "#{days} #{'day'.pluralize(days)}"
  end
  private_class_method :day_count

  def price_text(amount)
    amount.nil? ? "not yet recorded" : format("$%.2f", amount)
  end
  private_class_method :price_text
end
