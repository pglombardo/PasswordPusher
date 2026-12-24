# frozen_string_literal: true

# Descriptive and social preview meta tags for public-facing HTML layouts.
#
# Tags are white-label: they use Settings.brand when configured, and otherwise
# the stock Password Pusher title, a purpose-oriented description, and the
# header logo. Secret push URLs and Devise token query params are never
# written into og:url, twitter:url, or canonical.
module SocialMetaHelper
  STOCK_OG_IMAGE = "logo-transparent-sm-bare.png"
  STOCK_OG_IMAGE_WIDTH = 260
  STOCK_OG_IMAGE_HEIGHT = 260

  # Push collection actions render public pages (form, dashboard). Every other
  # PushesController action is a member route whose path includes url_token.
  PUSH_COLLECTION_ACTIONS = %w[new create index].freeze

  # Query params that must never appear in og:url / twitter:url / canonical.
  SECRET_QUERY_PARAM_KEYS = %w[
    reset_password_token
    confirmation_token
    unlock_token
    invitation_token
    passphrase
  ].freeze

  def social_meta_title
    Settings.brand.title
  end

  def social_meta_description
    Settings.brand&.description.presence ||
      _("Share passwords and other sensitive information with a link that expires after a set number of views or days.")
  end

  def social_meta_canonical_url
    if social_meta_secret_resource?
      root_url
    else
      social_meta_request_url_without_secret_params
    end
  end

  def social_meta_image
    custom = social_meta_custom_image
    if custom
      {url: social_meta_absolute_media_url(custom), width: nil, height: nil}
    else
      {
        url: social_meta_absolute_media_url(asset_path(STOCK_OG_IMAGE)),
        width: STOCK_OG_IMAGE_WIDTH,
        height: STOCK_OG_IMAGE_HEIGHT
      }
    end
  end

  def social_meta_locale
    I18n.locale.to_s.tr("-", "_")
  end

  def social_meta_secret_resource?
    controller_name == "pushes" && PUSH_COLLECTION_ACTIONS.exclude?(action_name)
  end

  private

  def social_meta_custom_image
    brand = Settings.brand
    brand&.og_image.presence ||
      brand&.light_logo.presence ||
      brand&.dark_logo.presence ||
      brand&.icon_192x192.presence ||
      brand&.icon_180x180.presence ||
      brand&.icon_144x144.presence ||
      brand&.ms_icon_144x144.presence ||
      brand&.icon_96x96.presence ||
      brand&.icon_57x57.presence
  end

  def social_meta_absolute_media_url(path_or_url)
    value = path_or_url.to_s
    return value if value.match?(%r{\Ahttps?://}i)

    path = value.start_with?("/") ? value : asset_path(value)
    return path if path.match?(%r{\Ahttps?://}i)

    "#{request.base_url}#{path.start_with?("/") ? path : "/#{path}"}"
  end

  def social_meta_request_url_without_secret_params
    uri = URI.parse(request.original_url)
    query = Rack::Utils.parse_nested_query(uri.query.to_s)
    SECRET_QUERY_PARAM_KEYS.each { |key| query.delete(key) }
    uri.query = query.empty? ? nil : query.to_query
    uri.to_s
  end
end
