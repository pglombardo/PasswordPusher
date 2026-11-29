# frozen_string_literal: true

require "test_helper"
require "rake"

class ApnoticTranslateTaskTest < ActiveSupport::TestCase
  setup do
    @original_rake = Rake.application
    Rake.application = Rake::Application.new
    Rake::Task.define_task(:environment)
    Rake::Task.define_task("translation:sync")
    load Rails.root.join("lib/tasks/apnotic.rake")
  end

  teardown do
    Rake.application = @original_rake
  end

  test "apnotic:translate is defined" do
    assert Rake::Task.task_defined?("apnotic:translate")
    assert Rake::Task.task_defined?("translation:sync")
  end

  test "apnotic:translate invokes translation:sync" do
    invoked = false
    sync_task = Rake::Task["translation:sync"]

    sync_task.stub :invoke, ->(*_args) { invoked = true } do
      Rake::Task["apnotic:translate"].invoke
    end

    assert invoked, "expected apnotic:translate to invoke translation:sync"
  end
end
