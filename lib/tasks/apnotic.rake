# frozen_string_literal: true

namespace :apnotic do
  desc "Sync translations with Translation.io (alias for translation:sync)"
  task translate: :environment do
    Rake::Task["translation:sync"].invoke
  end
end
