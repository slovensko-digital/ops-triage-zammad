# What Opsi sees of a trigger or a scheduler (Ops::Opsi::RulesController): when it runs, its conditions and what it
# does, without its name, its note or the text of what it writes (email and note subjects and bodies).
#
# Conditions and actions pass an allowlist, so whatever Zammad or an admin adds later stays hidden until it is added
# here. Kept are the attribute paths (ticket.ops_state, notification.email…), the operators, and a `value` only for
# an attribute in SHOWN_ATTRIBUTES, whose values are IDs and select keys. Any other value, e.g. a title the rule looks
# for, a tag, an email's subject and body or the name of a user picked in the admin UI (`value_completion`), becomes
# "[hidden]", and a key that is not a plain attribute path is left out. Users stay IDs (`ticket.owner_id`).
class Ops::Opsi::RuleReport
  HIDDEN = '[hidden]'.freeze

  # Attributes whose values in a condition or an action are shown: IDs, select keys, numbers and dates.
  SHOWN_ATTRIBUTES = %w[
    ticket.action ticket.state_id ticket.group_id ticket.priority_id ticket.owner_id ticket.customer_id
    ticket.organization_id ticket.created_by_id ticket.updated_by_id ticket.mention_user_ids
    ticket.type ticket.process_type ticket.issue_type ticket.category ticket.subcategory ticket.subtype ticket.origin
    ticket.ops_state ticket.portal_public ticket.investment ticket.issue_resolved ticket.likes_count
    ticket.address_municipality ticket.responsible_subject ticket.previous_responsible_subject
    ticket.created_at ticket.updated_at ticket.pending_time ticket.close_at ticket.escalation_at
    ticket.last_contact_at ticket.ops_state_changed_at ticket.responsible_subject_changed_at
    article.action article.type_id article.sender_id article.internal article.created_by_id
    customer.role_ids customer.organization_id customer.origin
  ].freeze

  # Keys of Zammad's operators and options, e.g. "AND", "is not", "before (relative)", "specific", "day".
  VOCABULARY_KEYS = %w[operator pre_condition range].freeze
  VOCABULARY = %r{\A[A-Za-z0-9_ ().:-]{1,40}\z}

  # An attribute path, e.g. ticket.ops_state, notification.email, and the keys of an action, e.g. webhook_id.
  PATH = %r{\A[a-z0-9_]{1,40}(\.[a-z0-9_]{1,40})?\z}

  # A value of a shown attribute: an ID, a select key or a date, e.g. 4, sent_to_responsible, nefunkčné.
  VALUE = %r{\A[[:alnum:]_.:+-]{1,64}\z}

  # Who an email goes to, e.g. ticket_owner, article_last_sender, userid_5.
  RECIPIENT = %r{\A(ticket_[a-z_]{1,30}|article_last_sender|userid_\d{1,10})\z}

  def self.trigger(trigger)
    {
      kind:                     'trigger',
      id:                       trigger.id,
      active:                   trigger.active,
      activator:                trigger.activator,
      execution_condition_mode: trigger.execution_condition_mode,
      condition:                rule(trigger.condition),
      perform:                  rule(trigger.perform),
      created_at:               trigger.created_at,
      updated_at:               trigger.updated_at,
      updated_by_id:            trigger.updated_by_id,
    }
  end

  def self.scheduler(job)
    {
      kind:          'scheduler',
      id:            job.id,
      active:        job.active,
      object:        job.object,
      condition:     rule(job.condition),
      perform:       rule(job.perform),
      timeplan:      timeplan(job.timeplan),
      matching:      job.matching,
      running:       job.running,
      last_run_at:   job.last_run_at,
      next_run_at:   job.next_run_at,
      created_at:    job.created_at,
      updated_at:    job.updated_at,
      updated_by_id: job.updated_by_id,
    }
  end

  # A condition or an action: a hash of attribute paths and their settings, or (in expert mode) an operator with a
  # list of conditions, each naming its attribute in `name`.
  def self.rule(value, attribute = nil)
    return HIDDEN if !value.is_a?(Hash)

    attribute = value['name'] if value['name'].is_a?(String) && value['name'].match?(PATH)
    value.each_with_object({}) do |(key, item), result|
      key = key.to_s
      next if !key.match?(PATH)

      result[key] = setting(key, item, attribute)
    end
  end

  def self.setting(key, item, attribute)
    case key
    when 'name'                   then item.is_a?(String) && item.match?(PATH) ? item : HIDDEN
    when 'conditions'             then Array.wrap(item).map { |condition| rule(condition) }
    when 'value'                  then SHOWN_ATTRIBUTES.include?(attribute) ? shown_value(item) : HIDDEN
    when 'recipient'              then Array.wrap(item).map { |recipient| matching(recipient, RECIPIENT) }
    when 'internal', 'include_attachments' then boolean(item)
    when 'webhook_id'             then matching(item, %r{\A\d{1,10}\z})
    when 'sender'                 then %w[Agent Customer System].include?(item) ? item : HIDDEN
    when *VOCABULARY_KEYS         then matching(item, VOCABULARY)
    else
      # An attribute path with its settings, e.g. "ticket.state_id" => { "operator" => "is", "value" => ["2"] }.
      key.include?('.') && item.is_a?(Hash) ? rule(item, key) : HIDDEN
    end
  end

  # One value or a list of them. A value picked from a list in the admin UI (the responsible subject) is
  # { label, value }: only its value is kept, the label is a name.
  def self.shown_value(item)
    case item
    when Array then item.map { |element| shown_value(element) }
    when Hash  then { 'value' => matching(item['value'], VALUE) }
    else matching(item, VALUE)
    end
  end

  def self.matching(item, pattern)
    case item
    when Integer, TrueClass, FalseClass, NilClass then item
    when String then item.match?(pattern) ? item : HIDDEN
    else HIDDEN
    end
  end

  def self.boolean(item)
    case item
    when true, 'true' then true
    when false, 'false' then false
    else HIDDEN
    end
  end

  # The days, hours and minutes a scheduler runs at, e.g. { "days" => { "Mon" => true }, "hours" => { "8" => true } }.
  def self.timeplan(plan)
    plan = plan.is_a?(Hash) ? plan : {}
    %w[days hours minutes].index_with do |unit|
      slots = plan[unit].is_a?(Hash) ? plan[unit] : {}
      slots.each_with_object({}) do |(slot, on), result|
        result[slot.to_s] = boolean(on) if slot.to_s.match?(%r{\A[A-Za-z0-9]{1,3}\z})
      end
    end
  end
end
