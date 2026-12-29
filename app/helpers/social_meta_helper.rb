# frozen_string_literal: true

# Descriptive and social preview meta tags for public-facing HTML layouts.
#
# Tags are white-label: they use Settings.brand when configured, and otherwise
# the stock Password Pusher title, a purpose-oriented description, and the
# 1200x630 Open Graph image. Secret push URLs and Devise token query params
# are never written into og:url, twitter:url, or canonical.
module SocialMetaHelper
  STOCK_OG_IMAGE = "og-image.png"
  STOCK_OG_IMAGE_WIDTH = 1200
  STOCK_OG_IMAGE_HEIGHT = 630
  STOCK_OG_IMAGE_TYPE = "image/png"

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

  # Facebook og:locale is language_TERRITORY (en_US). Language-only codes are
  # ignored. Locales that already include a territory (en-GB, pt-BR, zh-CN)
  # pass through after hyphen-to-underscore. Remaining keys differ from lang_LANG.
  OG_LOCALE_TERRITORY = {
    "ca" => "ca_ES",
    "cs" => "cs_CZ",
    "cy" => "cy_GB",
    "da" => "da_DK",
    "en" => "en_US",
    "eu" => "eu_ES",
    "ga" => "ga_IE",
    "hi" => "hi_IN",
    "ja" => "ja_JP",
    "ko" => "ko_KR",
    "no" => "nb_NO",
    "sr" => "sr_RS",
    "sv" => "sv_SE",
    "th" => "th_TH",
    "uk" => "uk_UA",
    "ur" => "ur_PK"
  }.freeze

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
    og_image = Settings.brand&.og_image.presence
    if og_image
      {
        url: social_meta_absolute_media_url(og_image),
        width: nil,
        height: nil,
        type: nil,
        twitter_card: "summary_large_image"
      }
    elsif (custom = social_meta_custom_logo_or_icon)
      {
        url: social_meta_absolute_media_url(custom),
        width: nil,
        height: nil,
        type: nil,
        twitter_card: "summary"
      }
    else
      {
        url: social_meta_absolute_media_url(asset_path(STOCK_OG_IMAGE)),
        width: STOCK_OG_IMAGE_WIDTH,
        height: STOCK_OG_IMAGE_HEIGHT,
        type: STOCK_OG_IMAGE_TYPE,
        twitter_card: "summary_large_image"
      }
    end
  end

  def social_meta_image_alt
    if social_meta_custom_image
      [social_meta_title, social_meta_description].compact_blank.join(": ")
    else
      _("Password Pusher: share sensitive information with self-destructing links")
    end
  end

  def social_meta_locale
    locale = I18n.locale.to_s.tr("-", "_")
    return locale if locale.include?("_")

    OG_LOCALE_TERRITORY.fetch(locale) { "#{locale}_#{locale.upcase}" }
  end

  def social_meta_secret_resource?
    controller_name == "pushes" && PUSH_COLLECTION_ACTIONS.exclude?(action_name)
  end

  private

  def social_meta_custom_image
    Settings.brand&.og_image.presence || social_meta_custom_logo_or_icon
  end

  def social_meta_custom_logo_or_icon
    brand = Settings.brand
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
