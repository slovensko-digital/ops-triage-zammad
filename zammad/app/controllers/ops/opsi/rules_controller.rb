# A trigger or a scheduler for Opsi by its ID, the ID a ticket's history names as the source of a change.
# See Ops::Opsi::RuleReport.
class Ops::Opsi::RulesController < Ops::Opsi::BaseController
  # GET /api/v1/opsi/triggers/:id
  def trigger
    render json: Ops::Opsi::RuleReport.trigger(Trigger.find(params[:id]))
  end

  # GET /api/v1/opsi/schedulers/:id
  def scheduler
    render json: Ops::Opsi::RuleReport.scheduler(Job.find(params[:id]))
  end
end
