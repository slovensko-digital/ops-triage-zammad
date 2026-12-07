# What Opsi sees of a ticket a responsible subject answered by email: the email goes through Zammad's email parser
# and the postmaster filter Channel::Filter::OpsIdentifyResponsibleSubjectSender, as a real one does, and none of the
# sender's name, address, signature, text or attachment may come out.
class Ops::Opsi::EmailReplyTest < OpsTest
  SUBJECT_ID = '990001'.freeze

  SECRETS = [
    'Ján', 'Novák', 'jan.novak.rs@example.com', 'Peter', 'Kováč', 'peter.kovac.private@example.com',
    'Mária', 'Kollárová', 'maria.kollarova.private@example.com', 'odtiahnuť', '0905 123 456', 'referent',
    'Pán Novák parkuje na chodníku', 'novak-podpis.pdf', 'Fotka auta pána Nováka',
  ].freeze

  def setup
    super
    @group = Group.first
    @organization = Organization.create!(name: 'Mesto Opsiovo')
    @account = User.create!(login: "ops-rs-#{SUBJECT_ID}", firstname: 'Mesto', lastname: 'Opsiovo', email: '',
                            roles: [Role.find_by!(name: 'Zodpovedný Subjekt')])
    @member = User.create!(firstname: 'Ján', lastname: 'Novák', email: 'jan.novak.rs@example.com',
                           organization: @organization, roles: [Role.find_by!(name: 'Customer')])
    @ticket = Ticket.create!(
      number: "R-#{SUBJECT_ID}", title: 'Pán Novák parkuje na chodníku', group: @group, customer_id: 1,
      state: Ticket::State.find_by!(name: 'open'), priority: Ticket::Priority.first,
      process_type: 'portal_issue_resolution', issue_type: 'issue', origin: 'portal', ops_state: 'sent_to_responsible',
      responsible_subject: { 'label' => @organization.name, 'value' => SUBJECT_ID }
    )
  end

  def email(from:, subject:)
    mail = Mail.new
    mail.from = from
    mail.to = 'podnety@triaz.odkazprestarostu.sk'
    mail.subject = subject
    mail.message_id = "<opsi-test-#{SecureRandom.hex(4)}@example.com>"
    mail.text_part = Mail::Part.new do
      content_type 'text/plain; charset=UTF-8'
      body "Dobrý deň, auto pána Nováka sme dali odtiahnuť. [[vyriesene]]\n\nS pozdravom\nJán Novák\nreferent, " \
           "tel. 0905 123 456\njan.novak.rs@example.com"
    end
    mail.add_file(filename: 'novak-podpis.pdf', content: 'Fotka auta pána Nováka')
    Channel::EmailParser.new.process({ group_id: @group.id, trusted: false }, mail.to_s)
  end

  def report(ticket)
    JSON.parse(Ops::Opsi::TicketReport.new(ticket.reload).as_json.to_json)
  end

  def test_a_reply_of_the_responsible_subject
    ticket, article, = email(from: 'Ján Novák <jan.novak.rs@example.com>',
                             subject: "Re: Podnet #R-#{SUBJECT_ID} Pán Novák parkuje na chodníku")
    assert_equal @ticket.id, ticket.id, 'the filter puts the reply on the ticket'
    assert_equal @account.id, article.created_by_id

    result = report(@ticket)
    reply = result['articles'].find { |entry| entry['id'] == article.id }
    assert_equal ['email', 'Customer', false, @account.id], reply.values_at('type', 'sender', 'internal', 'created_by_id')
    assert_equal 'responsible_subject', result['users'][@account.id.to_s]['kind']
    resolved = result['history'].find { |entry| entry['attribute'] == 'ops_state' && entry['value_to'] == 'marked_as_resolved' }
    assert_equal 'Trigger', resolved&.dig('source', 'type'), 'the [[vyriesene]] trigger ran and is named as the source'
    assert_none_exposed result, SECRETS
  end

  # Someone outside the responsible subject's organization: the filter leaves the email alone, so Zammad makes a new
  # ticket with a new user (it does not take "R-…" in a subject as a follow-up either).
  def test_a_reply_from_someone_outside_the_organization
    ticket, _article, user = email(from: 'Peter Kováč <peter.kovac.private@example.com>',
                                   subject: "Re: Podnet #R-#{SUBJECT_ID} Pán Novák parkuje na chodníku")
    refute_equal @ticket.id, ticket.id
    assert_equal 'Kováč', user.lastname, 'the user is made from the From header'

    result = report(ticket)
    assert_equal 'customer', result['users'][user.id.to_s]['kind']
    assert_none_exposed result, SECRETS
    assert_none_exposed report(@ticket), SECRETS
  end

  def test_a_new_ticket_from_an_email
    ticket, _article, user = email(from: 'Mária Kollárová <maria.kollarova.private@example.com>',
                                   subject: 'Pán Novák parkuje na chodníku')
    refute_equal @ticket.id, ticket.id
    assert_equal user.id, ticket.customer_id

    result = report(ticket)
    assert_equal 'customer', result['users'][user.id.to_s]['kind']
    assert_none_exposed result, SECRETS
  end
end
