# Ops::Opsi::TicketReport: what Opsi sees of a ticket.
class Ops::Opsi::TicketReportTest < OpsTest
  SECRETS = [
    'Ján', 'Novák', 'jan.novak.opsi@example.com', 'Eva', 'Horvátová', 'eva.horvatova.opsi@example.com',
    'Peter', 'Kováč', 'peter.kovac.opsi@example.com',
    'Pán Novák parkuje na chodníku', 'Pred domom Hlavná 12 stojí auto', 'Hlavná 12',
    'Odpoveď pre pána Nováka', 'Ďakujem, Ján Novák', 'Poznámka o pánovi Novákovi',
  ].freeze

  def setup
    super
    @group = Group.first
    @customer = User.create!(firstname: 'Ján', lastname: 'Novák', email: 'jan.novak.opsi@example.com',
                             roles: [Role.find_by!(name: 'Customer')])
    @agent = create_agent('Eva', 'Horvátová', 'eva.horvatova.opsi@example.com')
    @other_agent = create_agent('Peter', 'Kováč', 'peter.kovac.opsi@example.com')
    @ticket = Ticket.create!(
      title: 'Pán Novák parkuje na chodníku', group: @group, customer: @customer, owner: @agent,
      state: Ticket::State.find_by!(name: 'new'), priority: Ticket::Priority.first,
      process_type: 'portal_issue_triage', ops_state: 'received', ops_issue_identifier: '300300',
      description: 'Pred domom Hlavná 12 stojí auto', address_street: 'Hlavná 12'
    )
  end

  def create_agent(firstname, lastname, email)
    User.create!(firstname:, lastname:, email:, roles: [Role.find_by!(name: 'Agent')],
                 group_names_access_map: { Group.first.name => 'full' })
  end

  def add_article(**attributes)
    Ticket::Article.create!(
      ticket: @ticket, type: Ticket::Article::Type.find_by!(name: 'email'),
      sender: Ticket::Article::Sender.find_by!(name: 'Customer'), content_type: 'text/plain', internal: false,
      from: 'Ján Novák <jan.novak.opsi@example.com>', to: 'Eva Horvátová <eva.horvatova.opsi@example.com>',
      subject: 'Pán Novák parkuje na chodníku', body: 'Ďakujem, Ján Novák', **attributes
    )
  end

  def report
    JSON.parse(Ops::Opsi::TicketReport.new(@ticket.reload).as_json.to_json)
  end

  def history(result, attribute)
    result['history'].select { |entry| entry['attribute'] == attribute }
  end

  def test_the_ticket_without_its_texts
    result = report

    assert_equal @ticket.id, result['ticket']['id']
    assert_equal 'triage', result['process']
    assert_equal 'received', result['ticket']['ops_state']
    assert_equal @agent.id, result['ticket']['owner_id']
    assert_equal @group.name, result['ticket']['group']
    refute result['ticket'].key?('title')
    refute result['ticket'].key?('description')
    refute result['ticket'].key?('address_street')
  end

  def test_articles_without_their_text
    article = add_article
    add_article(sender: Ticket::Article::Sender.find_by!(name: 'Agent'), type: Ticket::Article::Type.find_by!(name: 'note'),
                internal: true, body: 'Poznámka o pánovi Novákovi', subject: 'Odpoveď pre pána Nováka')

    first, second = report['articles']
    assert_equal({ 'id' => article.id, 'type' => 'email', 'sender' => 'Customer', 'internal' => false },
                 first.slice('id', 'type', 'sender', 'internal'))
    assert_equal %w[created_at created_by_id id internal sender type updated_at], first.keys.sort
    assert_equal ['note', 'Agent', true], second.values_at('type', 'sender', 'internal')
  end

  def test_history_keeps_the_values_on_the_list_and_only_the_ids_of_users
    @ticket.update!(ops_state: 'sent_to_responsible')
    @ticket.update!(owner: @other_agent)
    @ticket.update!(title: 'Odpoveď pre pána Nováka')
    result = report

    ops_state = history(result, 'ops_state').last
    assert_equal %w[received sent_to_responsible], ops_state.values_at('value_from', 'value_to')

    owner = history(result, 'owner').last
    assert_equal [@agent.id, @other_agent.id], owner.values_at('id_from', 'id_to')
    assert owner['values_hidden']
    refute owner.key?('value_to')

    title = history(result, 'title').last
    assert title['values_hidden']
    refute title.key?('value_to')
  end

  def test_users_are_their_kind_and_roles
    Mention.create!(mentionable: @ticket, user: @other_agent)
    users = report['users']

    assert_equal %w[active kind roles], users[@customer.id.to_s].keys.sort
    assert_equal 'customer', users[@customer.id.to_s]['kind']
    assert_equal 'agent', users[@agent.id.to_s]['kind']
    assert_equal 'agent', users[@other_agent.id.to_s]['kind'], 'a mentioned user is in users too'
    assert_equal 'system', users['1']['kind']
  end

  def test_a_mention_keeps_only_the_id_of_its_user
    mention = Mention.create!(mentionable: @ticket, user: @other_agent)
    mention.update!(user: @agent)
    result = report

    created = result['history'].find { |entry| entry['object'] == 'Mention' && entry['type'] == 'created' }
    assert_equal @other_agent.id.to_s, created['value_to']

    updated = result['history'].find { |entry| entry['object'] == 'Mention' && entry['type'] == 'updated' }
    assert updated, 'Zammad logs the update of a mention'
    assert updated['values_hidden']
    refute updated.key?('value_to')
    assert_none_exposed result, SECRETS
  end

  def test_links_to_the_portal_issue_and_the_linked_tickets
    resolution = Ticket.create!(title: 'Odpoveď pre pána Nováka', group: @group, customer: @customer,
                                state: Ticket::State.find_by!(name: 'new'), priority: Ticket::Priority.first,
                                process_type: 'portal_issue_resolution')
    Link.add(link_type: 'normal', link_object_source: 'Ticket', link_object_source_value: @ticket.id,
             link_object_target: 'Ticket', link_object_target_value: resolution.id)
    links = report['links']

    assert_equal 300_300, links['portal_issue']['id']
    linked = links['tickets'].sole
    assert_equal [resolution.id, resolution.number, 'resolution'], linked.values_at('id', 'number', 'process')
    assert linked['api'].end_with?("/api/v1/opsi/tickets/#{resolution.id}")
  end

  def test_a_verification_ticket_links_the_issue_of_its_ticket_and_its_update
    @ticket.update!(process_type: 'portal_issue_resolution')
    verification = Ticket.create!(title: 'Aktualizácia podnetu', group: @group, customer: @customer,
                                  state: Ticket::State.find_by!(name: 'new'), priority: Ticket::Priority.first,
                                  process_type: 'portal_issue_verification', ops_issue_identifier: '50618')
    Link.add(link_type: 'parent', link_object_source: 'Ticket', link_object_source_value: @ticket.id,
             link_object_target: 'Ticket', link_object_target_value: verification.id)
    links = JSON.parse(Ops::Opsi::TicketReport.new(verification.reload).as_json.to_json)['links']

    assert_equal 300_300, links['portal_issue']['id'], 'the issue of the R- ticket, not the update'
    assert links['portal_issue']['api'].end_with?('/api/v1/opsi/issues/300300') if links['portal_issue']['api']
    assert_equal({ 'id' => 50_618 }, links['portal_update'])
    assert_equal [@ticket.id], links['tickets'].pluck('id')
  end

  def test_an_issue_ticket_has_no_portal_update
    refute report['links'].key?('portal_update')
  end

  def test_exposes_none_of_the_texts
    add_article
    add_article(internal: true, body: 'Poznámka o pánovi Novákovi', subject: 'Odpoveď pre pána Nováka')
    @ticket.update!(owner: @other_agent, title: 'Odpoveď pre pána Nováka', ops_state: 'sent_to_responsible')
    Mention.create!(mentionable: @ticket, user: @other_agent)

    assert_none_exposed report, SECRETS
  end
end
