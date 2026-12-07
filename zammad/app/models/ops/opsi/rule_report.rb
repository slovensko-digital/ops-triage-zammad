# What Opsi sees of a trigger or a scheduler (Ops::Opsi::RulesController): when it runs, its conditions and what it
# does, without its name, its note or the text of what it writes (email and note subjects and bodies).
#
# Every string in the conditions and actions passes `clean`: Zammad's own vocabulary (operators, attribute paths,
# select keys, recipient kinds like ticket_owner or userid_5) and IDs are kept, any other text becomes "[text]",
# so no name or email address of a person comes out. Users stay IDs (an owner set by the rule is `ticket.owner_id`).
class Ops::Opsi::RuleReport
  HIDDEN = '[text]'.freeze

  # Keys whose values are text a person wrote, hidden whatever they hold.
  TEXT_KEYS = %w[subject body note name_template].freeze

  # Keys whose values are Zammad's operators and options (e.g. "is not", "before (relative)").
  VOCABULARY_KEYS = %w[operator pre_condition range sender value_completion].freeze
  VOCABULARY = %r{\A[A-Za-z0-9_ ().:-]{1,40}\z}

  # IDs, attribute paths and select keys, e.g. 4, ticket.ops_state, portal_issue_triage, userid_5, article_last_sender.
  TOKEN = %r{\A[a-z0-9_.:-]{1,64}\z}

  def self.trigger(trigger)
    {
      kind:                     'trigger',
      id:                       trigger.id,
      active:                   trigger.active,
      activator:                trigger.activator,
      execution_condition_mode: trigger.execution_condition_mode,
      condition:                clean(trigger.condition),
      perform:                  clean(trigger.perform),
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
      condition:     clean(job.condition),
      perform:       clean(job.perform),
      timeplan:      job.timeplan,
      matching:      job.matching,
      running:       job.running,
      last_run_at:   job.last_run_at,
      next_run_at:   job.next_run_at,
      created_at:    job.created_at,
      updated_at:    job.updated_at,
      updated_by_id: job.updated_by_id,
    }
  end

  def self.clean(value, key = nil)
    case value
    when Hash
      value.to_h { |k, v| [k, TEXT_KEYS.include?(k.to_s) ? HIDDEN : clean(v, k.to_s)] }
    when Array
      value.map { |item| clean(item, key) }
    when String
      clean_string(value, key)
    when Integer, Float, TrueClass, FalseClass, NilClass
      value
    else
      HIDDEN
    end
  end

  def self.clean_string(value, key)
    return value if value.empty? || value.match?(TOKEN)
    return value if VOCABULARY_KEYS.include?(key) && value.match?(VOCABULARY)

    HIDDEN
  end
end
