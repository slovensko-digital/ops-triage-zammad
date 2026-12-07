# The private API for Opsi, the team's Slack assistant (slovensko-digital/opsi-bot). See Ops::Opsi::BaseController.
Zammad::Application.routes.draw do
  api_path = Rails.configuration.api_path

  scope "#{api_path}/opsi", module: 'ops/opsi', as: 'ops_opsi' do
    get 'tickets/by_number/:number', to: 'tickets#by_number', as: 'ticket_by_number', constraints: { number: %r{[^/]+} }
    get 'tickets/:id',               to: 'tickets#show',      as: 'ticket',           constraints: { id: %r{\d+} }
    get 'triggers/:id',              to: 'rules#trigger',     as: 'trigger',          constraints: { id: %r{\d+} }
    get 'schedulers/:id',            to: 'rules#scheduler',   as: 'scheduler',        constraints: { id: %r{\d+} }
  end
end
