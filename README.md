# deliverabl

## Transactional email

Production sends account confirmations, password resets, project invitations,
comment notifications, application updates, and daily project recaps through
SMTP. Configure these environment variables before deployment:

- `SMTP_ADDRESS`
- `SMTP_PORT` (defaults to `587`)
- `SMTP_DOMAIN` (defaults to `deliverabl.io`)
- `SMTP_USERNAME`
- `SMTP_PASSWORD`
- `SMTP_AUTHENTICATION` (defaults to `plain`)
- `SMTP_STARTTLS` (defaults to `true`)
- `MAIL_FROM` (defaults to `deliverabl <support@deliverabl.io>`)

New accounts can use the app for two days while confirming their address. The
confirmation link expires after seven days. The production recurring-job
schedule sends project activity recaps daily at 5 p.m.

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
