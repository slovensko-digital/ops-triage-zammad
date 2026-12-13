# Import mode for one API request: the portal imports the issues of an archived municipality with the header
# X-Ops-Import: true, and Triage handles that request as if the import_mode setting were on, so the tickets keep their
# created_at, no trigger, notification or email runs for them, while every other request and job runs as usual.
#
# The header counts only for a user with admin.ticket (the portal's tech account), others' requests run as usual.
module Ops::ImportRequest
  HEADER = 'X-Ops-Import'.freeze

  thread_mattr_accessor :check, instance_accessor: false

  # The check is called, not stored as a value: the request turns import mode on before it is authenticated, the
  # current user is known only by the time the action runs.
  def self.during(check)
    self.check = check
    yield
  ensure
    self.check = nil
  end

  def self.active?
    check&.call == true
  end

  module SettingExtensions
    def get(name)
      return true if name.to_s == 'import_mode' && Ops::ImportRequest.active?

      super
    end
  end

  module ControllerExtensions
    private

    def handle_transaction(&block)
      Ops::ImportRequest.during(-> { ops_import_request? }) { super(&block) }
    ensure
      # in import mode TransactionDispatcher.perform returns before it empties the thread's event buffer, the next
      # request on this thread would run the triggers of this one's tickets
      TransactionDispatcher.reset if @ops_import_request
    end

    def ops_import_request?
      return @ops_import_request if !@ops_import_request.nil?
      return false if !request.headers[Ops::ImportRequest::HEADER].to_s.casecmp?('true')
      return false if !current_user

      @ops_import_request = current_user.permissions?('admin.ticket')
    end
  end
end
