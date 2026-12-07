# Ops::Opsi::RuleReport: what Opsi sees of a trigger or a scheduler.
class Ops::Opsi::RuleReportTest < OpsTest
  SECRETS = [
    'Jan Novak', 'jan.novak@example.com', 'jan.novak', 'novak', 'Routing Jan Novak', 'A note about Jan',
    'Hello Jan', 'Dear Jan Novak, your issue', 'vip-novak', 'Mesto Novakovo', 'zastupca.novak',
  ].freeze

  def trigger(condition: {}, perform: {})
    Trigger.new(
      id: 1, name: 'Routing Jan Novak', note: 'A note about Jan', active: true, activator: 'action',
      execution_condition_mode: 'selective', condition:, perform:
    )
  end

  def report(**)
    Ops::Opsi::RuleReport.trigger(trigger(**)).deep_stringify_keys
  end

  def test_keeps_the_values_of_ids_and_select_keys
    result = report(
      condition: {
        'ticket.ops_state'        => { 'operator' => 'is', 'value' => ['sent_to_responsible'] },
        'ticket.state_id'         => { 'operator' => 'is not', 'value' => [4, '5'] },
        'ticket.subtype'          => { 'operator' => 'is', 'value' => 'nefunkčné' },
        'ticket.ops_state_changed_at' => { 'operator' => 'before (relative)', 'value' => '15', 'range' => 'day' },
      },
      perform:   { 'ticket.ops_state' => { 'value' => 'unresolved' }, 'notification.webhook' => { 'webhook_id' => 3 } },
    )

    assert_equal({ 'operator' => 'is', 'value' => ['sent_to_responsible'] }, result['condition']['ticket.ops_state'])
    assert_equal [4, '5'], result['condition']['ticket.state_id']['value']
    assert_equal 'nefunkčné', result['condition']['ticket.subtype']['value']
    assert_equal({ 'operator' => 'before (relative)', 'value' => '15', 'range' => 'day' },
                 result['condition']['ticket.ops_state_changed_at'])
    assert_equal({ 'value' => 'unresolved' }, result['perform']['ticket.ops_state'])
    assert_equal({ 'webhook_id' => 3 }, result['perform']['notification.webhook'])
  end

  def test_hides_the_name_a_user_was_picked_by
    result = report(
      condition: { 'ticket.owner_id' => { 'operator' => 'is', 'pre_condition' => 'specific', 'value' => ['5'],
                                          'value_completion' => 'Jan Novak' } },
      perform:   { 'ticket.owner_id' => { 'pre_condition' => 'specific', 'value' => '5',
                                          'value_completion' => 'Jan Novak <jan.novak@example.com>' } },
    )

    assert_equal({ 'operator' => 'is', 'pre_condition' => 'specific', 'value' => ['5'], 'value_completion' => '[hidden]' },
                 result['condition']['ticket.owner_id'])
    assert_equal '5', result['perform']['ticket.owner_id']['value']
    assert_equal '[hidden]', result['perform']['ticket.owner_id']['value_completion']
  end

  def test_hides_the_values_of_attributes_not_on_the_list
    result = report(
      condition: {
        'ticket.title'      => { 'operator' => 'contains', 'value' => 'novak' },
        'customer.email'    => { 'operator' => 'contains', 'value' => 'jan.novak' },
        'customer.lastname' => { 'operator' => 'is', 'value' => ['novak'] },
      },
      perform:   { 'ticket.tags' => { 'operator' => 'add', 'value' => 'vip-novak' }, 'ticket.title' => { 'value' => 'novak' } },
    )

    assert_equal({ 'operator' => 'contains', 'value' => '[hidden]' }, result['condition']['ticket.title'])
    assert_equal '[hidden]', result['condition']['customer.email']['value']
    assert_equal '[hidden]', result['condition']['customer.lastname']['value']
    assert_equal({ 'operator' => 'add', 'value' => '[hidden]' }, result['perform']['ticket.tags'])
    assert_equal '[hidden]', result['perform']['ticket.title']['value']
  end

  def test_expert_conditions_take_the_attribute_from_their_name
    result = report(condition: {
                      'operator'   => 'AND',
                      'conditions' => [
                        { 'name' => 'ticket.ops_state', 'operator' => 'has changed', 'value' => [] },
                        { 'operator' => 'OR', 'conditions' => [
                          { 'name' => 'ticket.issue_type', 'operator' => 'is', 'value' => ['question'] },
                          { 'name' => 'ticket.title', 'operator' => 'contains', 'value' => 'novak' },
                        ] },
                      ],
                    })

    conditions = result['condition']['conditions']
    assert_equal 'AND', result['condition']['operator']
    assert_equal({ 'name' => 'ticket.ops_state', 'operator' => 'has changed', 'value' => [] }, conditions[0])
    assert_equal ['question'], conditions[1]['conditions'][0]['value']
    assert_equal({ 'name' => 'ticket.title', 'operator' => 'contains', 'value' => '[hidden]' }, conditions[1]['conditions'][1])
  end

  def test_keeps_only_the_id_of_a_value_picked_with_its_label
    result = report(
      condition: { 'conditions' => [{ 'name' => 'ticket.responsible_subject', 'operator' => 'is',
                                      'value' => [{ 'label' => 'Mesto Novakovo', 'value' => '42' }] }] },
      perform:   { 'ticket.responsible_subject' => { 'value' => { 'label' => 'Mesto Novakovo', 'value' => 42 } } },
    )

    assert_equal [{ 'value' => '42' }], result['condition']['conditions'][0]['value']
    assert_equal({ 'value' => 42 }, result['perform']['ticket.responsible_subject']['value'])
  end

  def test_hides_what_an_email_or_a_note_says
    result = report(perform: {
                      'notification.email' => { 'recipient' => ['ticket_owner', 'userid_5', 'jan.novak@example.com'],
                                                 'subject' => 'Hello Jan', 'body' => 'Dear Jan Novak, your issue',
                                                 'internal' => 'false', 'include_attachments' => 'true' },
                      'article.note'       => { 'subject' => 'Hello Jan', 'body' => 'Dear Jan Novak, your issue',
                                                 'internal' => 'true', 'sender' => 'Customer' },
                    })

    assert_equal({ 'recipient' => ['ticket_owner', 'userid_5', '[hidden]'], 'subject' => '[hidden]', 'body' => '[hidden]',
                   'internal' => false, 'include_attachments' => true }, result['perform']['notification.email'])
    assert_equal({ 'subject' => '[hidden]', 'body' => '[hidden]', 'internal' => true, 'sender' => 'Customer' },
                 result['perform']['article.note'])
  end

  def test_hides_unknown_settings_and_leaves_out_keys_that_are_not_paths
    result = report(perform: {
                      'ticket.state_id' => { 'value' => '4', 'zastupca' => 'zastupca.novak', 'Jan Novak' => 'x' },
                      'Jan Novak'       => { 'value' => '1' },
                      'ticket.group_id' => 'zastupca.novak',
                    })

    assert_equal({ 'value' => '4', 'zastupca' => '[hidden]' }, result['perform']['ticket.state_id'])
    assert_equal '[hidden]', result['perform']['ticket.group_id']
    refute result['perform'].key?('Jan Novak')
  end

  def test_leaves_out_the_name_and_the_note
    result = report

    refute result.key?('name')
    refute result.key?('note')
    assert_equal 'trigger', result['kind']
  end

  def test_a_scheduler_with_its_time_plan
    job = Job.new(
      id: 2, name: 'Routing Jan Novak', note: 'A note about Jan', active: true, object: 'Ticket', matching: 3,
      timeplan:  { 'days' => { 'Mon' => true, 'Tue' => false, 'Jan Novak' => true }, 'hours' => { '8' => true },
                   'minutes' => { '0' => 'true' }, 'note' => 'novak' },
      condition: { 'ticket.title' => { 'operator' => 'contains', 'value' => 'novak' } },
      perform:   { 'article.note' => { 'subject' => 'Hello Jan', 'body' => 'Dear Jan Novak, your issue', 'internal' => 'true' } }
    )
    result = Ops::Opsi::RuleReport.scheduler(job).deep_stringify_keys

    assert_equal({ 'days' => { 'Mon' => true, 'Tue' => false }, 'hours' => { '8' => true }, 'minutes' => { '0' => true } },
                 result['timeplan'])
    assert_equal 3, result['matching']
    assert_none_exposed result, SECRETS
  end

  def test_exposes_none_of_the_texts
    result = report(
      condition: {
        'ticket.title'    => { 'operator' => 'contains', 'value' => 'novak' },
        'ticket.owner_id' => { 'operator' => 'is', 'value' => ['5'], 'value_completion' => 'Jan Novak' },
        'conditions'      => [{ 'name' => 'customer.email', 'operator' => 'contains', 'value' => ['jan.novak'] }],
      },
      perform:   {
        'notification.email'        => { 'recipient' => ['jan.novak@example.com'], 'subject' => 'Hello Jan',
                                         'body' => 'Dear Jan Novak, your issue' },
        'ticket.tags'               => { 'operator' => 'add', 'value' => 'vip-novak' },
        'ticket.responsible_subject' => { 'value' => { 'label' => 'Mesto Novakovo', 'value' => 42 } },
        'ticket.owner_id'           => { 'value' => '5', 'value_completion' => 'Jan Novak <jan.novak@example.com>' },
        'ticket.state_id'           => { 'value' => '4', 'zastupca' => 'zastupca.novak' },
      },
    )

    assert_none_exposed result, SECRETS
  end
end
