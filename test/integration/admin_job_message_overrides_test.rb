require "test_helper"

class AdminJobMessageOverridesTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    ensure_base_lookups!
    @admin = create_staff_user(email: "admin@example.com", admin: true)
    sign_in(@admin)
    @job = create_print_job
  end

  test "preview and save use the same quote and completion events without preview side effects" do
    fields = { slicer_weight: "21", actual_weight: "15" }
    assert_no_enqueued_emails do
      assert_no_difference ["Message.count", "JobContribution.count", "Audited::Audit.count"] do
        post preview_messages_admin_job_path(@job), params: { job: fields }, as: :json
      end
    end
    assert_response :success
    preview = response.parsed_body
    assert_equal %w[quote completion], preview["messages"].keys
    assert_includes preview["messages"]["quote"], "$2.10"
    assert_includes preview["messages"]["completion"], "$1.50"
    assert_includes preview["messages"]["completion"], "Woodmere"
    assert_nil @job.reload.slicer_weight
    assert_equal "pending", @job.status.code

    edited = { completion: "Please pick up your print at the desk.", quote: "Your price estimate is $2.10." }
    assert_enqueued_emails 2 do
      patch admin_job_path(@job), params: { job_revision: JobMessageOverride.revision(@job.reload), job: fields, message_override: { enabled: "1", digest: preview["digest"], messages: edited } }
    end
    assert_redirected_to admin_job_path(@job)
    assert_equal "ready_for_pickup", @job.reload.status.code
    assert_equal @admin, @job.finished_by
    assert_equal [edited[:quote], edited[:completion]], @job.conversation.messages.order(:id).pluck(:body)
    @job.conversation.messages.each do |msg|
      assert_equal @admin, msg.author
      assert_enqueued_email_with JobMailer, :notify_patron, args: [msg]
    end
  end

  test "only admins can preview or override on an existing job" do
    get edit_admin_job_path(@job)
    assert_select 'input[name="message_override[enabled]"]'
    get new_admin_job_path
    assert_select 'input[name="message_override[enabled]"]', count: 0
    sign_in(create_staff_user(email: "operator@example.com"))
    get edit_admin_job_path(@job)
    assert_select 'input[name="message_override[enabled]"]', count: 0
    fields = { status_id: Status.find_by!(code: "rejected").id }
    assert_no_enqueued_emails do
      post preview_messages_admin_job_path(@job), params: { job: fields }, as: :json
      assert_response :forbidden
      patch admin_job_path(@job), params: { job_revision: JobMessageOverride.revision(@job.reload), job: fields, message_override: { enabled: "1", messages: { rejection: "Forged" } } }
      assert_response :forbidden
    end
    assert_equal "pending", @job.reload.status.code
  end

  test "changed price or a competing edit invalidates the preview before sending" do
    fields = { slicer_weight: "22" }
    post preview_messages_admin_job_path(@job), params: { job: fields }, as: :json
    override = { enabled: "1", digest: response.parsed_body.fetch("digest"), messages: { quote: "Quoted $2.20" } }

    assert_no_enqueued_emails do
      patch admin_job_path(@job), params: { job_revision: JobMessageOverride.revision(@job.reload), job: { slicer_weight: "31" }, message_override: override }
      assert_response :unprocessable_content
      assert_includes response.body, "Review the current automation messages"
      assert_select "textarea[name=?]", "message_override[messages][quote]", text: /\$3\.10/
    end
    assert_nil @job.reload.slicer_weight
    @job.update_columns(slicer_weight: 10, slicer_cost: 1)
    assert_no_enqueued_emails do
      patch admin_job_path(@job), params: { job_revision: JobMessageOverride.revision(@job.reload), job: fields, message_override: override }
      assert_response :unprocessable_content
    end
    assert_equal 10, @job.reload.slicer_weight
  end

  test "scan cancellation can be customized and failed validation preserves the draft" do
    scan = create_scan_job
    fields = { status_id: Status.find_by!(code: "cancelled").id }
    post preview_messages_admin_job_path(scan), params: { job: fields }, as: :json
    assert_response :success
    assert_includes response.parsed_body.dig("messages", "cancellation"), "scan request ##{scan.id}"
    override = { enabled: "1", digest: response.parsed_body.fetch("digest"), messages: { cancellation: "A custom cancellation." } }
    assert_no_enqueued_emails do
      patch admin_job_path(scan), params: { job_revision: JobMessageOverride.revision(scan.reload), job: fields.merge(notes: "x" * 501), message_override: override }
      assert_response :unprocessable_content
      assert_select "textarea[name=?]", "message_override[messages][cancellation]", text: "A custom cancellation."
      patch admin_job_path(scan), params: { job_revision: JobMessageOverride.revision(scan.reload), job: fields, message_override: override.deep_merge(messages: { cancellation: " " }) }
      assert_response :unprocessable_content
    end
    assert_equal "pending", scan.reload.status.code
    assert_enqueued_emails 1 do
      patch admin_job_path(scan), params: { job_revision: JobMessageOverride.revision(scan.reload), job: fields, message_override: override }
    end
    assert_equal "A custom cancellation.", scan.conversation.messages.last.body
  end

  test "an intervening cancellation invalidates a stale form even when the quoted price matches" do
    fields = { status_id: @job.status_id, slicer_weight: "22" }
    revision = JobMessageOverride.revision(@job)
    post preview_messages_admin_job_path(@job), params: { job: fields }, as: :json
    override = { enabled: "1", digest: response.parsed_body.fetch("digest"), messages: { quote: "Quoted $2.20" } }
    Current.set(staff_user: create_staff_user) { @job.update!(status: Status.find_by!(code: "cancelled")) }
    assert_no_enqueued_emails do
      post preview_messages_admin_job_path(@job), params: { job: fields, job_revision: revision }, as: :json
      assert_response :conflict
      patch admin_job_path(@job), params: { job_revision: JobMessageOverride.revision(@job.reload), job: fields, message_override: override }
      assert_response :unprocessable_content
      assert_select "#job_status_id option[selected][value=?]", @job.status_id
      assert_select 'input[name="message_override[enabled]"][checked]', count: 0
      assert_select "#job_slicer_weight[value]", count: 0
    end
    assert_equal "cancelled", @job.reload.status.code
    assert_nil @job.slicer_weight
  end

  test "an empty preview cannot create a message when the job would send none" do
    fields = { status_id: Status.find_by!(code: "ongoing").id, actual_weight: "12" }
    post preview_messages_admin_job_path(@job), params: { job: fields }, as: :json
    assert_response :success
    assert_empty response.parsed_body["messages"]
    digest = response.parsed_body["digest"]
    assert_no_enqueued_emails do
      patch admin_job_path(@job), params: { job_revision: JobMessageOverride.revision(@job.reload), job: fields, message_override: { enabled: "1", digest: digest, messages: { quote: "Extra message" } } }
      assert_response :unprocessable_content
      patch admin_job_path(@job), params: { job_revision: JobMessageOverride.revision(@job.reload), job: fields, message_override: { enabled: "1", digest: digest } }
      assert_redirected_to admin_job_path(@job)
    end
    assert_equal "ongoing", @job.reload.status.code
  end

  private

  def sign_in(staff)
    auth = OmniAuth::AuthHash.new(provider: "google_oauth2", uid: staff.uid,
      info: { email: staff.email, name: staff.name }, extra: { id_info: { hd: "example.com", email_verified: true } })
    with_env("GOOGLE_DOMAIN" => "example.com") { get "/auth/test/callback", env: { "omniauth.auth" => auth } }
  end
end
