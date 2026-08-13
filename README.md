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

### Recommended provider setup: Postmark

1. Create a Postmark server for transactional email.
2. Add and verify `deliverabl.io` as a sending domain. Publish the DKIM and
   return-path DNS records Postmark provides.
3. Create an SMTP token for the transactional message stream.
4. Set the production secrets:

   ```text
   SMTP_ADDRESS=smtp.postmarkapp.com
   SMTP_PORT=587
   SMTP_DOMAIN=deliverabl.io
   SMTP_USERNAME=<Postmark SMTP access key>
   SMTP_PASSWORD=<Postmark SMTP secret key>
   SMTP_AUTHENTICATION=plain
   SMTP_STARTTLS=true
   MAIL_FROM=deliverabl <support@deliverabl.io>
   ```

5. Deploy, create a real test account, and verify the confirmation and password
   reset messages arrive. Then check Postmark's activity screen for delivery or
   bounce details.

Resend works with the same application code. Use `smtp.resend.com`, username
`resend`, and a Resend API key as `SMTP_PASSWORD` after verifying the domain.
Either provider is preferable to sending application mail through a personal
Gmail account because transactional providers expose delivery, bounce, and
complaint information.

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
