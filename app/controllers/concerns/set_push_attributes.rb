module SetPushAttributes
  extend ActiveSupport::Concern

  # Since determining this value between and HTML forms and JSON API requests can be a bit
  # tricky, we break this out to it's own function.
  def assign_deletable_by_viewer(push, push_params)
    return if push.settings_for_kind.nil?

    if push.url?
      # URLs cannot be preemptively deleted by end users ever
      push.deletable_by_viewer = nil
    elsif push.settings_for_kind.enable_deletable_pushes == true
      if push_params.key?(:deletable_by_viewer)
        # User form data or json API request: :deletable_by_viewer can
        # be 'on', 'true', 'checked', 'yes', or '1' to indicate a positive
        user_dbv = push_params[:deletable_by_viewer].to_s.downcase
        push.deletable_by_viewer = %w[on yes checked true 1].include?(user_dbv)
      else
        push.deletable_by_viewer = if request.format.html?
          # HTML Form Checkboxes: when NOT checked the form attribute isn't submitted
          # at all so we set false - NOT deletable by viewers
          false
        else
          # The JSON API is implicit so if it's not specified, use the app
          # configured default
          push.settings_for_kind.deletable_pushes_default
        end
      end
    else
      # DELETABLE_PASSWORDS_ENABLED not enabled
      push.deletable_by_viewer = false
    end
  end

  # Since determining this value between and HTML forms and JSON API requests can be a bit
  # tricky, we break this out to it's own function.
  def assign_retrieval_step(push, push_params)
    return if push.settings_for_kind.nil?

    if push.settings_for_kind.enable_retrieval_step == true
      if push_params.key?(:retrieval_step)
        # User form data or json API request: :retrieval_step can
        # be 'on', 'true', 'checked', 'yes', or '1' to indicate a positive
        user_rs = push_params[:retrieval_step].to_s.downcase
        push.retrieval_step = %w[on yes checked true 1].include?(user_rs)
      else
        push.retrieval_step = if request.format.html?
          # HTML Form Checkboxes: when NOT checked the form attribute isn't submitted
          # at all so we set false - NOT deletable by viewers
          false
        else
          # The JSON API is implicit so if it's not specified, use the app
          # configured default
          push.settings_for_kind.retrieval_step_default
        end
      end
    else
      # RETRIEVAL_STEP_ENABLED not enabled
      push.retrieval_step = false
    end
  end

  # HTML checkboxes submit "0"/"1". A missing JSON key uses the settings default,
  # but that default does not turn the flag on unless recipient emails are present.
  # Anonymous creates always store false. An explicit true while the feature is
  # disabled is left set so validation can reject it.
  def assign_authenticated_recipients(push, push_params)
    if push.user.blank?
      push.authenticated_recipients = false
      return
    end

    if push_params.key?(:authenticated_recipients)
      raw = push_params[:authenticated_recipients].to_s.downcase
      push.authenticated_recipients = %w[on yes checked true 1].include?(raw)
      return
    end

    if request.format.html?
      push.authenticated_recipients = false
      return
    end

    push.authenticated_recipients = Settings.authenticated_recipients.enabled &&
      Settings.authenticated_recipients.default &&
      push.notify_emails_to.present?
  end

  # Omitted requests keep today's behavior: recipient emails still receive the
  # secret link. An explicit false stores the addresses without sending.
  def assign_notify_recipients(push, push_params)
    if push_params.key?(:notify_recipients)
      raw = push_params[:notify_recipients].to_s.downcase
      push.notify_recipients = %w[on yes checked true 1].include?(raw)
      return
    end

    push.notify_recipients = push.notify_emails_to.present?
  end
end
