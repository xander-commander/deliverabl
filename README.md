# deliverabl

This README would normally document whatever steps are necessary to get the
application up and running.

Things you may want to cover:

* Ruby version

* System dependencies

* Configuration

* Database creation

* Database initialization

* How to run the test suite

* Services (job queues, cache servers, search engines, etc.)

* Deployment instructions

* ...

## GitHub App setup

Builder repository setup uses a GitHub App; it never accepts personal access tokens or SSH keys. Configure the app with:

* Setup URL: `https://YOUR_HOST/github/callback`
* Callback URL: `https://YOUR_HOST/github/callback`
* Webhook URL: `https://YOUR_HOST/github/webhook`
* Request user authorization during installation: enabled
* Repository permissions: Administration (read/write), Contents (read/write), and Metadata (read-only)
* Subscribe to the Installation event so deleted and suspended installations are marked disconnected

Store `GITHUB_APP_ID`, `GITHUB_APP_SLUG`, `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET`, `GITHUB_PRIVATE_KEY`, and `GITHUB_WEBHOOK_SECRET` in deployment secrets or under the equivalent `github` keys in Rails credentials. Never commit those values. GitHub installation access tokens are minted on demand and are not stored. GitHub App user and refresh tokens needed for customer-owned personal repositories are encrypted at rest.
