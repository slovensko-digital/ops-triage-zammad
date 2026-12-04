module Ops::UsersControllerExtensions
  # Sends a user created in an organization to the portal, as update does on every save. Users without an organization
  # (e.g. the citizens the portal creates) are left out, the portal has nothing to do with them.
  def create
    super

    return if response.status != 201

    user = User.find_by(id: JSON.parse(response.body)['id'])
    UserWebhookJob.perform_later(user) if user&.organization_id.present?
  end

  def update
    super

    UserWebhookJob.perform_later(User.find(params[:id]))
  end
end
