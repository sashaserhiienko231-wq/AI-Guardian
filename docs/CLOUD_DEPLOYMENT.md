# The server in the cloud

One server on the internet for all your devices and for the people you invite. It runs on
Google Cloud Run with a free PostgreSQL database at Neon. Your own computer can be off.

| Part | Where |
| --- | --- |
| Address | `https://ai-guardian-772808312253.us-central1.run.app` |
| Google Cloud | Project `ai-guardian-518913`, region `us-central1` |
| Database | Neon Free, PostgreSQL 18, region AWS US East 2 (Ohio) |

The address is no secret. Whoever opens it in a browser gets the
[browser version](INSTALLATION.md#browser), whose checks run in the browser. Without an own token
the server itself answers only `/health` and `/ready`.

[Connect a second laptop](#connect-a-second-laptop) ·
[Другий ноутбук українською](#другий-ноутбук) ·
[Publish a new version](#publish-a-new-version) · [Secrets](#secrets) · [Costs](#costs) ·
[Switch it off](#switch-it-off)

## How it works

```text
AI Guardian on Windows, macOS, Linux, Android, iPhone, or in a browser
  -> HTTPS, with the token and the random key of this person
  -> Cloud Run: at most one instance, asleep while nobody asks
       -> Secret Manager: six secrets, readable only by the account of the server
       -> Neon: history, lessons, encrypted permissions of Gmail
       -> Gemini, Google Safe Browsing, Gmail (read-only), DNS, lists of phishing sites
```

After a pause, the first answer takes about 20 seconds, because the server and the database have
to wake up. A check in the application waits for it and explains the reason after some seconds.

## Connect a second laptop

The owner of the server:

1. Run `scripts\cloud_people.ps1 -Invite olena`. The name is only for you. The script copies an
   invitation: one line with the address and a new token for this person.
2. Send the invitation privately, and `AI-Guardian-Windows.zip` in any way. The archive contains
   no keys.
3. For Gmail protection, add the Gmail address of the person under
   [Audience](https://console.cloud.google.com/auth/audience), **Test users**.

The person:

1. Extract the whole archive and open `ai_guardian.exe`. If SmartScreen warns about an unknown
   publisher, choose **More info**, then **Run anyway**: the program has no paid certificate.
2. On the overview, press **Connect a server**. Paste the invitation into the first field and
   press **Save and check**.
3. Press **Connect Gmail**, sign in with your own account, and enter the code of 6 digits that
   the last page shows.

The settings stay after a restart. The token is kept in the protected storage of Windows.

**Your own second laptop** can show the same history: also copy **Personal key** from
the settings of the first one. Whoever has this key sees your data, so never give it to
anybody else. Without it, the second laptop starts with an empty history of its own.

To shut somebody out, run `scripts\cloud_people.ps1 -Remove olena`. Their token stops working
at once; nobody else notices anything. When the connection breaks meanwhile, repeat the command:
it finishes the change.

Before that, let the person press **Delete my data** in the settings. Otherwise their data stays
on the server: the checks for a year, the mailbox for 90 days, and the progress of the lessons
for good. The script cannot delete it. The server keeps the data under the personal key of
the person and does not know whose name belongs to it.

## Другий ноутбук

1. Розпакуйте весь архів `AI-Guardian-Windows.zip` і відкрийте `ai_guardian.exe`. Якщо Windows
   попередить про невідомого видавця, натисніть «Докладніше», потім «Виконати в будь-якому разі».
2. На екрані «Огляд» натисніть «Підключити сервер». Вставте запрошення від власника сервера в
   перше поле та натисніть «Зберегти й перевірити». Перша відповідь може тривати до хвилини.
3. Натисніть «Підключити Gmail», увійдіть у власний обліковий запис і введіть 6 цифр з останньої
   сторінки. Якщо Google блокує доступ, попросіть власника сервера додати вашу адресу до
   тестових користувачів.

Запрошення діє як пароль: не пересилайте його іншим. «Особистий ключ» копіюйте лише між своїми
пристроями. Зі своїм запрошенням інша людина отримує окрему історію, прогрес і пошту.

## What works while a computer is off

| | Works |
| --- | --- |
| The server for all other devices | Yes, it does not need your computer |
| Mail checks on Android | Yes, when Android allows it, also with the application closed |
| Mail checks on Windows | While the application is open; it then catches up on what was missed |
| History, lessons, and connections | Stored in Neon, also after a restart of the server |
| Links, messages, QR codes, passwords, lessons on the device | Always, even without the internet |

Nothing runs on a timer in the cloud: a sleeping server costs nothing. The application asks for
a check when one is due, at the pause that each person chooses: 30 minutes or more here.

## Gmail

- Redirect address of the [OAuth client](https://console.cloud.google.com/auth/clients):
  `https://ai-guardian-772808312253.us-central1.run.app/api/v1/mail/callback`.
  The address of the server on your computer stays next to it, so both work.
- The registration is in the state **Testing**: only listed test users can sign in, at most 100,
  and Google ends every permission after 7 days. The application then asks to connect again.
- What has to be done before everybody could sign in: [Google sign-in for everybody](GOOGLE_PRODUCTION.md).

## Gemini and Google Safe Browsing

Both keys are secrets of the server, and everybody on the server shares their limits. The key of
Gemini belongs to a project without billing, so it can use only the free plan. Google may use
content of that plan to improve its products; leave explanations of mail off for other people.

## Publish a new version

```powershell
scripts\deploy_cloud_run.ps1
```

When something in `apps/mobile` has changed, run `bash scripts/build_web.sh` before: the server
hands out this browser version. The script stops when it is older than the sources.

The script needs a few minutes. It checks the sign-in and the project, runs the tests of the
server, builds the image in Cloud Build, publishes it, and checks `/health`, `/ready`, the browser
version, and that strangers are refused. When a test fails, nothing is published. When the new
version fails its check, the former one goes on working.

## Set it up from the beginning

1. Install the [Google Cloud CLI](https://docs.cloud.google.com/sdk/docs/install) and sign in:

   ```powershell
   winget install --id Google.CloudSDK --exact
   gcloud auth login
   ```

2. Create a project on [Neon](https://console.neon.tech) with the free plan in the region
   **AWS US East 2 (Ohio)**.
3. Run the preparation. It asks for the address of the database and for a new client secret:
   copy each of them, and the script takes it from the clipboard without showing it.

   ```powershell
   scripts\cloud_setup.ps1
   ```

4. Add the redirect address that the script prints to the OAuth client.
5. Run `scripts\deploy_cloud_run.ps1`, then `scripts\cloud_people.ps1 -Invite owner` for yourself.

The preparation can be repeated; what exists stays. For another project, add
`-Project PROJECT_ID` to every script.

It creates two accounts with few permissions: `ai-guardian-server` may only read the six
secrets, `ai-guardian-build` may only read the source, store images, and write its log. Neither
is an editor of the project.

## Secrets

| Secret | What it is | After a renewal |
| --- | --- | --- |
| `api-auth-token` | One token for each person | All invitations end; invite everybody again |
| `database-url` | Address of the database with its password | First **Reset password** in Neon |
| `gemini-api-key` | From `GEMINI_API_KEY` in `.env` | |
| `google-safe-browsing-api-key` | From `GOOGLE_SAFE_BROWSING_API_KEY` in `.env` | |
| `google-client-secret` | Secret of the OAuth client. The server on your computer uses the same one | Put the new one into `.env` too, then delete the old one in the OAuth client |
| `mail-token-key` | Encrypts the permissions of Gmail | Everybody connects Gmail again |

```powershell
scripts\cloud_setup.ps1 -Renew gemini-api-key
scripts\deploy_cloud_run.ps1
```

The server uses a fixed version of every secret, so a value that nobody has checked is never
started by accident. The deployment destroys the former version after its checks: Google counts
also a disabled one, and only six are free. No value is written to a file, a command line, the
screen, or the log.

## Costs

The expected amount is **0 USD**. Read on 27 December 2026:

| Part | Free every month | Above it |
| --- | --- | --- |
| [Cloud Run](https://cloud.google.com/run/pricing) | 2 million requests, 180,000 vCPU-seconds, 360,000 GiB-seconds, 1 GB of traffic | About 60 USD if the one instance never slept |
| [Artifact Registry](https://cloud.google.com/artifact-registry/pricing) | 0.5 GB; the last two images are kept | 0.10 USD per GB |
| [Secret Manager](https://cloud.google.com/secret-manager/pricing) | 6 versions, 10,000 reads | 0.06 USD per version |
| [Cloud Build](https://cloud.google.com/build/pricing) | 2,500 minutes | Charged by the minute |
| [Neon Free](https://neon.com/pricing) | 1 GB, 100 hours of computing units, 5 GB of traffic | Nothing: the database pauses until the next month |

- **Until 27 March 2027** the Google account is a [free trial](https://docs.cloud.google.com/free/docs/free-cloud-features):
  300 USD of credit pay for everything, and Google cannot charge the card.
- **After that** the server stops, unless you choose to upgrade the account. Google deletes the
  resources 30 days later. An upgraded account keeps the free amounts of the table, but use
  above them is charged. This is your decision; no script upgrades anything.
- A budget with a [spend cap](https://docs.cloud.google.com/billing/docs/how-to/budgets-spend-caps)
  pauses the server when its use in a month is worth 5 USD, counted without any discount. That is
  about the free amount. Google warns before, but does not stop it within seconds.
- The first visit of the browser version sends about 4 MB, later ones almost nothing. After 300 MB in
  one day the page asks to come back tomorrow, so strangers cannot use up the free gigabyte at once;
  a flood of visits over several days still could. `WEB_MEGABYTES_PER_DAY` changes the limit.
- Phones that check mail all day keep the database awake. With a check every 30 minutes, one
  person needs about 31 of the 100 hours, with 60 minutes about 15.

## Backup

Neon can return the database to any moment of the last 6 hours and keeps one manual snapshot.
For more, everybody can export their own history as CSV in the application.

## Privacy

- People on the server do not see each other's history, lessons, or mail. **The owner of the
  server could read all of it**, because the owner has the database and the keys. The application
  says so before Gmail is connected.
- The data is stored in the USA, by Neon and Google.
- Messages are not stored. Of a suspicious one the server keeps the sender, the subject, the
  domains of its links, and the signs of fraud.
- Google keeps a log of the requests for 30 days: the time, the path, and the IP address.
  Addresses with a search text or the code of a sign-in are left out.
- **Settings**, **Delete my data** removes everything of this person from the server and ends the
  access to Gmail.

## Switch it off

Everybody should disconnect Gmail or press **Delete my data** first, so that Google ends the
permissions.

- For a while: delete the service. The data stays in Neon, and the deployment brings it back.

  ```powershell
  gcloud run services delete ai-guardian --region us-central1 --project ai-guardian-518913
  ```

- For good: also delete the images, the bucket, and the secrets, and the project in the settings
  of Neon.

  ```powershell
  gcloud artifacts repositories delete ai-guardian --location us-central1 --project ai-guardian-518913
  gcloud storage rm --recursive gs://ai-guardian-518913-ai-guardian-source
  ```

  Delete the secrets in the [Secret Manager](https://console.cloud.google.com/security/secret-manager).
  Do not delete the whole Google project: the sign-in of Gmail for the server on your own
  computer belongs to it too.

## Problems

| What you see | Reason |
| --- | --- |
| The first answer takes long | The server was asleep |
| The server did not accept the token | It was removed or renewed; ask for a new invitation |
| The database of the server does not answer now | Neon wakes up or has a failure. If it lasts, look whether its free hours are used up |
| `redirect_uri_mismatch` at Google | The redirect address is missing in the OAuth client |
| Access blocked at Google | The Gmail address is not among the test users |
| Gmail asks to connect again every week | The state **Testing**, see above |
