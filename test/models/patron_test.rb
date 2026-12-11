require "test_helper"

class PatronTest < ActiveSupport::TestCase
  test "new patrons start without credentials and only digests are stored on issue" do
    patron = Patron.create!(email: unique_email("new-account"))
    assert_nil patron.access_token
    assert_nil patron.token_sent_at
    assert_empty patron.patron_access_tokens

    token = PatronAccessToken.issue!(patron)
    assert_equal Digest::SHA256.hexdigest(token), patron.patron_access_tokens.sole.token_digest
    assert_nil patron.reload.access_token
    assert_not_includes patron.audits.pluck(:audited_changes).to_s, token
  end

  test "only one consumer can redeem a token even with stale copies of the account" do
    patron = create_patron
    other_copy = Patron.find(patron.id)
    token = PatronAccessToken.issue!(patron)

    assert_not create_patron.consume_access_token!(token)
    assert patron.consume_access_token!(token)
    assert_not other_copy.consume_access_token!(token)
    assert_empty patron.patron_access_tokens
    assert_nil Patron.for_access_token(token)
    assert_equal patron, Patron.for_access_token(patron.access_token)
    assert_not_includes patron.audits.pluck(:audited_changes).to_s, patron.access_token
  end

  test "legacy and new credentials expire and pruning preserves recent grants" do
    patron = create_patron
    legacy = patron.access_token
    original = PatronAccessToken.issue!(patron)
    travel 8.days do
      recent = PatronAccessToken.issue!(patron)
      active = create_patron
      [legacy, original].each do |token|
        assert_nil Patron.for_access_token(token)
        assert_not patron.consume_access_token!(token)
      end

      PatronAccessToken.prune_expired!
      assert_nil patron.reload.access_token
      assert_nil patron.token_sent_at
      assert_equal 1, patron.patron_access_tokens.count
      assert_equal patron, Patron.for_access_token(recent)
      assert active.consume_access_token!(active.access_token)
    end
  end

  test "consume_access_token invalidates a valid token" do
    patron = create_patron
    token = patron.access_token

    assert patron.consume_access_token!(token)

    patron.reload
    assert_nil patron.access_token
    assert_nil patron.token_sent_at
  end

  test "consume_access_token rejects the wrong token" do
    patron = create_patron

    assert_not patron.consume_access_token!("wrong-token")
    assert_equal patron.access_token, patron.reload.access_token
  end

  test "consume_access_token rejects expired tokens" do
    patron = create_patron
    patron.update_columns(token_sent_at: 8.days.ago)

    assert_not patron.consume_access_token!(patron.access_token)
    assert_equal patron.access_token, patron.reload.access_token
  end
end
