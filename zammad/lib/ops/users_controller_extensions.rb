module Ops::UsersControllerExtensions
  # Sends the user to the portal on every save in the admin UI, even one that changes nothing, so saving a user again
  # resyncs them by hand. Changes are sent by Ops::UserExtensions on their own.
  def update
    super

    UserWebhookJob.perform_later(User.find(params[:id]))
  end
end
