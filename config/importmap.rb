# frozen_string_literal: true

# Pin npm packages by running ./bin/importmap

pin "application"
pin "@hotwired/turbo-rails", to: "turbo.min.js", preload: true
pin "@hotwired/stimulus", to: "stimulus.min.js", preload: true
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js", preload: true
pin "@rails/activestorage", to: "@rails--activestorage.js" # @8.1.401
pin "bootstrap" # @5.3.9
pin_all_from "app/javascript/controllers", under: "controllers"
pin "@fontsource/roboto", to: "@fontsource--roboto.js" # @5.3.0
pin "@fontsource/roboto-mono", to: "@fontsource--roboto-mono.js" # @5.3.0
pin "@fontsource/roboto-slab", to: "@fontsource--roboto-slab.js" # @5.3.0
pin "@rails/actioncable", to: "@rails--actioncable.js" # @8.1.401
pin "clipboard" # @2.0.11
pin "js-cookie" # @3.0.8
pin "local-time" # @3.0.3
pin "local_time_locales", to: "local_time_locales.js"
pin "multipart_upload", to: "multipart_upload.js"
pin "chunked_upload", to: "chunked_upload.js"
pin "spoiler_alert", to: "spoiler_alert.js"
pin "@popperjs/core", to: "@popperjs--core--esm.js" # @2.11.8
