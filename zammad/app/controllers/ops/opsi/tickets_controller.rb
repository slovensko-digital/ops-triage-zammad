# A ticket for Opsi by its ID or its number (T-0123, R-0123, M-0123, or Zammad's own number). See Ops::Opsi::TicketReport.
class Ops::Opsi::TicketsController < Ops::Opsi::BaseController
  # GET /api/v1/opsi/tickets/:id
  def show
    render json: Ops::Opsi::TicketReport.new(Ticket.find(params[:id])).as_json
  end

  # GET /api/v1/opsi/tickets/by_number/:number
  def by_number
    render json: Ops::Opsi::TicketReport.new(Ticket.find_by!(number: params[:number])).as_json
  end
end
