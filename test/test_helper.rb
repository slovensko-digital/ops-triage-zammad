require 'minitest'

# A test whose records are rolled back when it ends, and who made them is the system user, as Zammad expects.
# As in Rails' own transactional tests, the connection is pinned: every thread uses it and its open transaction,
# so a request made in another thread sees the test's records.
class OpsTest < Minitest::Test
  def setup
    super
    ActiveRecord::Base.connection_pool.pin_connection!(true)
    UserInfo.current_user_id = 1
  end

  def teardown
    UserInfo.current_user_id = nil
    ActiveRecord::Base.connection_pool.unpin_connection!
    super
  end

  # Every key and string in a JSON document, to look for text that must not be there.
  def strings_in(json)
    case json
    when Hash   then json.flat_map { |key, value| [key.to_s, *strings_in(value)] }
    when Array  then json.flat_map { |value| strings_in(value) }
    when String then [json]
    else []
    end
  end

  def assert_none_exposed(json, secrets)
    text = strings_in(JSON.parse(json.to_json)).join("\n")
    leaked = secrets.select { |secret| text.include?(secret) }
    assert_empty leaked, "exposed: #{leaked.inspect}"
  end
end
