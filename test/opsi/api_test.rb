# The private API for Opsi (Ops::Opsi::*Controller): only a caller with OPSI_API_TOKEN gets in.
class Ops::Opsi::ApiTest < OpsTest
  TOKEN = 'opsi-test-token'.freeze

  def setup
    super
    @token_before = ENV['OPSI_API_TOKEN']
    ENV['OPSI_API_TOKEN'] = TOKEN
    @ticket = Ticket.create!(title: 'Opsi API test', group: Group.first, customer_id: 1,
                             state: Ticket::State.find_by!(name: 'new'), priority: Ticket::Priority.first)
  end

  def teardown
    ENV['OPSI_API_TOKEN'] = @token_before
    super
  end

  # A request through the whole Rails app. It runs in its own thread, as a request does: in the test's thread, the
  # request's executor would clear the runner's state. It sees the test's records, see OpsTest.
  def get(path, token: TOKEN)
    host = Setting.get('fqdn').split(':').first
    https = Setting.get('http_type') == 'https'
    headers = token ? { 'Authorization' => "Bearer #{token}" } : {}
    Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.host = host
      session.https! if https
      session.get(path, headers:)
      session.response
    end.value
  end

  def test_a_ticket_by_id_and_by_number
    response = get("/api/v1/opsi/tickets/#{@ticket.id}")
    assert_equal 200, response.status
    assert_equal @ticket.id, JSON.parse(response.body)['ticket']['id']

    response = get("/api/v1/opsi/tickets/by_number/#{@ticket.number}")
    assert_equal 200, response.status
    assert_equal @ticket.id, JSON.parse(response.body)['ticket']['id']
  end

  def test_a_trigger_and_a_scheduler
    trigger = Trigger.first || skip('no trigger')
    response = get("/api/v1/opsi/triggers/#{trigger.id}")
    assert_equal 200, response.status
    assert_equal ['trigger', trigger.id], JSON.parse(response.body).values_at('kind', 'id')

    job = Job.first || skip('no scheduler')
    response = get("/api/v1/opsi/schedulers/#{job.id}")
    assert_equal 200, response.status
    assert_equal ['scheduler', job.id], JSON.parse(response.body).values_at('kind', 'id')
  end

  def test_not_found
    assert_equal 404, get('/api/v1/opsi/tickets/999999999').status
    assert_equal 404, get('/api/v1/opsi/tickets/by_number/T-nope').status
    assert_equal 404, get('/api/v1/opsi/triggers/999999999').status
  end

  def test_without_the_right_token
    assert_equal 401, get("/api/v1/opsi/tickets/#{@ticket.id}", token: nil).status
    assert_equal 401, get("/api/v1/opsi/tickets/#{@ticket.id}", token: 'wrong').status
    assert_equal 401, get('/api/v1/opsi/tickets/999999999', token: 'wrong').status, 'no 404 before the token'
  end

  def test_nobody_gets_in_when_the_token_is_not_set
    ENV['OPSI_API_TOKEN'] = ''
    assert_equal 401, get("/api/v1/opsi/tickets/#{@ticket.id}", token: '').status
    assert_equal 401, get("/api/v1/opsi/tickets/#{@ticket.id}", token: 'anything').status
  end
end
