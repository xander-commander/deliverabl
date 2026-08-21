module Autonomous
  class NotifyCustomer
    def initialize(build)
      @build = build
    end

    def call
      return if @build.customer_notified_at.present?

      ProjectMailer.with(project: @build.project).autonomous_build_ready.deliver_now
      @build.update!(customer_notified_at: Time.current)
    end
  end
end
