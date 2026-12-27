# Hosting the server

The application works without a server. A server adds Gmail protection, Gemini answers, Google
Safe Browsing, and a shared history. This page compares services that cost nothing.

The server of this project runs on Google Cloud Run with a database at Neon. How it was set up,
how others connect to it, and how to update or remove it: [The server in the cloud](CLOUD_DEPLOYMENT.md).

Limits were read on the official pages on 26 and 27 December 2026. They change, so open the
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

Use the address of the **direct** connection, without "pooled". The server creates and updates the
tables at every start.

## Mail checks while the server sleeps

A sleeping server does nothing by itself, therefore `MAIL_BACKGROUND_CHECK` is `0` there. The
application asks for a check when one is due, at most every 30 minutes. That is enough for most
people.

An external timer could also check while every phone and computer is off: a job of **Cloud
Scheduler** that sends `POST /api/v1/mail/run` with the header `Authorization: Bearer <token>` once
an hour. It is not set up. Each run wakes the database, and a shorter pause uses up the 100 free
hours of Neon before the month ends; Neon then pauses the database and does not send a bill.

## Render without a card

1. Create a **Web Service** from the Git repository. Render finds the `Dockerfile`.
2. Choose the **Free** type and `/health` as the health check path.
3. Enter the variables of `cloudrun.yaml` as environment variables, with the real
   values instead of secret names. Leave `FORWARDED_ALLOW_IPS` out until the log
   shows the address of Render's proxy.
4. Use Neon as the database.
