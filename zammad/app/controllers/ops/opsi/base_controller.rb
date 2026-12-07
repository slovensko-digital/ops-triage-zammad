# The private API for Opsi, the team's Slack assistant (slovensko-digital/opsi-bot), so it can tell whether a ticket
# went wrong or there is a bug: tickets with their articles and history, and the rules (triggers, schedulers) that
# changed them. Only IDs, states and dates: never a person's name, an email address or text a person wrote, and not
# the names of rules either (anyone can name a trigger after a person). Only a caller with OPSI_API_TOKEN gets in.
class Ops::Opsi::BaseController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  before_action :authenticate

  rescue_from ActiveRecord::RecordNotFound do
    render json: { message: 'not_found' }, status: :not_found
  end

  private

  def authenticate
    expected = ENV['OPSI_API_TOKEN'].presence
    authenticate_or_request_with_http_token('Opsi') do |token, _|
      expected.present? && ActiveSupport::SecurityUtils.secure_compare(token, expected)
    end
  end
end
