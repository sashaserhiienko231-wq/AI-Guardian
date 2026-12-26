# Hosting the server

The application works without a server. A server adds Gmail protection, Gemini
answers, reputation checks, and a shared history. This page compares services
that cost nothing and shows how to publish the server on Google Cloud Run.

> [!IMPORTANT]
> Nothing has been published for you. The project contains the configuration
> only: no cloud project, database, or paid plan was created.

Limits were read on the official pages on 2026-12-26. They change, so open the
linked page before you decide.

## Comparison

| Service | Free every month | Card | Sleeps | Fits this server |
| --- | --- | --- | --- | --- |
| [Google Cloud Run](https://cloud.google.com/run/pricing) | 2 million requests, 180,000 vCPU-seconds, 360,000 GiB-seconds, 1 GB of traffic from North America | Required | Without requests | **Best choice**: Docker, HTTPS, secrets, spend cap |
| [Render](https://render.com/docs/free) | 750 hours of one service | Not required | After 15 minutes, wakes in up to a minute | Good without a card. Its own free database is deleted after 30 days, so use Neon |
| [Fly.io](https://fly.io/docs/about/pricing/) | 5 USD of usage | Required | Optional | Works, but there is no hard limit: above 5 USD the whole month is billed |
| [Railway](https://railway.com/pricing) | 1 USD of usage after a trial | Not for the trial | Optional | Too little for a month |
| Own computer | No limits | No | With the computer | `scripts\start_backend.ps1`; enough for Windows and a home network |

The figures of Fly.io and Railway come from an
[independent comparison](https://flaviocopes.com/hosting-free-tiers.md), the
others from the services themselves.

The database must live outside the server, because Cloud Run and Render lose
files with every restart. The server refuses to start there with SQLite.

| Database | Free | Note |
| --- | --- | --- |
| [Neon](https://neon.com/pricing) | 1 GB per project, 100 CU-hours a month | Sleeps after 5 minutes. **Best choice** |
| [Supabase](https://supabase.com/pricing) | 500 MB, 2 projects | Paused after a week without use |
| Cloud SQL | Nothing | Paid from the first hour, not needed here |

## What it costs

With one person or a family, the expected amount is **0 USD**: about 250 MB of the
512 MB of memory were used in a test, and the server started in 6 seconds.

| Part | Free | Expected use |
| --- | --- | --- |
| Cloud Run | 180,000 vCPU-seconds | One mail check every 15 minutes, 10 seconds each: 28,800 |
| [Artifact Registry](https://cloud.google.com/artifact-registry/pricing) | 0.5 GB | One image. Delete old ones |
| [Secret Manager](https://cloud.google.com/secret-manager/pricing) | 6 active versions, 10,000 reads | 5 secrets. Disable old versions |
| [Cloud Build](https://cloud.google.com/build/pricing) | 2,500 minutes | A few minutes per version |
| [Cloud Scheduler](https://cloud.google.com/scheduler/pricing) | 3 jobs | None or one |
| [Pub/Sub](https://cloud.google.com/pubsub/pricing) | 10 GiB | None, or a few megabytes |
| Neon | 100 CU-hours | 61 with a check every 15 minutes |

What could cost money:

- Outgoing traffic above 1 GB, or any region outside North America. Stay in
  `us-central1`; the free storage of Cloud Build also exists only in US regions.
- Many requests from strangers. `maxScale: "1"` limits the computing time.
- Gemini, only if billing is enabled for the project of its key. Create that key
  in [Google AI Studio](https://aistudio.google.com/apikey) in a project of its
  own without billing.

## Limit the costs first

1. Open **Billing**, then **Budgets & alerts**, then **Create budget**.
2. Choose the project and an amount of 1 USD, with alerts at 50, 90, and 100 %.
3. Where the type **spend cap** is offered, choose it. It pauses Cloud Run when
   the amount is reached. An alerts-only budget sends letters but
   [stops nothing](https://docs.cloud.google.com/billing/docs/how-to/budgets).

## Publish on Cloud Run

You need a Google account with a card, a new Google Cloud project, and the
[gcloud command](https://docs.cloud.google.com/sdk/docs/install). Docker is not
needed. Run every command in the project folder and replace `PROJECT_ID`.

### 1. Database

1. Create a project on [Neon](https://neon.com) in a US region.
2. Copy the connection string of the **direct** connection, without "pooled". It
   starts with `postgresql://` and ends with `sslmode=require`.

The tables are created and updated by the server at every start.

### 2. Services and permissions

```powershell
gcloud config set project PROJECT_ID
gcloud services enable run.googleapis.com artifactregistry.googleapis.com cloudbuild.googleapis.com secretmanager.googleapis.com
gcloud artifacts repositories create ai-guardian --repository-format=docker --location=us-central1
gcloud iam service-accounts create ai-guardian-server
```

### 3. Secrets

Create them in the console under **Secret Manager**, so that they do not stay in
the history of the terminal. Paste each value without a line break at the end.

| Secret | Value |
| --- | --- |
| `api-auth-token` | At least 32 random characters, see [Configuration](CONFIGURATION.md) |
| `database-url` | The address from Neon |
| `gemini-api-key` | Your Gemini key |
| `google-client-secret` | From [Gmail setup](GMAIL_SETUP.md) |
| `mail-token-key` | From [Gmail setup](GMAIL_SETUP.md) |

Let the server read each of them:

```powershell
foreach ($name in 'api-auth-token','database-url','gemini-api-key','google-client-secret','mail-token-key') { gcloud secrets add-iam-policy-binding $name --member=serviceAccount:ai-guardian-server@PROJECT_ID.iam.gserviceaccount.com --role=roles/secretmanager.secretAccessor }
```

Without Gmail or Gemini, leave the secret out and remove its lines from
`cloudrun.yaml`.

### 4. Server

Replace `PROJECT_ID`, `REGION` (`us-central1`), `CLIENT_ID`, and `SERVICE_URL` in
`cloudrun.yaml`. The address is known in advance:
`https://ai-guardian-PROJECT_NUMBER.us-central1.run.app`.

```powershell
gcloud builds submit --tag us-central1-docker.pkg.dev/PROJECT_ID/ai-guardian/server:3.0.0
gcloud run services replace cloudrun.yaml --region us-central1
gcloud run services add-iam-policy-binding ai-guardian --region us-central1 --member=allUsers --role=roles/run.invoker
```

The last command lets the application reach the server. Its data stays closed:
everything except the health checks needs `API_AUTH_TOKEN`. `.gcloudignore` sends
only the server to Google, never `.env`.

### 5. Check

1. Open `SERVICE_URL/ready`. The database must be `ready`.
2. Cloud Run loses files with every restart, so the lists of phishing sites are downloaded
   again after each start. To avoid it, set `BLOCKLIST_SOURCES` to `none`.
3. Enter the address and the token in the settings of the application and press
   **Check the connection**, then **Check the Gemini API connection**.
4. Look at the log of the service. Its access lines must show your own address.
   With `169.254.…` instead, all requests without a token share one limit. This
   is safe but strict; put the address from the log into `FORWARDED_ALLOW_IPS`.
   This could not be tried without a published server.

## Mail checks while the server sleeps

A sleeping server does nothing by itself, therefore `MAIL_BACKGROUND_CHECK` is
`0`. The application asks for a check when one is due, at most every 15 minutes.
That is enough for most people.

To check also while the phone is off, add one hourly job in **Cloud Scheduler**:

- `POST SERVICE_URL/api/v1/mail/run`
- Header `Authorization: Bearer <API_AUTH_TOKEN>`; members of the cloud project
  can see it

A shorter pause keeps Neon awake and uses up its 100 free hours before the month
ends. Neon then pauses the database; it does not send a bill.

## Privacy of the logs

The server removes everything after `?` from its own access log. Cloud Run keeps
a second log with full addresses, including the code of the Google sign-in. That
code works once and is useless without the client secret. To leave it out, open
**Logs Router**, edit the `_Default` sink, and add this exclusion:

```text
resource.type="cloud_run_revision" AND httpRequest.requestUrl:"/api/v1/mail/callback"
```

## Render without a card

1. Put the project into a private Git repository and create a **Web Service** from
   it. Render finds the `Dockerfile`.
2. Choose the **Free** type and `/health` as the health check path.
3. Enter the variables of `cloudrun.yaml` as environment variables, with the real
   values instead of secret names. Leave `FORWARDED_ALLOW_IPS` out until the log
   shows the address of Render's proxy.
4. Use Neon as the database.

## Remove everything

`gcloud projects delete PROJECT_ID` ends all services and costs of the project.
Delete the Neon project separately. Disconnect Gmail in the application first, so
that Google cancels its permission.
