# Database Schema

The server creates and migrates the schema with Alembic when it starts, on SQLite and
on PostgreSQL. An existing database keeps its data.

## scan_history

| Column | Content |
| --- | --- |
| `id` | UUID text, primary key |
| `scan_type` | `url`, `email`, or `qr` |
| `risk_score` | 0 to 100 |
| `risk_category` | `Safe`, `Low`, `Medium`, `High`, `Critical`, or `UNKNOWN` |
| `indicators` | JSON list of codes and titles |
| `summary` | Short text without the checked content |
| `target` | Site name or sender domain; never a path, a query, or a message |
| `owner` | SHA-256 of the random key of the person; empty in rows of older versions, which nobody sees |
| `created_at` | UTC timestamp |

Rows older than `HISTORY_RETENTION_DAYS` are deleted.

## learning_progress

| Column | Content |
| --- | --- |
| `id` | SHA-256 of the random key of the person |
| `completed_lessons` | JSON list of lesson identifiers |
| `quiz_results` | JSON list of results |
| `updated_at` | UTC timestamp |

## mail_accounts

| Column | Content |
| --- | --- |
| `id` | UUID text, primary key |
| `mailbox` | SHA-256 of the random key of the person |
| `email` | Address of the connected mailbox |
| `refresh_token` | Google's permission, encrypted with `MAIL_TOKEN_KEY` |
| `history_id` | Place in Gmail up to which messages were checked |
| `auto_check`, `interval_minutes`, `ai_consent` | Choices of the person |
| `checked_count`, `last_check_at`, `last_error` | State of the checks |
| `connected_at`, `seen_at`, `watch_expires_at` | UTC timestamps |

A mailbox that no application asked about for 90 days is disconnected.

## mail_findings

Only suspicious messages, never their text.

| Column | Content |
| --- | --- |
| `id`, `account_id`, `message_id` | Identifiers |
| `sender`, `subject` | At most 320 and 200 characters |
| `links` | JSON list of domains |
| `risk_score`, `risk_category`, `indicators` | Result of the rules |
| `ai_report` | Explanation by Gemini, only with the consent |
| `received_at`, `created_at` | UTC timestamps |

## mail_sign_ins

Unfinished sign-ins: a hash of the state, the mailbox, and the encrypted verifier. Each
works once and for a few minutes. On a published server also the address, the encrypted
permission, a hash of the code, and the number of attempts, until the code is entered.
