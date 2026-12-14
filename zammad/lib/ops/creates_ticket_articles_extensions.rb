# An import request (Ops::ImportRequest) sends no email, so it saves an article of type email in a group without an
# email address, which Zammad refuses otherwise: the portal imports a responsible subject's replies as such, into the
# group responsible_subjects:pre_activate leaves without an email address until the activation.
module Ops::CreatesTicketArticlesExtensions
  private

  def article_create(ticket, params)
    return super if !Ops::ImportRequest.active? || ticket.group.nil? || ticket.group.email_address.present?

    # only Zammad's check reads it: the article loads its ticket and group again, and adds no email metadata on import
    email_address = ticket.group.association(:email_address)
    email_address.target = EmailAddress.new(email: 'import@example.invalid')
    begin
      super
    ensure
      email_address.reset
    end
  end
end
