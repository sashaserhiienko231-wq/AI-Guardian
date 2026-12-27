# Configuration

## Application

Everything is set in the application itself. Nothing is required.

| Setting | Meaning |
| --- | --- |
| Server address | HTTPS, or HTTP for this computer and the local network. An invitation (`aiguardian://…`) fills in the address and the token |
| Access token | A token from `API_AUTH_TOKEN`; kept in the protected storage of the system |
| Keep history | 30, 90, or 365 days, or until deleted. At most 1000 checks are kept |
| Your personal key | Tells people on one server apart. Copy it only to a second device of your own |
| Theme, language, animation | The system setting for reduced motion is always respected |

`--dart-define=API_BASE_URL=https://guardian.example.com` sets the initial server
address of a build. A token cannot be built in, because anyone could read it from
the application.

## Server

Copy `.env.example` to `.env` in the project root. The server finds this file from every
folder in which it is started, and its first lines name the file and the keys that it found,
never their values. `backend/.env` is an optional second file; its values win. Variables of the
process win over both files.

A change of the file works without a restart, from the next request of the application. Only
`DATABASE_URL`, `CORS_ORIGINS`, and `API_PRODUCTION` need one. `scripts\start_backend.ps1`
replaces a server that still runs, so the old one does not go on with old code.

