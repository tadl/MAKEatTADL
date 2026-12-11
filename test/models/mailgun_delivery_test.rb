require "test_helper"

class MailgunDeliveryTest < ActiveSupport::TestCase
  # Concurrent consumers must use separate committed database connections.
  self.use_transactional_tests = false

  setup do
    @delivery = { timestamp: Time.current.to_i.to_s, token: SecureRandom.hex(16) }
  end

  teardown do
    digest = Digest::SHA256.hexdigest("#{@delivery[:timestamp]}:#{@delivery[:token]}")
    MailgunDelivery.where(id: digest).delete_all
  end

  test "a rolled back message can be retried with the same token" do
    assert_no_difference "MailgunDelivery.count" do
      assert_raises(ActiveRecord::RecordInvalid) do
        MailgunDelivery.record_once!(**@delivery) { Message.create! }
      end
    end
    processed = false
    assert_difference "MailgunDelivery.count", 1 do
      MailgunDelivery.record_once!(**@delivery) { processed = true }
    end
    assert processed
  end

  test "simultaneous deliveries commit their work once" do
    ready = Queue.new
    start = Queue.new
    processed = Queue.new
    workers = 2.times.map do
      Thread.new do
        MailgunDelivery.connection_pool.with_connection do
          ready << true
          start.pop
          MailgunDelivery.record_once!(**@delivery) { processed << true }
        end
      end
    end

    2.times { ready.pop }
    2.times { start << true }
    workers.each(&:value)
    assert_equal 1, processed.size
  end
end
