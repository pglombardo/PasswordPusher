# frozen_string_literal: true

# TeamPushPolicy#rotation_reminder_days -- sends the one-time "consider rotating this" nudge
# (RotationReminderMailer) to a push's creator once that many days have passed, then marks it
# sent (Push#rotation_reminder_sent_at) so it is never sent twice. Mirrors ExpirePushesJob's
# shape: a daily sweep, not a per-push scheduled job, since a push's team policy can change
# mid-flight.
class RotationReminderJob < ApplicationJob
  queue_as :default

  def perform(*args)
    logger.info("--> #{self.class.name}: Starting...")

    sent = 0

    Push.where(expired: false, rotation_reminder_sent_at: nil).where.not(team_id: nil).where.not(user_id: nil).find_each do |push|
      policy = push.team&.push_policy
      days = policy&.rotation_reminder_days
      next unless days.present? && push.created_at <= days.days.ago

      begin
        RotationReminderMailer.with(push: push).remind.deliver_now
        push.update!(rotation_reminder_sent_at: Time.current)
        sent += 1
      rescue => error
        logger.error("  -> #{self.class.name}: failed to remind for push #{push.id}: #{error.class}: #{error.message}")
      end
    end

    logger.info("  -> #{self.class.name}: Finished. #{sent} reminder(s) sent.")
  end

  private

  def logger
    @logger ||= if ENV.key?("PWP_WORKER")
      Logger.new($stdout)
    else
      Logger.new(Rails.root.join("log", "recurring.log"))
    end
  end
end
