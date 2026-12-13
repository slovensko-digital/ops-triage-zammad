# A request with X-Ops-Import: true of the portal's tech account runs in import mode (Ops::ImportRequest), any other
# request as usual, also the next one on the same thread.
class Ops::ImportRequestTest < OpsTest
  CREATED_AT = '2021-03-04T10:00:00Z'.freeze

  def setup
    super
    @group = Group.create!(name: "Import test #{SecureRandom.hex(4)}", active: true)
    @customer = User.create!(firstname: 'Import', lastname: 'Customer', email: "import-#{SecureRandom.hex(4)}@example.org",
                             roles: Role.where(name: 'Customer'))
    @tech_token = token_for(%w[Admin Agent], %w[admin.ticket ticket.agent])
    @agent_token = token_for(%w[Agent], %w[ticket.agent])
    Trigger.create!(
      name: "Import test #{@group.name}", active: true, activator: 'action', execution_condition_mode: 'selective',
      condition: { 'ticket.action' => { 'operator' => 'is', 'value' => 'create' },
                   'ticket.group_id' => { 'operator' => 'is', 'value' => [@group.id.to_s] } },
      perform: { 'ticket.tags' => { 'operator' => 'add', 'value' => 'import-test-trigger' } }
    )
  end

  def test_an_import_request_keeps_created_at_and_runs_no_trigger
    ticket = create_ticket(token: @tech_token, import: true)

    assert_equal Time.zone.parse(CREATED_AT), ticket.created_at
    assert_equal Time.zone.parse(CREATED_AT), ticket.articles.first.created_at
    refute_includes ticket.tag_list, 'import-test-trigger'
  end

  def test_a_request_without_the_header_runs_as_usual
    ticket = create_ticket(token: @tech_token, import: false)

    assert_operator ticket.created_at, :>, 1.minute.ago
    assert_includes ticket.tag_list, 'import-test-trigger'
  end

  def test_the_header_of_a_user_without_admin_ticket_does_nothing
    ticket = create_ticket(token: @agent_token, import: true)

    assert_operator ticket.created_at, :>, 1.minute.ago
    assert_includes ticket.tag_list, 'import-test-trigger'
  end

  def test_the_next_request_on_the_thread_runs_as_usual
    imported, usual, import_mode_after, events_after = Thread.new do
      imported = create_ticket_here(token: @tech_token, import: true)
      [imported, create_ticket_here(token: @tech_token, import: false), Setting.get('import_mode'),
       EventBuffer.list('transaction')]
    end.value

    refute_includes imported.reload.tag_list, 'import-test-trigger'
    assert_includes usual.tag_list, 'import-test-trigger'
    assert_equal false, import_mode_after
    assert_empty events_after
  end

  private

  def token_for(role_names, permissions)
    user = User.create!(firstname: 'Import', lastname: role_names.join, email: "import-#{SecureRandom.hex(4)}@example.org",
                        roles: Role.where(name: role_names))
    user.group_names_access_map = { @group.name => 'full' }
    Token.create!(action: 'api', persistent: true, user:, preferences: { permission: permissions }).token
  end

  # A request runs in its own thread, see Ops::Opsi::ApiTest#get.
  def create_ticket(token:, import:)
    Thread.new { create_ticket_here(token:, import:) }.value
  end

  def create_ticket_here(token:, import:)
    session = ActionDispatch::Integration::Session.new(Rails.application)
    session.host = Setting.get('fqdn').split(':').first
    session.https! if Setting.get('http_type') == 'https'
    headers = { 'Authorization' => "Token token=#{token}", 'Content-Type' => 'application/json' }
    headers[Ops::ImportRequest::HEADER] = 'true' if import
    session.post('/api/v1/tickets', headers:, params: {
      title: 'Imported issue', group_id: @group.id, customer_id: @customer.id, created_at: CREATED_AT,
      article: { body: 'Text', type: 'note', internal: false, created_at: CREATED_AT }
    }.to_json)
    raise "#{session.response.status}: #{session.response.body}" if session.response.status != 201

    Ticket.find(JSON.parse(session.response.body)['id'])
  end
end
