# One-off: Triage sent the user webhook only when a user was saved in the admin UI, so users created in an
# organization (or added through its members) never reached the portal. Sends every user with an organization again,
# which is what saving them does. Users the portal already has are updated to the same state.
class OpsResendUsersWithOrganizationToPortal < ActiveRecord::Migration[7.2]
  def up
    return unless Setting.exists?(name: 'system_init_done')

    User.where.not(organization_id: nil).find_each { |user| UserWebhookJob.perform_later(user) }
  end

  def down; end
end
