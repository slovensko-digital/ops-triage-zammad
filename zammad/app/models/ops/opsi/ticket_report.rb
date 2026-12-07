# What Opsi sees of a ticket (Ops::Opsi::TicketsController): its state and dates, its articles without their text,
# its history, the kind and organization of each user it names, and the portal issue and tickets it is linked to.
#
# Everything passes an allowlist, so a field added later stays hidden until it is added here: no title, body,
# address, note, recipient, name or email of a person. Users are IDs with their kind and roles; a history entry keeps
# its values only for the attributes in HISTORY_VALUES, otherwise it says `values_hidden`. Rules that made a change
# are their type and ID only, Opsi reads them through Ops::Opsi::RulesController.
class Ops::Opsi::TicketReport
  # Ticket attributes and custom fields that say nothing about a person.
  TICKET_FIELDS = %w[
    id number group_id state_id priority_id owner_id customer_id organization_id created_by_id updated_by_id
    created_at updated_at close_at last_close_at pending_time escalation_at first_response_at
    last_contact_at last_contact_agent_at last_contact_customer_at last_owner_update_at article_count
    type process_type issue_type category subcategory subtype origin ops_state ops_state_changed_at
    portal_public investment issue_resolved likes_count address_municipality
    responsible_subject previous_responsible_subject responsible_subject_changed_at ops_issue_identifier
  ].freeze

  # Attributes of a history entry (`attribute`, without `_id`) whose old and new values are kept. Users (owner,
  # customer…) are not here: of them only `id_from` and `id_to` are kept, as the value is the person's name.
  HISTORY_VALUES = {
    'Ticket'          => %w[
      state group priority organization type number pending_time close_at last_close_at escalation_at
      first_response_at last_contact_at last_contact_agent_at last_contact_customer_at last_owner_update_at
      process_type issue_type category subcategory subtype origin ops_state ops_state_changed_at
      portal_public investment issue_resolved likes_count address_municipality
      responsible_subject previous_responsible_subject responsible_subject_changed_at ops_issue_identifier
    ],
    'Ticket::Article' => %w[internal],
  }.freeze

  # History attributes whose IDs are users, so the report says what kind of user each is.
  USER_ATTRIBUTES = %w[owner customer created_by updated_by origin_by].freeze

  # Triage's roles from the most to the least specific; a user's kind is the first that matches one of their roles.
  KINDS = [
    ['portal',              ['Portal Tech Account']],
    ['responsible_subject', ['Zodpovedný Subjekt', 'Externý zodpovedný subjekt']],
    ['agent',               ['Admin', 'Agent', 'Administrátor dobrovoľníkov']],
    ['customer',            ['Customer', 'Portal User']],
  ].freeze

  def initialize(ticket)
    @ticket = ticket
  end

  def as_json(*)
    history  = history_entries
    articles = article_entries
    {
      ticket:        ticket_entry,
      process:       process(@ticket),
      articles:      articles,
      history:       history,
      users:         users(user_ids(articles, history)),
      links:         links,
    }
  end

  private

  def ticket_entry
    TICKET_FIELDS.index_with { |field| @ticket[field] }.merge(
      'group'    => @ticket.group&.name,
      'state'    => @ticket.state&.name,
      'priority' => @ticket.priority&.name,
      'organization' => @ticket.organization&.name,
    )
  end

  def article_entries
    Ticket::Article.where(ticket_id: @ticket.id).includes(:type, :sender).order(:created_at, :id).map do |article|
      {
        id:              article.id,
        type:            article.type&.name,
        sender:          article.sender&.name,
        internal:        article.internal,
        created_by_id:   article.created_by_id,
        origin_by_id:    article.origin_by_id,
        created_at:      article.created_at,
        updated_at:      article.updated_at,
        delivery_status: article.preferences&.dig('delivery_status'),
      }.compact
    end
  end

  def history_entries
    History.list('Ticket', @ticket.id, @ticket.history_relation_object).map do |entry|
      result = entry.slice('id', 'created_at', 'type', 'object', 'o_id', 'related_object', 'related_o_id',
                           'attribute', 'id_from', 'id_to', 'created_by_id')
      if entry['sourceable_type'].present?
        result['source'] = { 'type' => entry['sourceable_type'], 'id' => entry['sourceable_id'] }
      end
      if entry.key?('value_from') || entry.key?('value_to')
        if values_allowed?(entry)
          result['value_from'] = entry['value_from'].presence
          result['value_to'] = entry['value_to'].presence
        else
          result['values_hidden'] = true
        end
      end
      result.compact
    end
  end

  def values_allowed?(entry)
    # Recipients of an email or a notification, tags, the text of a checklist and anything else are hidden.
    return false if %w[created updated set].exclude?(entry['type'])
    # A mention keeps only the ID of the user mentioned, which it logs when it is created. Any other mention entry,
    # e.g. an update of its user, holds the user's name.
    return mention_user_id?(entry) if entry['object'] == 'Mention'

    HISTORY_VALUES.fetch(entry['object'], []).include?(entry['attribute'])
  end

  def mention_user_id?(entry)
    entry['type'] == 'created' && entry['attribute'].blank? && entry['value_from'].blank? &&
      entry['value_to'].to_s.match?(%r{\A\d+\z})
  end

  def user_ids(articles, history)
    ids = @ticket.attributes.values_at('owner_id', 'customer_id', 'created_by_id', 'updated_by_id')
    ids += articles.flat_map { |article| article.values_at(:created_by_id, :origin_by_id) }
    history.each do |entry|
      ids << entry['created_by_id']
      ids << entry['value_to'].to_i if entry['object'] == 'Mention' && entry['value_to'].present?
      ids.push(entry['id_from'], entry['id_to']) if USER_ATTRIBUTES.include?(entry['attribute'])
    end
    ids.compact.uniq
  end

  # A user's kind (system, portal, responsible_subject, agent, customer), roles and organization, never a name.
  def users(ids)
    records = User.where(id: ids).includes(:roles, :organization)
    records.to_h do |user|
      roles = user.roles.map(&:name)
      entry = {
        kind:         user.id == 1 ? 'system' : KINDS.find { |_, names| roles.intersect?(names) }&.first || 'other',
        roles:        roles,
        active:       user.active,
        organization: user.organization && { id: user.organization.id, name: user.organization.name },
      }
      [user.id, entry.compact]
    end
  end

  # Where else to look: the issue on the portal, the update a verification ticket (U-) checks, and the linked tickets
  # (a triage ticket T-, its resolution ticket R-, the verification tickets of its updates).
  def links
    {
      portal_issue:  portal_issue,
      portal_update: portal_update,
      tickets:       linked_tickets,
    }.compact
  end

  # A verification ticket holds the update's ID in ops_issue_identifier (the portal's Issues::Update#ticket_number), so
  # its issue is the one of the T- or R- ticket it is linked to.
  def portal_issue
    id = verification? ? linked_issue_identifier : issue_identifier(@ticket)
    return if !id

    portal = ENV['OPS_PORTAL_PUBLIC_URL'].presence || ENV['OPS_PORTAL_URL'].presence
    {
      id:  id,
      api: portal && File.join(portal, "api/v1/opsi/issues/#{id}"),
    }.compact
  end

  def portal_update
    id = verification? && issue_identifier(@ticket)
    id ? { id: id } : nil
  end

  def verification?
    @ticket[:process_type] == 'portal_issue_verification'
  end

  def linked_issue_identifier
    issue_tickets = linked.map(&:last).select { |ticket| ticket[:process_type].in?(%w[portal_issue_triage portal_issue_resolution]) }
    issue_tickets.filter_map { |ticket| issue_identifier(ticket) }.first
  end

  def issue_identifier(ticket)
    id = ticket[:ops_issue_identifier].to_s
    id.to_i if id.match?(%r{\A\d+\z})
  end

  # The links of this ticket to other tickets, each as [link, ticket].
  def linked
    @linked ||= begin
      links = Link.list(link_object: 'Ticket', link_object_value: @ticket.id).select { |link| link['link_object'] == 'Ticket' }
      tickets = Ticket.where(id: links.pluck('link_object_value')).index_by(&:id)
      links.filter_map { |link| tickets[link['link_object_value']]&.then { |ticket| [link, ticket] } }
    end
  end

  def linked_tickets
    linked.map do |link, ticket|
      {
        relation: link['link_type'],
        id:       ticket.id,
        number:   ticket.number,
        process:  process(ticket),
        api:      "#{triage_url}/api/v1/opsi/tickets/#{ticket.id}",
      }
    end
  end

  def process(ticket)
    case ticket[:process_type]
    when 'portal_issue_triage' then 'triage'
    when 'portal_issue_resolution' then 'resolution'
    else ticket[:process_type]
    end
  end

  def triage_url
    "#{Setting.get('http_type')}://#{Setting.get('fqdn')}"
  end
end
