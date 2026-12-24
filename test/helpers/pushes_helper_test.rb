# frozen_string_literal: true

require "test_helper"

class PushesHelperTest < ActionView::TestCase
  include PushesHelper

  test "filesize returns 0.0 B for zero size" do
    assert_equal "0.0 B", filesize(0)
  end

  test "filesize formats bytes correctly" do
    assert_equal "1.0 B", filesize(1)
    assert_equal "100.0 B", filesize(100)
    assert_equal "512.0 B", filesize(512)
    assert_equal "1023.0 B", filesize(1023)
  end

  test "filesize formats kilobytes correctly" do
    assert_equal "1.0 KiB", filesize(1024)
    assert_equal "1.5 KiB", filesize(1536)
    assert_equal "10.0 KiB", filesize(10 * 1024)
    assert_equal "1023.0 KiB", filesize(1023 * 1024)
  end

  test "filesize formats megabytes correctly" do
    assert_equal "1.0 MiB", filesize(1024 * 1024)
    assert_equal "1.5 MiB", filesize(1.5 * 1024 * 1024)
    assert_equal "10.0 MiB", filesize(10 * 1024 * 1024)
    assert_equal "1023.0 MiB", filesize(1023 * 1024 * 1024)
  end

  test "filesize formats gigabytes correctly" do
    assert_equal "1.0 GiB", filesize(1024 * 1024 * 1024)
    assert_equal "1.5 GiB", filesize(1.5 * 1024 * 1024 * 1024)
    assert_equal "10.0 GiB", filesize(10 * 1024 * 1024 * 1024)
  end

  test "filesize formats terabytes correctly" do
    assert_equal "1.0 TiB", filesize(1024 * 1024 * 1024 * 1024)
    assert_equal "2.5 TiB", filesize(2.5 * 1024 * 1024 * 1024 * 1024)
  end

  test "filesize handles edge case near unit boundary" do
    # Test the boundary logic: exp += 1 if size.to_f / (1024**exp) >= 1024 - 0.05
    # At 1023.95 KiB, it should still show as KiB, not MiB
    size_just_below = (1024 - 0.1) * 1024
    result = filesize(size_just_below)
    assert_match(/KiB/, result, "Should still be KiB when just below boundary")

    # At exactly 1024 KiB, it should be 1.0 MiB
    size_exactly = 1024 * 1024
    result = filesize(size_exactly)
    assert_match(/MiB/, result, "Should be MiB when exactly at boundary")
  end

  test "filesize formats pebibytes with the PiB unit" do
    assert_equal "1.0 PiB", filesize(1024**5)
  end

  test "filesize handles very large sizes" do
    # Test that it doesn't crash on very large numbers
    large_size = 1024**6 # PiB
    result = filesize(large_size)
    assert result.is_a?(String)
    assert_not_empty result
  end

  test "filesize handles maximum unit" do
    # Test with a size that would exceed the available units
    # Units are: B, KiB, MiB, GiB, TiB, Pib, EiB, ZiB (8 units)
    # So max exp should be capped at 7 (0-indexed)
    huge_size = 1024**10 # Way beyond ZiB
    result = filesize(huge_size)
    # Should not crash and should return a formatted string
    assert result.is_a?(String)
    assert_match(/ZiB/, result, "Should cap at the highest unit (ZiB)")
  end

  test "filesize formats with one decimal place" do
    # Test that all results have exactly one decimal place
    sizes = [100, 1024, 1536, 2048, 1024 * 1024]
    sizes.each do |size|
      result = filesize(size)
      # Match pattern: number.number unit (e.g., "1.5 MiB")
      assert_match(/\d+\.\d+ \w+/, result, "Result should have one decimal place: #{result}")
    end
  end

  test "filesize handles fractional sizes correctly" do
    # Test various fractional sizes
    assert_equal "512.0 B", filesize(512) # 512 bytes is less than 1 KiB
    assert_equal "1.5 KiB", filesize(1536) # 1.5 KiB
    assert_equal "2.3 MiB", filesize(2.3 * 1024 * 1024) # 2.3 MiB
  end

  test "filesize handles real-world file sizes" do
    # Common file sizes
    assert_equal "4.0 KiB", filesize(4096) # Typical page size
    assert_equal "1.0 MiB", filesize(1024 * 1024) # 1 MB
    assert_equal "5.0 MiB", filesize(5 * 1024 * 1024) # 5 MB
    assert_equal "100.0 MiB", filesize(100 * 1024 * 1024) # 100 MB
    assert_equal "1.0 GiB", filesize(1024 * 1024 * 1024) # 1 GB
  end

  # Tests for format_days_remaining helper
  test "format_days_remaining returns plural days string" do
    push = Push.new(kind: "text")
    push.stub(:days_remaining, 5) do
      assert_equal "5 days", format_days_remaining(push)
    end
  end

  test "format_days_remaining returns singular day when 1" do
    push = Push.new(kind: "text")
    push.stub(:days_remaining, 1) do
      assert_equal "1 day", format_days_remaining(push)
    end
  end

  test "format_days_remaining returns 0 days when 0" do
    push = Push.new(kind: "text")
    push.stub(:days_remaining, 0) do
      assert_equal "0 days", format_days_remaining(push)
    end
  end

  # Tests for checkbox_options_for_push helper
  test "checkbox_options_for_push includes x-default for new push" do
    push = Push.new(kind: "text")
    result = checkbox_options_for_push(push, "retrievalStep", true)

    assert_equal "form-check-input flex-shrink-0", result[:class]
    assert_equal "retrievalStepCheckbox", result["data-knobs-target"]
    assert_equal true, result["x-default"]
  end

  test "checkbox_options_for_push includes x-default with false value for new push" do
    push = Push.new(kind: "url")
    result = checkbox_options_for_push(push, "deletableByViewer", false)

    assert_equal "form-check-input flex-shrink-0", result[:class]
    assert_equal "deletableByViewerCheckbox", result["data-knobs-target"]
    assert_equal false, result["x-default"]
  end

  test "checkbox_options_for_push does not include x-default for persisted push" do
    push = Push.create!(kind: "text", payload: "test")
    result = checkbox_options_for_push(push, "retrievalStep", true)

    assert_equal "form-check-input flex-shrink-0", result[:class]
    assert_equal "retrievalStepCheckbox", result["data-knobs-target"]
    assert_nil result["x-default"], "x-default should not be present for persisted push"
  end

  test "checkbox_options_for_push uses string key for x-default not symbol" do
    push = Push.new(kind: "file")
    result = checkbox_options_for_push(push, "deletableByViewer", true)

    # Verify it's using string key "x-default" (with dash) not symbol :x_default
    assert result.key?("x-default"), "Should use string key 'x-default'"
    assert_not result.key?(:x_default), "Should not use symbol key :x_default"
    assert_not result.key?("x_default"), "Should not use string key 'x_default' with underscore"
  end

  test "checkbox_options_for_push sets correct data-knobs-target" do
    push = Push.new(kind: "qr")

    result1 = checkbox_options_for_push(push, "retrievalStep", false)
    assert_equal "retrievalStepCheckbox", result1["data-knobs-target"]

    result2 = checkbox_options_for_push(push, "deletableByViewer", true)
    assert_equal "deletableByViewerCheckbox", result2["data-knobs-target"]

    result3 = checkbox_options_for_push(push, "customTarget", false)
    assert_equal "customTargetCheckbox", result3["data-knobs-target"]
  end

  # Tests for knobs expiration labels (gettext n_ Day/Days and View/Views)
  test "knobs_expiration_count_label uses singular Day and View at 1" do
    assert_equal "1 Day", knobs_expiration_count_label("Day", "Days", 1)
    assert_equal "1 View", knobs_expiration_count_label("View", "Views", 1)
  end

  test "knobs_expiration_count_label uses plural Days and Views above 1" do
    assert_equal "5 Days", knobs_expiration_count_label("Day", "Days", 5)
    assert_equal "5 Views", knobs_expiration_count_label("View", "Views", 5)
  end

  test "knobs_expiration_count_labels maps every value from min to max" do
    labels = knobs_expiration_count_labels("Day", "Days", min: 1, max: 3)

    assert_equal({1 => "1 Day", 2 => "2 Days", 3 => "3 Days"}, labels)
  end

  test "knobs_expiration_count_labels caps huge maxima and still includes the real max" do
    labels = knobs_expiration_count_labels("View", "Views", min: 1, max: 5_000)

    assert_equal PushesHelper::KNOBS_EXPIRATION_LABEL_HARD_MAX + 1, labels.size
    assert_equal "1 View", labels[1]
    assert_equal "1000 Views", labels[PushesHelper::KNOBS_EXPIRATION_LABEL_HARD_MAX]
    assert_equal "5000 Views", labels[5_000]
    assert_nil labels[1_001]
  end

  test "knobs_day_labels_json and knobs_view_labels_json emit string keys for stimulus" do
    json = JSON.parse(knobs_day_labels_json(Settings.pw))

    assert_equal "1 Day", json["1"]
    assert_equal "7 Days", json["7"]
    assert json.key?(Settings.pw.expire_after_days_max.to_s)

    views = JSON.parse(knobs_view_labels_json(Settings.pw))
    assert_equal "1 View", views["1"]
    assert_equal "5 Views", views["5"]
  end

  test "knobs_expiration_count_label uses Latvian plural categories" do
    I18n.with_locale(:lv) do
      # Latvian gettext Plural-Forms (nplurals=3), same buckets as CLDR:
      #   0 (zero): n%10==0 || (n%100>=11 && n%100<=19)  # 10, 11, 20
      #   1 (one):  n%10==1 && n%100!=11                 # 1, 21
      #   2 (other): otherwise                           # 2, 5
      # Assert n_ index routing, not Translation.io's current words.
      # 1 and 21 sharing a form is the Latvian "one" rule (English would split them).
      one = n_("Day", "Days", 1)
      other = n_("Day", "Days", 2)
      zero = n_("Day", "Days", 10)

      assert_equal one, n_("Day", "Days", 21)
      assert_equal other, n_("Day", "Days", 5)
      assert_equal zero, n_("Day", "Days", 20)
      assert_equal zero, n_("Day", "Days", 11)

      assert_equal "1 #{one}", knobs_expiration_count_label("Day", "Days", 1)
      assert_equal "2 #{other}", knobs_expiration_count_label("Day", "Days", 2)
      assert_equal "10 #{zero}", knobs_expiration_count_label("Day", "Days", 10)
    end
  end

  test "knobs_expiration_count_label uses Russian plural categories" do
    I18n.with_locale(:ru) do
      assert_equal "1 День", knobs_expiration_count_label("Day", "Days", 1)
      assert_equal "2 Дня", knobs_expiration_count_label("Day", "Days", 2)
      assert_equal "5 Дней", knobs_expiration_count_label("Day", "Days", 5)
      assert_equal "21 День", knobs_expiration_count_label("Day", "Days", 21)
      assert_equal "1 Просмотр", knobs_expiration_count_label("View", "Views", 1)
      assert_equal "2 Просмотра", knobs_expiration_count_label("View", "Views", 2)
      assert_equal "5 Просмотров", knobs_expiration_count_label("View", "Views", 5)
      assert_equal "21 Просмотр", knobs_expiration_count_label("View", "Views", 21)
    end
  end

  test "knobs_expiration_count_label uses Polish view plural categories" do
    I18n.with_locale(:pl) do
      assert_equal "1 Wyświetlenie", knobs_expiration_count_label("View", "Views", 1)
      assert_equal "2 Wyświetlenia", knobs_expiration_count_label("View", "Views", 2)
      assert_equal "5 Wyswietleń", knobs_expiration_count_label("View", "Views", 5)
    end
  end
end
