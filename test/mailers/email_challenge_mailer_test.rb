# frozen_string_literal: true

require "test_helper"

class EmailChallengeMailerTest < ActionMailer::TestCase
  test "otp includes the code and not the secret" do
    push = pushes(:test_push)
    push.payload = "do-not-leak"

    mail = EmailChallengeMailer.with(challengable: push, email: "ada@example.com", code: "123456").otp

    assert_equal ["ada@example.com"], mail.to
    assert_equal "Your verification code", mail.subject
    assert_includes mail.body.encoded, "123456"
    assert_not_includes mail.body.encoded, "do-not-leak"
  end
end
