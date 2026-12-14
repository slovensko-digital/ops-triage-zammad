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

  # UserWebhookJob checks import_mode only when it runs, after the request, so Ops::UsersControllerExtensions doesn't
  # enqueue it for an import request
  def test_a_user_created_in_an_organization_by_an_import_request_is_not_sent_to_the_portal
    organization = Organization.create!(name: "Import test #{SecureRandom.hex(4)}")

    imported = create_user(organization:, import: true)
    usual = create_user(organization:, import: false)

    assert_equal 0, user_webhook_jobs(imported)
    assert_equal 1, user_webhook_jobs(usual)
  end

  def test_a_user_updated_by_an_import_request_is_not_sent_to_the_portal
    api(:put, "/api/v1/users/#{@customer.id}", token: @tech_token, import: true, params: { firstname: 'Imported' })
    assert_equal 'Imported', @customer.reload.firstname
    assert_equal 0, user_webhook_jobs(@customer)

    api(:put, "/api/v1/users/#{@customer.id}", token: @tech_token, import: false, params: { firstname: 'Usual' })
    assert_equal 1, user_webhook_jobs(@customer)
  end

  # the portal imports a responsible subject's replies as email articles, into a group without an email address
  # (responsible_subjects:pre_activate) that the activation gives one
  def test_an_import_request_saves_an_email_article_in_a_group_without_an_email_address
    ticket = create_ticket(token: @tech_token, import: true)
    assert_nil @group.reload.email_address

    article = api(:post, '/api/v1/ticket_articles', token: @tech_token, import: true, params: email_article(ticket))
    assert_equal 'email', Ticket::Article.find(article['id']).type.name

    error = assert_raises(RuntimeError) do
      api(:post, '/api/v1/ticket_articles', token: @tech_token, import: false, params: email_article(ticket))
    end
    assert_match 'This group has no email address configured for outgoing communication.', error.message
    assert_nil @group.reload.email_address
  end

  private

  def email_article(ticket)
    { ticket_id: ticket.id, body: 'Odpoveď mesta', content_type: 'text/plain', type: 'email', sender: 'Customer',
      internal: false, created_at: CREATED_AT }
  end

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
    ticket = api_here(:post, '/api/v1/tickets', token:, import:, params: {
      title: 'Imported issue', group_id: @group.id, customer_id: @customer.id, created_at: CREATED_AT,
      article: { body: 'Text', type: 'note', internal: false, created_at: CREATED_AT }
    })
    Ticket.find(ticket['id'])
  end

  def create_user(organization:, import:)
    user = api(:post, '/api/v1/users', token: @tech_token, import:, params: {
      firstname: 'Import', lastname: 'Organization', email: "import-#{SecureRandom.hex(4)}@example.org",
      organization_id: organization.id
    })
    User.find(user['id'])
  end

  def api(...)
    Thread.new { api_here(...) }.value
  end

  # The parsed response of an API request made in this thread
  def api_here(method, path, token:, import:, params:)
    session = ActionDispatch::Integration::Session.new(Rails.application)
    session.host = Setting.get('fqdn').split(':').first
    session.https! if Setting.get('http_type') == 'https'
    headers = { 'Authorization' => "Token token=#{token}", 'Content-Type' => 'application/json' }
    headers[Ops::ImportRequest::HEADER] = 'true' if import
    session.public_send(method, path, headers:, params: params.to_json)
    raise "#{session.response.status}: #{session.response.body}" if !session.response.successful?

    JSON.parse(session.response.body)
  end

  # the UserWebhookJob jobs enqueued for the user
  def user_webhook_jobs(user)
    Delayed::Job.where('handler LIKE ?', '%UserWebhookJob%').count do |job|
      job.payload_object.job_data['arguments'] == [{ '_aj_globalid' => user.to_global_id.to_s }]
    end
  end
end
