module Autonomous
  # Deliberately narrower than the plan's original description ("log in as the
  # sample account, confirm data/isolation"): the starter template's actual auth
  # implementation hasn't been inspected yet (GitHub Codespaces access is still
  # pending — see the plan's Pending inputs), so guessing at specific field names/
  # submit-button labels to automate a real login risks false negatives against
  # apps built correctly but with slightly different markup. This checks the
  # narrower, still-real thing: that a recognizable login form (an email-shaped
  # input plus a password input) is actually reachable on the deployed app.
  # Automating the credentialed login/signup itself is tracked as follow-up work
  # once the template's real auth conventions are confirmed — not faked here.
  class VerifySampleAccount
    CANDIDATE_PATHS = %w[/users/sign_in /sign_in /login /users/login].freeze

    def initialize(base_url:, session: nil)
      @base_url = base_url.to_s.chomp("/")
      @owns_session = session.nil?
      @session = session
    end

    def call
      session = @session ||= DeployedBrowserSession.open

      CANDIDATE_PATHS.each do |path|
        session.visit("#{@base_url}#{path}")
        next unless login_form_present?(session)

        return { passed: true, findings: [], login_path: path }
      end

      { passed: false, findings: [ finding("no_login_form_found", "No recognizable login form was found at any conventional path (#{CANDIDATE_PATHS.join(', ')}).") ] }
    rescue StandardError => error
      { passed: false, findings: [ finding("browser_qa_unavailable", error.message) ] }
    ensure
      session&.driver&.quit if @owns_session
    end

    private

    def login_form_present?(session)
      session.has_selector?("input[type='email']", wait: 2) && session.has_selector?("input[type='password']", wait: 0)
    rescue StandardError
      false
    end

    def finding(type, detail)
      { "type" => type, "detail" => detail }
    end
  end
end
