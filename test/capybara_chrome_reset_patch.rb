# frozen_string_literal: true

# Chrome 158+ rejects origin "*" in Storage.clearDataForOrigin. Capybara 3.40.0
# uses that call at the end of ChromeDriver#reset!, so every system test errors
# in teardown with: invalid argument: * is not a valid URL
#
# Remove this patch once Capybara ships a fix:
# https://github.com/teamcapybara/capybara/issues/2865

require "capybara/selenium/driver"

module ChromeResetWithoutWildcardOrigin
  private

  def execute_cdp(cmd, params = {})
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    raise unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    types = params[:storageTypes].to_s.split(",")
    super("Network.clearBrowserCookies") if types.delete("cookies")

    origin = Capybara.current_session.server&.base_url
    return unless origin && types.any?

    super(cmd, params.merge(origin: origin, storageTypes: types.join(",")))
  end
end

Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeResetWithoutWildcardOrigin)
