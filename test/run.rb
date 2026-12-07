# Runs the tests in this folder inside a running Triage (docker-compose.yml mounts it at /opt/ops-test):
#
#   docker compose exec -T zammad-railsserver bundle exec rails r /opt/ops-test/run.rb
#   docker compose exec -T zammad-railsserver bundle exec rails r /opt/ops-test/run.rb -n /value_completion/
#
# The image has no RSpec, so they are Minitest. Each test runs in a transaction that is rolled back, so the
# database keeps nothing it creates. The Fresh install workflow runs them on every pull request.
require_relative 'test_helper'

Dir[File.join(__dir__, '**/*_test.rb')].each { |file| require file }

# Not `exit` here: within `rails r` it trips Rails' error reporter, so the exit status is set once the runner is done.
passed = Minitest.run(ARGV)
at_exit { exit(1) } if !passed
