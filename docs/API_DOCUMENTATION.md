# API Documentation

Interactive documentation is available at `/docs` while `API_PRODUCTION` is not
`true`.

With `API_AUTH_TOKEN` set, every request except the public ones needs the header
`Authorization: Bearer <token>`.

The header `X-Mailbox-Key` tells people apart: a random value of at least 32 characters that
the application creates. History, statistics, export, lessons, and Gmail need it and answer
with 422 without it. Checks work without it, but are not stored.

## Public

- `GET /health`, `GET /api/v1/health`
- `GET /ready`, `GET /api/v1/ready`: state of the database, the model, and the
  providers; 503 when the service cannot work. Without the token, a good answer about the
  database can be 30 minutes old, so that strangers cannot keep it awake

## Checks

- `GET /api/v1/session`: confirms the address and the token
- `POST /api/v1/scanner/url` with `{"url"}`
- `POST /api/v1/scanner/url/ml` with `{"url"}`: only the model
- `POST /api/v1/scanner/email` with `{"sender", "subject", "body", "headers"}`, where
  `headers` is an object with header names and values
- `POST /api/v1/scanner/qr` with `{"content"}`

The answer has `risk_score` (0 to 100), `risk_category` (`Safe`, `Low`, `Medium`,
`High`, `Critical`, or `UNKNOWN`), `indicators`, `explanations`,
`recommended_actions`, `target`, and `checks`. The last one tells which sources
took part, for example `"dns": "timeout"` or `"safe_browsing": "not_configured"`.
`Safe` requires a known official domain. A clean answer of Safe Browsing is not enough.

There is no password endpoint: passwords are reviewed only in the application.

## Protection sources

- `GET /api/v1/protection`: the state of `database`, `dns`, `gemini`, `safe_browsing`,
  `blocklist`, `ml_model`, and `mail`, each with `state`, `code`, `checked_at`, and details.
  A result is at most 5 minutes old
- `POST /api/v1/protection/{component}/check`: checks one source now

`state` is `ready`, `connected`, `verified`, `not_configured`, `error`, or `unavailable`, and
for the lists also `stale` or `checking`. `code` names the reason, for example
`invalid_key`, `limit`, or `timeout`.

Google Safe Browsing is `not_configured` without a key, `connected` after Google has recognised
its test page, `error` when the settings or the answer are wrong, and `unavailable` when it can
work again by itself. Its answer adds the diagnosis, never the key or an address:

| Field | Meaning |
| --- | --- |
| `key_loaded` | Whether the server found a key |
| `api_version` | `v5` |
| `request_sent` | Whether the request left the server |
| `http_status`, `answer_ms` | Code and time of Google's answer, or `null` |
| `reason` | Google's own word for a refusal, for example `API_KEY_INVALID` |
| `last_success_at` | Time of the last real answer |
| `last_error` | `at`, `code`, `http_status`, `reason`, `latency_ms`, and `sent` of the last failure |

The codes are `invalid_key`, `permission_denied`, `api_disabled`, `limit`, `google_down`,
`unreachable`, `timeout`, `bad_request`, `unexpected_answer`, and `test_page_not_listed`.

## History

- `GET /api/v1/history?page&limit&scan_type&q&level&period&sort`
- `GET /api/v1/history/export?format=csv|json`
- `GET /api/v1/history/{id}`
- `DELETE /api/v1/history/{id}`, `DELETE /api/v1/history`
- `GET /api/v1/dashboard/statistics?period&utc_offset`: `utc_offset` is the time
  zone of the client in minutes, used for the seven days in `activity`

`level` is `low`, `elevated`, `high`, or `unknown`; `period` is `day`, `week`, or
`month`; `sort` is `newest`, `oldest`, `risk_high`, or `risk_low`.

## Own data

- `DELETE /api/v1/me`: deletes everything that belongs to the `X-Mailbox-Key`: history, lessons,
  sign-ins, and the mailbox with its results. `revoked` tells whether Google confirmed the end of
  the permission; it is `null` when no mailbox was connected

## Assistant, lessons, settings

- `POST /api/v1/assistant/chat` with `{"message", "language", "history"}`
- `POST /api/v1/assistant/diagnostics`: real requests to Gemini, with the result of
  every step and the reason of a failure; it uses a few hundred tokens
- `GET /api/v1/assistant/providers`, `GET /api/v1/assistant/models/ollama`
- `GET /api/v1/learning/lessons`
- `GET /api/v1/learning/progress`, `POST /api/v1/learning/progress`
- `GET /api/v1/settings`

`ai_generated` is `true` only when a language model wrote the answer.

## Gmail

Every request except the last three needs the header `X-Mailbox-Key`.

- `GET /api/v1/mail/status`: also names the settings missing on the server
- `POST /api/v1/mail/connect`: the address of Google's sign-in page
- `POST /api/v1/mail/confirm` with `{"code"}`: the code shown after the sign-in on a
  published server
- `POST /api/v1/mail/settings` with `{"auto_check", "interval_minutes", "ai_consent"}`
- `POST /api/v1/mail/check`, `POST /api/v1/mail/disconnect`
- `GET /api/v1/mail/findings`, `DELETE /api/v1/mail/findings`
- `DELETE /api/v1/mail/findings/{id}`, `POST /api/v1/mail/findings/{id}/explain`
- `POST /api/v1/mail/run`: checks all mailboxes that are due, for an external timer
- `GET /api/v1/mail/callback`: public, Google returns here after the sign-in
- `POST /api/v1/mail/push`: public, accepts only announcements signed by Google

## Errors

| Status | Meaning |
| --- | --- |
| 401 | The token is missing or wrong |
| 409 | Gmail has to be connected again |
| 413 | The body is larger than 1 MiB |
| 422 | Invalid input; an address error has a `code`, such as `PRIVATE_ADDRESS`; `invalid_value` when the database refuses a character |
| 429 | Too many requests |
| 503 | The AI provider failed, or a required part is not configured. With the code `database_unavailable` and `Retry-After`: the database does not answer; checks go on without it |
| 504 | The AI provider did not answer in time |
