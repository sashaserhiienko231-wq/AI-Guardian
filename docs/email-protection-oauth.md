# Email Protection OAuth setup

Email Protection is currently honest about its integration state: it provides manual
text/header/attachment analysis, but it does not claim automatic mailbox access.
Automatic Gmail and Microsoft 365 scanning require provider credentials and a
completed OAuth/polling implementation.

## Gmail

1. Create an OAuth 2.0 application in Google Cloud Console.
2. Configure an authorized redirect URI for the Backend callback.
3. Enable the Gmail API.
4. Set:
   - `GMAIL_CLIENT_ID`
   - `GMAIL_CLIENT_SECRET`
   - `GMAIL_REDIRECT_URI`
5. Request only `gmail.readonly` or narrower metadata scopes needed by the
   implementation. Do not request message deletion or send scopes.

## Microsoft 365 / Outlook

1. Register an application in Microsoft Entra ID.
2. Add the public callback URI as an OAuth redirect URI.
3. Configure delegated Microsoft Graph permissions for read-only mail access,
   normally `Mail.Read` (and only the minimum required sign-in permissions).
4. Set:
   - `OUTLOOK_CLIENT_ID`
   - `OUTLOOK_CLIENT_SECRET`
   - `OUTLOOK_TENANT_ID`
   - `OUTLOOK_REDIRECT_URI`

## Runtime requirements

- The Backend must complete OAuth authorization with an anti-CSRF `state`.
- Refresh tokens must be encrypted at rest, never logged, and isolated by user.
- Gmail should poll via history/change APIs or use Pub/Sub if configured.
- Outlook should poll Delta Query results or use Microsoft Graph subscriptions.
- Polling must be bounded, retry safely, and de-duplicate message IDs.
- Attachments must remain metadata-only unless the user explicitly consents.
- The user must be able to revoke access and disconnect an account.
- Tokens and message bodies must be deleted according to the retention policy.
- HTML must be sanitized and links must pass the existing public-URL SSRF checks.

## Proposed implementation plan (not started)

The current Backend has user authentication and per-user scan history, but no
mailbox-account model, token encryption, OAuth callbacks, durable worker, or
mailbox event store. Do not treat the provider environment variables above as
an active connection. Implement Gmail first; add Outlook only after the Gmail
flow and worker are independently validated.

1. **Configuration and consent:** keep the Google client secret and a separate
   `MAILBOX_TOKEN_ENCRYPTION_KEY` on the Backend. Add an explicit user consent
   screen and server-side authorization-code flow with unpredictable,
   short-lived, single-use `state`, exact redirect URI validation, and callback
   CSRF checks. Never expose the client secret or refresh token to Flutter.
   Request the read-only Gmail scope only after explaining that it grants access
   to message contents; do not request send, modify, or delete scopes. Google
   OAuth verification and any required restricted-scope security assessment
   must be completed before public production use.
2. **Persistence and account controls:** add an owner-scoped mailbox account
   table with provider subject, encrypted refresh token, granted scopes,
   connection state, and sync cursor. Encrypt tokens with authenticated
   encryption (AES-GCM via a maintained crypto library), using a dedicated
   key-management configuration rather than the auth signing key. Add
   owner-filtered list, disconnect/revoke, and delete-scan-data operations.
   Fail closed when encryption configuration is absent.
3. **Automatic sync:** add a durable worker that uses Gmail `users.history`
   from its persisted history cursor and fetches only newly changed message
   metadata and required headers/body parts. Use bounded batches, per-account
   backoff, token refresh, rate-limit handling, and a unique
   `(account_id, provider_message_id)` key for idempotent processing. Gmail
   Pub/Sub `watch` can replace the polling trigger later; it requires a
   configured Pub/Sub topic, push authentication, and periodic watch renewal.
   If a history cursor expires, perform a bounded resync and deduplicate rather
   than silently skipping messages. Never rely on an in-process FastAPI
   background task for durable polling.
4. **Privacy-preserving analysis and alerts:** initially analyze sender,
   subject, authentication headers, extracted links, and available attachment
   metadata locally. Do not download or execute attachments, load remote HTML
   resources, or send message text to an AI provider by default. Persist only
   scan results and minimum message identifiers, apply an explicit retention
   period, and create in-app events only for suspicious/dangerous messages.
   Validate every extracted URL with the existing SSRF checks; do not fetch
   destinations from the worker.
5. **UI, tests, and rollout:** show disconnected/configuration errors honestly,
   account status, last sync, counts, scan history, and notification/polling
   settings. Test OAuth state/replay/denial, token expiry and refresh, paging,
   duplicates, worker retries, cursor expiry, attachment metadata-only
   handling, tenant isolation, disconnect/revocation, retention, and forbidden
   mail actions with mock provider responses. Deploy disabled by default until
   OAuth verification, encryption keys, worker health, and privacy review are
   confirmed.

**Required before implementation:** Google Cloud OAuth client ID/secret,
   HTTPS callback URI, Gmail API enabled, approved consent-screen configuration
   and any required Google verification; a separately managed token-encryption
   key; and a durable worker deployment. These credentials are not present in
   the repository and have not been tested or configured here.
