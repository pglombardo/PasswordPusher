json.extract! push, :expire_after_views,
  :expired,
  :url_token,
  :deletable_by_viewer,
  :retrieval_step,
  :authenticated_recipients,
  :notify_recipients,
  :expired_on,
  :passphrase,
  :created_at,
  :updated_at,
  :expire_after_days,
  :days_remaining,
  :views_remaining,
  :deleted

json.json_url secret_url(push) + ".json"
json.html_url secret_url(push)

if %w[create active expired].include?(controller.action_name)
  json.note push.note
  json.name push.name
end

if controller.action_name == "create" && push.notify_emails_to.present?
  json.notify_emails_to push.notify_emails_to
  json.notify_emails_to_locale push.notify_emails_to_locale
end

if controller.action_name == "show"
  json.payload push.payload

  json.files do
    json.array! push.files do |file|
      json.filename file.filename.to_s
      json.content_type file.content_type
      json.url rails_blob_url(file)
    end
  end
end
