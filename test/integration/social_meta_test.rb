# frozen_string_literal: true

require "test_helper"

class SocialMetaTest < ActionDispatch::IntegrationTest
  DEFAULT_DESCRIPTION = "Share passwords and other sensitive information with a link that expires after a set number of views or days."
  SECRET_PAYLOAD = "super-secret-payload-do-not-leak"

  teardown do
    Settings.reload!
  end

  test "default unbranded tags on the homepage" do
    get root_path

    assert_response :success
    assert_select "title", text: "Securely Send a Password | Password Pusher"
    assert_select "meta[name=description][content=?]", DEFAULT_DESCRIPTION
    assert_select "meta[property='og:title'][content=?]", "Password Pusher"
    assert_select "meta[property='og:description'][content=?]", DEFAULT_DESCRIPTION
    assert_select "meta[property='og:type'][content=?]", "website"
    assert_select "meta[property='og:url'][content=?]", "http://www.example.com/"
    assert_select "meta[property='og:site_name'][content=?]", "Password Pusher"
    assert_select "meta[property='og:locale'][content=?]", "en_US"
    assert_select "meta[property='og:image']" do |elements|
      assert_match %r{\Ahttp://www\.example\.com/assets/og-image}, elements.first["content"]
    end
    assert_select "meta[property='og:image:width'][content=?]", "1200"
    assert_select "meta[property='og:image:height'][content=?]", "630"
    assert_select "meta[property='og:image:type'][content=?]", "image/png"
    assert_select "meta[property='og:image:alt'][content=?]",
      "Password Pusher: share sensitive information with self-destructing links"
    assert_select "meta[name='twitter:card'][content=?]", "summary_large_image"
    assert_select "meta[name='twitter:title'][content=?]", "Password Pusher"
    assert_select "meta[name='twitter:description'][content=?]", DEFAULT_DESCRIPTION
    assert_select "meta[name='twitter:url'][content=?]", "http://www.example.com/"
    assert_select "meta[name='twitter:image']" do |elements|
      assert_match %r{\Ahttp://www\.example\.com/assets/og-image}, elements.first["content"]
    end
    assert_select "meta[name='twitter:image:alt'][content=?]",
      "Password Pusher: share sensitive information with self-destructing links"
    assert_select "link[rel=canonical][href=?]", "http://www.example.com/"
  end

  test "branded tags use configured title description and og image" do
    Settings.brand.title = "Acme Corp."
    Settings.brand.description = "Acme internal secret sharing."
    Settings.brand.og_image = "https://cdn.example.com/acme-og.png"

    get root_path

    assert_response :success
    assert_select "title", text: "Securely Send a Password | Acme Corp."
    assert_select "meta[name=description][content=?]", "Acme internal secret sharing."
    assert_select "meta[property='og:title'][content=?]", "Acme Corp."
    assert_select "meta[property='og:description'][content=?]", "Acme internal secret sharing."
    assert_select "meta[property='og:site_name'][content=?]", "Acme Corp."
    assert_select "meta[property='og:image'][content=?]", "https://cdn.example.com/acme-og.png"
    assert_select "meta[property='og:image:width']", count: 0
    assert_select "meta[property='og:image:height']", count: 0
    assert_select "meta[property='og:image:type']", count: 0
    assert_select "meta[property='og:image:alt'][content=?]", "Acme Corp.: Acme internal secret sharing."
    assert_select "meta[name='twitter:card'][content=?]", "summary_large_image"
    assert_select "meta[name='twitter:title'][content=?]", "Acme Corp."
    assert_select "meta[name='twitter:description'][content=?]", "Acme internal secret sharing."
    assert_select "meta[name='twitter:image'][content=?]", "https://cdn.example.com/acme-og.png"
    assert_select "meta[name='twitter:image:alt'][content=?]", "Acme Corp.: Acme internal secret sharing."
  end

  test "branded tags fall back to custom logo when og_image is unset" do
    Settings.brand.title = "Acme Corp."
    Settings.brand.light_logo = "/logos/acme.png"

    get root_path

    assert_response :success
    assert_select "meta[property='og:image'][content=?]", "http://www.example.com/logos/acme.png"
    assert_select "meta[name='twitter:image'][content=?]", "http://www.example.com/logos/acme.png"
    assert_select "meta[property='og:image:width']", count: 0
    assert_select "meta[property='og:image:type']", count: 0
    assert_select "meta[name='twitter:card'][content=?]", "summary"
  end

  test "secret push page does not leak token or payload in preview tags" do
    post pushes_path, params: {push: {kind: "text", payload: SECRET_PAYLOAD}}
    assert_response :redirect
    follow_redirect!
    assert_response :success

    secret_url = request.url.sub("/preview", "")
    token = push_token_from(secret_url)

    get secret_url
    assert_response :success
    assert_select "title", text: "Your Secret Link"
    assert_includes response.body, SECRET_PAYLOAD

    assert_preview_urls_omit token
    assert_preview_tags_omit SECRET_PAYLOAD
    assert_select "meta[property='og:title'][content=?]", "Password Pusher"
    assert_select "meta[property='og:url'][content=?]", "http://www.example.com/"
    assert_select "meta[name='twitter:url'][content=?]", "http://www.example.com/"
    assert_select "link[rel=canonical][href=?]", "http://www.example.com/"
    assert_select "meta[name=description][content=?]", DEFAULT_DESCRIPTION
  end

  test "secret request page does not leak token or payload in preview tags" do
    post pushes_path, params: {push: {kind: "text", payload: SECRET_PAYLOAD, retrieval_step: true}}
    assert_response :redirect
    follow_redirect!
    assert_response :success

    secret_url = request.url.sub("/preview", "")
    token = push_token_from(secret_url)

    get "#{secret_url}/r"
    assert_response :success
    assert_select "title", text: "Password Pusher"
    assert_not_includes response.body, SECRET_PAYLOAD

    assert_preview_urls_omit token
    assert_preview_tags_omit SECRET_PAYLOAD
    assert_select "meta[property='og:url'][content=?]", "http://www.example.com/"
    assert_select "link[rel=canonical][href=?]", "http://www.example.com/"
  end

  test "passphrase page does not leak token in preview tags" do
    post pushes_path, params: {push: {kind: "text", payload: SECRET_PAYLOAD, passphrase: "opensesame"}}
    assert_response :redirect
    follow_redirect!
    assert_response :success

    secret_url = request.url.sub("/preview", "")
    token = push_token_from(secret_url)

    get secret_url
    assert_response :redirect
    follow_redirect!
    assert_response :success

    assert_preview_urls_omit token
    assert_preview_tags_omit SECRET_PAYLOAD
    assert_preview_urls_omit "opensesame"
    assert_select "meta[property='og:url'][content=?]", "http://www.example.com/"
  end

  test "audit page title may include token but preview urls do not" do
    sign_in users(:giuliana)
    push = pushes(:test_push)

    get audit_push_path(push)
    assert_response :success
    assert_includes css_select("title").first.text, push.url_token

    assert_preview_urls_omit push.url_token
    assert_select "meta[property='og:title'][content=?]", "Password Pusher"
    assert_select "meta[property='og:url'][content=?]", "http://www.example.com/"
  end

  test "secret query tokens are stripped from preview urls on public pages" do
    get root_path, params: {
      reset_password_token: "leaky-reset-token",
      confirmation_token: "leaky-confirm-token",
      unlock_token: "leaky-unlock-token",
      invitation_token: "leaky-invite-token",
      passphrase: "leaky-passphrase"
    }

    assert_response :success
    assert_preview_urls_omit "leaky-reset-token"
    assert_preview_urls_omit "leaky-confirm-token"
    assert_preview_urls_omit "leaky-unlock-token"
    assert_preview_urls_omit "leaky-invite-token"
    assert_preview_urls_omit "leaky-passphrase"
    assert_select "meta[property='og:url'][content=?]", "http://www.example.com/"
    assert_select "meta[name='twitter:url'][content=?]", "http://www.example.com/"
    assert_select "link[rel=canonical][href=?]", "http://www.example.com/"
  end

  test "login page emits social meta tags" do
    get new_user_session_path

    assert_response :success
    assert_select "meta[name=description][content=?]", DEFAULT_DESCRIPTION
    assert_select "meta[property='og:title'][content=?]", "Password Pusher"
    assert_select "link[rel=canonical][href=?]", "http://www.example.com/users/sign_in"
  end

  test "about page canonical is the public page url" do
    get page_path("about")

    assert_response :success
    assert_select "link[rel=canonical][href=?]", "http://www.example.com/pages/about"
    assert_select "meta[property='og:url'][content=?]", "http://www.example.com/pages/about"
    assert_select "title", text: "About Password Pusher | Password Pusher"
    assert_select "meta[property='og:title'][content=?]", "Password Pusher"
  end

  private

  def push_token_from(url)
    url[%r{/p/([^/?]+)}, 1]
  end

  def assert_preview_urls_omit(value)
    %w[og:url twitter:url].each do |name|
      selector = (name.start_with?("og:") ? "meta[property='#{name}']" : "meta[name='#{name}']")
      assert_select selector do |elements|
        assert_not_includes elements.first["content"], value,
          "#{name} should not include #{value}"
      end
    end
    assert_select "link[rel=canonical]" do |elements|
      assert_not_includes elements.first["href"], value,
        "canonical should not include #{value}"
    end
  end

  def assert_preview_tags_omit(value)
    %w[description og:title og:description twitter:title twitter:description].each do |name|
      selector = if name.start_with?("og:")
        "meta[property='#{name}']"
      elsif name.start_with?("twitter:")
        "meta[name='#{name}']"
      else
        "meta[name='#{name}']"
      end
      assert_select selector do |elements|
        assert_not_includes elements.first["content"], value,
          "#{name} should not include #{value}"
      end
    end
  end
end
