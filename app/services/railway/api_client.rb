require "json"
require "net/http"

module Railway
  # Railway's provisioning API is GraphQL (backboard.railway.com/graphql/v2), unlike
  # the OAuth endpoints in Railway::Client. This wraps a single project's worth of
  # calls, authenticated as the CONNECTED CUSTOMER (via their RailwayConnection's
  # access token) — Deliverabl never provisions under its own Railway account.
  # Access tokens are short-lived (1 hour); this transparently refreshes and
  # persists a new one when it's expired, so callers never see that detail.
  #
  # Mutation/query shapes here are built from Railway's published API docs and
  # community-confirmed examples, not yet exercised against the live API (no
  # Railway OAuth app has been registered/tested yet) — correct-per-documentation
  # but unverified, the same state Coding::Environments::Codespace was in before
  # Phase 3/4 shipped. The riskiest unconfirmed detail: the exact redeploy pair
  # (serviceInstanceUpdate + serviceInstanceDeploy) and the internal networking
  # hostname convention (`<service-name>.railway.internal`) used to build
  # DATABASE_URL — both should be confirmed against Railway's GraphiQL schema
  # explorer with a real token before this goes live.
  class ApiClient
    ENDPOINT = URI("https://backboard.railway.com/graphql/v2")

    class Error < StandardError; end
    class ConfigurationError < Error; end
    class Unauthorized < Error; end

    def initialize(connection:, oauth_client: Railway::Client.new)
      @connection = connection
      @oauth_client = oauth_client
    end

    def project_create(name:)
      data = query(<<~GRAPHQL, { input: { name: name } })
        mutation projectCreate($input: ProjectCreateInput!) {
          projectCreate(input: $input) { id name }
        }
      GRAPHQL
      data.fetch("projectCreate")
    end

    def default_environment_id(project_id)
      data = query(<<~GRAPHQL, { id: project_id })
        query project($id: String!) {
          project(id: $id) { environments { edges { node { id name } } } }
        }
      GRAPHQL
      edges = data.dig("project", "environments", "edges") || []
      (edges.find { |edge| edge.dig("node", "name") == "production" } || edges.first)&.dig("node", "id")
    end

    def service_create(project_id:, name:, image:)
      data = query(<<~GRAPHQL, { input: { projectId: project_id, name: name, source: { image: image } } })
        mutation serviceCreate($input: ServiceCreateInput!) {
          serviceCreate(input: $input) { id name }
        }
      GRAPHQL
      data.fetch("serviceCreate")
    end

    # Links the app service to the customer's own GitHub repo instead of an
    # image we built and pushed ourselves — Railway then redeploys on its own
    # whenever new commits land on `branch` (see Controlling GitHub Autodeploys
    # in Railway's docs). Requires the customer to have Railway's GitHub App
    # authorized with access to this repo; a repo it can't see raises Error.
    def service_create_from_repo(project_id:, name:, repo:, branch:)
      data = query(<<~GRAPHQL, { input: { projectId: project_id, name: name, source: { repo: repo }, branch: branch } })
        mutation serviceCreate($input: ServiceCreateInput!) {
          serviceCreate(input: $input) { id name }
        }
      GRAPHQL
      data.fetch("serviceCreate")
    end

    def volume_create(project_id:, service_id:, mount_path:)
      data = query(<<~GRAPHQL, { input: { projectId: project_id, serviceId: service_id, mountPath: mount_path } })
        mutation volumeCreate($input: VolumeCreateInput!) {
          volumeCreate(input: $input) { id }
        }
      GRAPHQL
      data.fetch("volumeCreate")
    end

    def set_variables(project_id:, environment_id:, service_id:, variables:)
      query(<<~GRAPHQL, { input: { projectId: project_id, environmentId: environment_id, serviceId: service_id, variables: variables } })
        mutation variableCollectionUpsert($input: VariableCollectionUpsertInput!) {
          variableCollectionUpsert(input: $input)
        }
      GRAPHQL
    end

    def create_public_domain(environment_id:, service_id:)
      data = query(<<~GRAPHQL, { input: { environmentId: environment_id, serviceId: service_id } })
        mutation serviceDomainCreate($input: ServiceDomainCreateInput!) {
          serviceDomainCreate(input: $input) { domain }
        }
      GRAPHQL
      data.dig("serviceDomainCreate", "domain")
    end

    def deploy_image(environment_id:, service_id:, image:)
      query(<<~GRAPHQL, { serviceId: service_id, environmentId: environment_id, input: { source: { image: image } } })
        mutation serviceInstanceUpdate($serviceId: String!, $environmentId: String!, $input: ServiceInstanceUpdateInput!) {
          serviceInstanceUpdate(serviceId: $serviceId, environmentId: $environmentId, input: $input)
        }
      GRAPHQL
      data = query(<<~GRAPHQL, { serviceId: service_id, environmentId: environment_id })
        mutation serviceInstanceDeploy($serviceId: String!, $environmentId: String!) {
          serviceInstanceDeploy(serviceId: $serviceId, environmentId: $environmentId)
        }
      GRAPHQL
      data.fetch("serviceInstanceDeploy")
    end

    # Manually kicks off a deploy of whatever is currently on the linked repo's
    # tracked branch — used right after linking a service to a repo (so the
    # customer doesn't have to wait for a future push) and as a belt-and-suspenders
    # nudge after we merge a review branch, in case Railway's own GitHub webhook
    # lags. Unlike deploy_image, this never changes what source the service points at.
    def redeploy_latest(environment_id:, service_id:)
      data = query(<<~GRAPHQL, { serviceId: service_id, environmentId: environment_id })
        mutation serviceInstanceDeploy($serviceId: String!, $environmentId: String!) {
          serviceInstanceDeploy(serviceId: $serviceId, environmentId: $environmentId)
        }
      GRAPHQL
      data.fetch("serviceInstanceDeploy")
    end

    def latest_deployment_status(project_id:, environment_id:, service_id:)
      data = query(<<~GRAPHQL, { input: { projectId: project_id, environmentId: environment_id, serviceId: service_id } })
        query deployments($input: DeploymentListInput!) {
          deployments(input: $input, first: 1) { edges { node { id status } } }
        }
      GRAPHQL
      data.dig("deployments", "edges", 0, "node", "status")
    end

    def service_delete(service_id)
      query(<<~GRAPHQL, { id: service_id })
        mutation serviceDelete($id: String!) {
          serviceDelete(id: $id)
        }
      GRAPHQL
    rescue Error
      nil
    end

    def project_delete(project_id)
      query(<<~GRAPHQL, { id: project_id })
        mutation projectDelete($id: String!) {
          projectDelete(id: $id)
        }
      GRAPHQL
    rescue Error
      nil
    end

    private

    def query(document, variables)
      ensure_fresh_token!
      response = post(document, variables)
      return parsed(response).fetch("data") if response_ok?(response)

      if unauthorized?(response) && refresh!
        response = post(document, variables)
        return parsed(response).fetch("data") if response_ok?(response)
      end

      raise_for(response)
    end

    def post(document, variables)
      request = Net::HTTP::Post.new(ENDPOINT)
      request["Content-Type"] = "application/json"
      request["Authorization"] = "Bearer #{@connection.access_token}"
      request.body = JSON.generate(query: document, variables: variables)
      Net::HTTP.start(ENDPOINT.hostname, ENDPOINT.port, use_ssl: true, open_timeout: 5, read_timeout: 30) { |http| http.request(request) }
    rescue SocketError, Timeout::Error, Errno::ECONNREFUSED
      raise Error, "Railway is unavailable right now. Please try again."
    end

    def response_ok?(response)
      response.code.to_i.between?(200, 299) && parsed(response)["errors"].blank?
    end

    def unauthorized?(response)
      response.code.to_i == 401 || Array(parsed(response)["errors"]).any? { |error| error["message"].to_s.match?(/unauthoriz|unauthenticated/i) }
    rescue JSON::ParserError
      false
    end

    def raise_for(response)
      body = parsed(response)
      message = Array(body["errors"]).map { |error| error["message"] }.compact.first
      raise Unauthorized, "Railway access has expired or was revoked. Reconnect and try again." if response.code.to_i == 401
      raise Error, message.presence || "Railway could not complete that request (#{response.code})."
    rescue JSON::ParserError
      raise Error, "Railway returned an unexpected response. Please try again."
    end

    def parsed(response)
      response.body.present? ? JSON.parse(response.body) : {}
    end

    def ensure_fresh_token!
      refresh! if @connection.expired?
    end

    def refresh!
      return false if @connection.refresh_token.blank?

      token_response = @oauth_client.refresh_access_token(@connection.refresh_token)
      @connection.update!(
        access_token: token_response.fetch("access_token"),
        refresh_token: token_response["refresh_token"] || @connection.refresh_token,
        access_token_expires_at: token_response["expires_in"].present? ? Time.current + token_response["expires_in"].to_i.seconds : nil
      )
      true
    rescue Railway::Client::Error
      false
    end
  end
end
