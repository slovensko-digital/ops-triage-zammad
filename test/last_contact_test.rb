# The triggers '900 - ops - nastavenie času posledného kontaktu občana / zodpovedného subjektu' and the migration that
# backfills them: a public answer of the citizen sets citizen_last_contact_at, one of the responsible subject sets
# responsible_subject_last_contact_at. The articles are made the way the portal makes them (ops-portal ZammadApiClient):
#
#   citizen from the portal                   create_article!            web,   Customer
#   responsible subject from portal/backoffice create_rs_portal_article! email, Customer
#   responsible subject through the portal API create_article_from_api!  note,   no sender (Zammad picks it)
class Ops::LastContactTest < OpsTest
  def setup
    super
    @group = Group.find_by(name: 'Incoming') || Group.first
    @citizen = User.create!(firstname: 'Občan', lastname: 'Test', email: "obcan-#{SecureRandom.hex(4)}@example.com",
                            roles: [Role.find_by!(name: 'Customer')])
    @subject = User.create!(login: "ops-rs-#{SecureRandom.hex(4)}", firstname: 'Mesto', lastname: 'Kontaktovo',
                            email: '', roles: [Role.find_by!(name: 'Zodpovedný Subjekt')])
    @tech_user = User.find_by!(firstname: 'Aplikácia', lastname: 'Odkaz pre starostu')
    @ticket = new_ticket('portal_issue_resolution')
  end

  def new_ticket(process_type)
    ticket = Ticket.create!(
      title: 'Posledný kontakt', group: @group, customer: @citizen,
      state: Ticket::State.find_by!(name: 'open'), priority: Ticket::Priority.first,
      process_type:, issue_type: 'issue', origin: 'portal', ops_state: 'sent_to_responsible'
    )
    article(ticket, type: 'web', sender: 'Customer', origin_by: @citizen, body: 'Prvý článok podnetu')
    TransactionDispatcher.commit
    ticket
  end

  def article(ticket = @ticket, type:, sender:, origin_by: nil, internal: false, body: 'Odpoveď')
    UserInfo.current_user_id = @tech_user.id
    Ticket::Article.create!(
      ticket:, type: Ticket::Article::Type.find_by!(name: type), sender: Ticket::Article::Sender.find_by!(name: sender),
      origin_by:, internal:, body:, content_type: 'text/plain', to: ('portal.responsible.subjects@odkazprestarostu.sk' if type == 'email')
    ).tap { TransactionDispatcher.commit }
  ensure
    UserInfo.current_user_id = 1
  end

  # POST /api/v1/ticket_articles with the portal's token, with the params of create_article_from_api!.
  def article_from_api(ticket = @ticket, origin_by: @subject)
    token = Token.find_by!(name: 'Token for OPS Portal and API').token
    host = Setting.get('fqdn').split(':').first
    https = Setting.get('http_type') == 'https'
    response = Thread.new do
      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.host = host
      session.https! if https
      session.post('/api/v1/ticket_articles',
                   params: { ticket_id: ticket.id, origin_by_id: origin_by.id, content_type: 'text/plain',
                             body: 'Odpoveď cez API', type: 'note', internal: false }.to_json,
                   headers: { 'Authorization' => "Token token=#{token}", 'Content-Type' => 'application/json' })
      session.response
    end.value
    assert_equal 201, response.status, response.body
    Ticket::Article.find(JSON.parse(response.body)['id'])
  end

  def assert_just_now(time, message = nil)
    refute_nil time, message
    assert_in_delta Time.zone.now + 1.minute, time, 2.minutes, message
  end

  def test_the_fields_exist
    assert ObjectManager::Attribute.exists?(object_lookup_id: ObjectLookup.by_name('Ticket'), name: 'citizen_last_contact_at')
    assert ObjectManager::Attribute.exists?(object_lookup_id: ObjectLookup.by_name('Ticket'), name: 'responsible_subject_last_contact_at')
  end

  def test_the_first_article_sets_nothing
    assert_nil @ticket.reload.citizen_last_contact_at
    assert_nil @ticket.responsible_subject_last_contact_at
  end

  def test_a_citizen_comment_from_the_portal
    article(type: 'web', sender: 'Customer', origin_by: @citizen)
    assert_just_now @ticket.reload.citizen_last_contact_at
    assert_nil @ticket.responsible_subject_last_contact_at
  end

  def test_a_responsible_subject_comment_from_the_portal_or_backoffice
    article(type: 'email', sender: 'Customer', origin_by: @subject)
    assert_just_now @ticket.reload.responsible_subject_last_contact_at
    assert_nil @ticket.citizen_last_contact_at
  end

  def test_a_responsible_subject_comment_through_the_api
    created = article_from_api
    assert_equal ['note', false, @subject.id], [created.type.name, created.internal, created.origin_by_id]
    assert_just_now @ticket.reload.responsible_subject_last_contact_at,
                    "the API article got sender #{created.sender.name}, the trigger wants Customer"
    assert_nil @ticket.citizen_last_contact_at
  end

  def test_internal_and_agent_articles_set_nothing
    article(type: 'web', sender: 'Customer', origin_by: @citizen, internal: true)
    article(type: 'note', sender: 'Agent')
    article(type: 'note', sender: 'System')
    assert_nil @ticket.reload.citizen_last_contact_at
    assert_nil @ticket.responsible_subject_last_contact_at
  end

  def test_only_on_resolution_tickets
    triage = new_ticket('portal_issue_triage')
    article(triage, type: 'web', sender: 'Customer', origin_by: @citizen)
    article(triage, type: 'email', sender: 'Customer', origin_by: @subject)
    assert_nil triage.reload.citizen_last_contact_at
    assert_nil triage.responsible_subject_last_contact_at
  end

  # '800 - ops - podnet označený za vyriešený - notifikácia' writes a public Customer note; triggers do not run on what
  # a trigger made, so it is not taken for an answer of the responsible subject.
  def test_a_customer_note_of_a_trigger_sets_nothing
    UserInfo.current_user_id = @tech_user.id
    Ticket.find(@ticket.id).update!(ops_state: 'marked_as_resolved')
    TransactionDispatcher.commit
    UserInfo.current_user_id = 1
    assert @ticket.articles.reload.any? { |a| a.sender.name == 'Customer' && a.type.name == 'note' && a.preferences['notification'] },
           'the 800 trigger wrote its note'
    assert_nil @ticket.reload.responsible_subject_last_contact_at
  end

  def test_the_backfill
    require Rails.root.join('db/migrate/20261003160718_backfill_citizen_and_responsible_subject_last_contact_at.rb').to_s

    citizen = article(type: 'web', sender: 'Customer', origin_by: @citizen)
    subject = article(type: 'email', sender: 'Customer', origin_by: @subject)
    article(type: 'web', sender: 'Customer', origin_by: @citizen, internal: true)
    article(type: 'note', sender: 'Agent')
    # a public Customer note of a trigger (the 800 triggers), made by the system user
    notification = Ticket::Article.create!(
      ticket: @ticket, type: Ticket::Article::Type.find_by!(name: 'note'),
      sender: Ticket::Article::Sender.find_by!(name: 'Customer'), internal: false, body: 'Notifikácia',
      preferences: { notification: true }, created_by_id: 1, updated_by_id: 1
    )
    citizen.update_columns(created_at: 3.days.ago.change(usec: 0))
    subject.update_columns(created_at: 2.days.ago.change(usec: 0))
    notification.update_columns(created_at: 1.day.ago.change(usec: 0))

    triage = new_ticket('portal_issue_triage')
    article(triage, type: 'web', sender: 'Customer', origin_by: @citizen)

    Ticket.where(id: [@ticket.id, triage.id]).update_all(citizen_last_contact_at: nil, responsible_subject_last_contact_at: nil)
    BackfillCitizenAndResponsibleSubjectLastContactAt.new.up

    assert_equal citizen.created_at, @ticket.reload.citizen_last_contact_at
    assert_equal subject.created_at, @ticket.responsible_subject_last_contact_at
    assert_nil triage.reload.citizen_last_contact_at, 'the triggers set it on resolution tickets only'
  end
end
