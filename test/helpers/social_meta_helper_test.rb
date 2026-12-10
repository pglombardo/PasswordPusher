# frozen_string_literal: true

require "test_helper"

class SocialMetaHelperTest < ActionView::TestCase
  include SocialMetaHelper

  # ActionView helper tests inherit Minitest's `_` matcher; gettext `_()` is
  # what production views use. Identity-translate so interpolation still works.
  def _(msgid)
    msgid
  end

  teardown do
    Settings.reload!
  end

  test "social_meta_title uses brand title" do
    Settings.brand.title = "Acme Corp."
    assert_equal "Acme Corp.", social_meta_title
  end

  test "social_meta_description uses translated default when unset" do
    Settings.brand.description = nil if Settings.brand.respond_to?(:description=)

    assert_equal "Share passwords and other sensitive information with a link that expires after a set number of views or days.",
      social_meta_description
  end

  test "social_meta_description uses configured brand description" do
    Settings.brand.description = "Acme internal secret sharing."

    assert_equal "Acme internal secret sharing.", social_meta_description
  end

  test "social_meta_image uses stock logo with known dimensions by default" do
    Settings.brand.og_image = nil if Settings.brand.respond_to?(:og_image=)
    Settings.brand.light_logo = nil
    Settings.brand.dark_logo = nil
    Settings.brand.icon_57x57 = nil

    image = social_meta_image

    assert_includes image[:url], "logo-transparent-sm-bare"
    assert_match %r{\Ahttps?://}, image[:url]
    assert_equal 260, image[:width]
    assert_equal 260, image[:height]
  end

  test "social_meta_image prefers og_image over logos" do
    Settings.brand.og_image = "https://cdn.example.com/og.png"
    Settings.brand.light_logo = "/logos/acme.png"

    image = social_meta_image

    assert_equal "https://cdn.example.com/og.png", image[:url]
    assert_nil image[:width]
    assert_nil image[:height]
  end

  test "social_meta_image uses custom logo when og_image is unset" do
    Settings.brand.og_image = nil if Settings.brand.respond_to?(:og_image=)
    Settings.brand.light_logo = "/logos/acme.png"
    Settings.brand.dark_logo = nil

    image = social_meta_image

    assert_equal "#{request.base_url}/logos/acme.png", image[:url]
    assert_nil image[:width]
  end

  test "social_meta_image uses largest custom icon when no logo is set" do
    Settings.brand.og_image = nil if Settings.brand.respond_to?(:og_image=)
    Settings.brand.light_logo = nil
    Settings.brand.dark_logo = nil
    Settings.brand.icon_192x192 = "https://cdn.example.com/icon-192.png"
    Settings.brand.icon_57x57 = "https://cdn.example.com/icon-57.png"

    image = social_meta_image

    assert_equal "https://cdn.example.com/icon-192.png", image[:url]
  end

  test "social_meta_secret_resource? is false for push collection actions" do
    @controller.stub :controller_name, "pushes" do
      @controller.stub :action_name, "new" do
        assert_not social_meta_secret_resource?
      end
    end
  end

  test "social_meta_secret_resource? is true for push member actions" do
    @controller.stub :controller_name, "pushes" do
      @controller.stub :action_name, "show" do
        assert social_meta_secret_resource?
      end
    end
  end

  test "canonical url drops secret query params and keeps locale" do
    url = "http://www.example.com/users/password/edit?reset_password_token=secret&locale=en&confirmation_token=also-secret"

    @controller.stub :controller_name, "passwords" do
      @controller.stub :action_name, "edit" do
        request.stub :original_url, url do
          assert_equal "http://www.example.com/users/password/edit?locale=en", social_meta_canonical_url
        end
      end
    end
  end
end
