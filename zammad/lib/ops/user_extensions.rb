module Ops::UserExtensions
  # What Triage::UpdatePortalUserFromTriageJob in the portal reads from a Triage user.
  PORTAL_SYNCED_ATTRIBUTES = %w[organization_id firstname lastname email banned].freeze

  # Tells the portal about a user (UserWebhookJob) whenever something it reads changes, however the change is made:
  # the admin UI, the API, an organization's members, an import. A user created with an organization has to reach
  # the portal too, not only one that is edited afterwards.
  def self.prepended(base)
    # Not if: :organization_id?, Zammad's User#organization_id?(id) checks for a given organization.
    base.after_create :ops_note_portal_sync, if: -> { organization_id.present? }
    base.after_update :ops_note_portal_sync, if: -> { saved_changes.keys.intersect?(PORTAL_SYNCED_ATTRIBUTES) }
  end

  # Zammad calls this when an organization adds or removes the user through its members, which leaves no trace in
  # saved_changes, and when the user's roles change.
  def note_membership_change(record = nil)
    super

    ops_note_portal_sync if persisted?
  end

  def check_login
    # If login is specified (on user creation) do not try to generate a new one if not unique
    #
    # When creating users from OPS portal, we need to ensure that a user is not created multiple times, thus we provide unique value in login attribute.
    # By default, Zammad generates a new login if the provided one is not unique
    #
    if login.present?
      self.login = login.downcase.strip
      exists = User.find_by(login: login)
      return true if !exists || exists.id == id

      raise Exceptions::UnprocessableContent, "Invalid user login generation for login #{login}!"
    end

    super
  end

  private

  # Once per transaction, after its commit: Rails runs the commit callbacks of a record only on the last instance of it
  # saved in the transaction, and not at all on an association write.
  def ops_note_portal_sync
    transaction = self.class.current_transaction
    return if ops_portal_sync_transactions.include?(transaction)

    ops_portal_sync_transactions << transaction
    transaction.after_rollback { ops_portal_sync_transactions.delete(transaction) }
    transaction.after_commit do
      ops_portal_sync_transactions.delete(transaction)
      UserWebhookJob.perform_later(self)
    end
  end

  def ops_portal_sync_transactions = @ops_portal_sync_transactions ||= Set.new
end