| Variable | Default | Meaning |
| --- | --- | --- |
| `DATABASE_URL` | SQLite file | Address of the database. For PostgreSQL as the service shows it: `postgresql://…?sslmode=require` |
| `API_AUTH_TOKEN` | empty | When set, required for everything except the health checks. One token for all, or [one for each person](#one-token-for-each-person) |
| `API_PRODUCTION` | `false` | `true` refuses requests while the token is missing and hides `/docs` |
| `CORS_ORIGINS` | localhost | Web pages of other addresses that may call the API. The page of the server itself needs no entry |
| `WEB_MEGABYTES_PER_DAY` | 300 | Traffic of the [browser version](BUILD_GUIDE.md#web) in a day, about 70 first visits. Above it the page asks to come back tomorrow; the API goes on |
| `API_RATE_LIMIT_PER_MINUTE` | 120 | Requests of one client address, counted apart with and without the token |
| `FORWARDED_ALLOW_IPS` | `127.0.0.1` | Address of the reverse proxy; see [Security](SECURITY.md) |
| `TRUSTED_PROXY_IP` | empty | The same for Docker Compose |
| `HISTORY_RETENTION_DAYS` | 365 | 0 keeps the history forever |
| `AI_PROVIDER` | empty | `gemini`, `ollama`, `openai`, or `local`. Empty: Gemini when its key is set, otherwise the built-in guide |
| `GEMINI_API_KEY`, `GEMINI_MODEL` | empty, `gemini-helium` | [Key](https://aistudio.google.com/apikey) and model of Gemini |
| `AI_TIMEOUT_SECONDS` | 60 | Time limit of an answer |
| `AI_RATE_LIMIT_PER_MINUTE` | 20 | Questions of one client |
| `AI_MAX_OUTPUT_TOKENS` | 800 | Length limit of an answer |
| `OPENAI_API_KEY`, `OPENAI_MODEL` | empty, `gpt-4o-mini` | OpenAI |
| `OLLAMA_BASE_URL`, `OLLAMA_MODEL` | local, `llama3.2` | Ollama |
| `GEMINI_BACKUP_MODEL` | `gemini-3.5-flash-lite` | Answers when the main model is overloaded, needs more than 20 seconds, or has reached its limit. Empty: none |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `GOOGLE_REDIRECT_URI`, `MAIL_TOKEN_KEY` | empty | [Gmail protection](GMAIL_SETUP.md) |
| `MAIL_BACKGROUND_CHECK` | 1 | 0 when the server sleeps between requests. The shortest pause is then 30 minutes instead of 15 |
| `GMAIL_PUBSUB_TOPIC`, `GMAIL_PUSH_AUDIENCE`, `GMAIL_PUSH_ACCOUNT` | empty | Announcements of new mail |
| `GOOGLE_SAFE_BROWSING_API_KEY` | empty | Enables [Google Safe Browsing](#google-safe-browsing) |
| `BLOCKLIST_SOURCES` | empty | Published [lists of phishing sites](#lists-of-phishing-sites). Empty: all; names divided by commas; `none` |
| `BLOCKLIST_UPDATE_HOURS` | 6 | Pause between downloads; 0 switches them off |
| `PHISHING_BLOCKLIST_PATH` | bundled file | Your own list, one domain per line. The bundled one is empty |
| `ML_MODEL_PATH` | bundled model | Another trained model |

Create a token:

```powershell
python -c "import secrets; print(secrets.token_urlsafe(32))"
```

### One token for each person

`API_AUTH_TOKEN=olena:FIRST_TOKEN,taras:SECOND_TOKEN` lets two people in, and one of them can be shut
out later without the other. The names are only for you. Every token needs at least 32 characters.
Send it as an invitation, one line for the first field of the settings:

```text
aiguardian://guardian.example.com/#FIRST_TOKEN
```

It works only for servers with HTTPS. For the server in the cloud, `scripts\cloud_people.ps1` does
all of this. The token opens the server; whose data is whose is decided by the personal key.

## Protection sources

The overview of the application shows seven sources. A label comes from a real check, never
from a setting alone. Tap a source to see the reason, the last check, and what to do.

| Label | Meaning |
| --- | --- |
| Ready | The source was tried and works |
| Verified | Gemini generated an answer in the last 24 hours |
| Connected | The service accepts the connection. For Safe Browsing: Google has just recognised its own test page |
| Not configured | A key is missing; the application works without this source |
| Sign-in needed | Gmail has to be connected, or connected again |
| Connection error | The service refused, for example because of a wrong key |
| Temporarily unavailable | No connection, a timeout, or a used-up limit |

### Google Safe Browsing

Optional. Google's list of dangerous pages, free for non-commercial use. The server uses
[version 5](https://developers.google.com/safe-browsing/reference/rest/v5/urls/search) of the
interface.

1. Open the [Safe Browsing API](https://console.cloud.google.com/apis/library/safebrowsing.googleapis.com)
   in the Google Cloud console, choose a project, and press **Enable**.
2. Under **APIs & Services**, then **Credentials**, choose **Create credentials**, then
   **API key**.
3. Open the key. Under **API restrictions**, choose **Restrict key** and **Safe Browsing
   API**. Do not reuse the key of Gemini.
4. Paste it after `GOOGLE_SAFE_BROWSING_API_KEY=` in `.env` and save the file.
5. In the application, press the round arrow on the card **Google Safe Browsing**. The server
   asks Google about one of [its own test pages](https://testsafebrowsing.appspot.com) and
   about a harmless one. Only when Google names exactly the test page does the source become
   "Connected".

Every press ends with a message:

| Message | What to do |
| --- | --- |
| Google Safe Browsing is connected | Nothing |
| The API key is not configured | The line in `.env` is empty, misspelled, or begins with `#`, or the file was not saved |
| Google API authorization error | `API_KEY_INVALID`: copy the key again. Another code: allow the Safe Browsing API in the restrictions of the key |
| The Safe Browsing API is not enabled | Step 1, in the project to which the key belongs |
| The limit of requests is exceeded | Wait. The server asks nothing more for a minute |
| Google Safe Browsing is temporarily unavailable | The server cannot reach Google, or Google reports a failure |
| Google gave an unexpected answer | Update the server; if that does not help, report the code |

Tap the card to see the whole way to Google: the server, the key (only whether it was found),
the version, the request, the HTTP code and time of the answer, the last success, and the last
error. The button with the sliders shows the steps above.

The key stays on the server and appears in no log. A failed request never counts as "not
dangerous". "Not listed" never makes a site safe, because new pages are listed with a delay.

> Google works to provide the most accurate and up-to-date information about unsafe web
> resources. However, Google cannot guarantee that its information is comprehensive and
> error-free: some risky sites may not be identified, and some safe sites may be identified in
> error.

### Lists of phishing sites

The server downloads them itself, without a key:

| Name | Source | Terms |
| --- | --- | --- |
| `cert-polska` | [CERT Polska](https://cert.pl/en/posts/2020/03/malicious_domains/), the national response team | Free for every purpose |
| `phishing-army` | [Phishing Army](https://phishing.army), collected from PhishTank, OpenPhish, and others | Non-commercial use |

A download replaces the previous file only when it looks right: a plausible size, at least
1,000 domains, and at least 90 % valid lines. Duplicates are removed. Whole platforms such
as cloud storage or link shorteners are never blocked. If a source is unavailable, the last
file stays in use, and the server tries again after 10 minutes. After 48 hours without an
update the application calls the list outdated. The panel shows the sources, the number of
domains, and the time of the update.

## A phone in the same network

`scripts\start_backend.ps1` listens only on this computer. For a phone, set
`API_AUTH_TOKEN` and start the server on the network interface:

```powershell
cd backend
python -m uvicorn app.main:app --host 0.0.0.0 --port 8000
```

Enter `http://<address of the computer>:8000` in the application. HTTP is not
encrypted, so use it only in a network you trust. Outside of it, put the server
behind a reverse proxy with an HTTPS certificate, such as Caddy or nginx, or publish it
as described in [Hosting](HOSTING.md).

## What leaves the server

- `GOOGLE_SAFE_BROWSING_API_KEY` set: checked addresses and the links of checked messages go
  to Google, without a sign-in name, a port, and the part after `#`.
- Gemini or OpenAI: the question and the recent conversation go to Google or OpenAI.
  Google may use content of the free Gemini plan to improve its products.
- Gmail: messages are read from Google. A shortened text without links and numbers goes
  to Gemini only after a separate consent in the application.
- Lists of phishing sites are downloaded. The checked address is compared on the server.
- DNS: the name of the checked site goes to the DNS resolver of the server.
