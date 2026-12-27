# Connecting Gmail

AI Guardian reads new messages through your own server and warns about signs of
fraud. Google requires that the owner of the server registers it once. This takes
about 15 minutes and costs nothing.

> [!IMPORTANT]
> The registration belongs to the owner of the server. It does not connect anybody's
> mailbox: every person who uses the server signs in with their own Gmail and sees only
> their own results. See the [audit](MULTI_USER_AUDIT.md).

## What the permission allows

The only permission is `https://www.googleapis.com/auth/gmail.readonly`. The
server can read messages. It cannot send, delete, move, or mark them, it does not
open links, and it does not download attachments.

## 1. Google Cloud project

1. Open the [Google Cloud console](https://console.cloud.google.com) and create a
   project.
2. Under **APIs & Services**, then **Library**, enable **Gmail API**.
3. Open **Google Auth Platform**, choose **External**, and enter a name and your
   address.
4. Under **Data access**, add the scope `.../auth/gmail.readonly`.
5. Under **Audience**, leave the state **Testing** and add every Gmail address
   that will be connected as a test user.

## 2. OAuth client

1. Under **Clients**, create a client of the type **Web application**.
2. Add the authorized redirect address:
   - server on this computer: `http://127.0.0.1:8000/api/v1/mail/callback`
   - published server: `https://YOUR-SERVER/api/v1/mail/callback`

   Both can stand next to each other. A published server gets a client secret of its own.
3. Copy the client secret at once: Google shows it only when it is created. If it is
   lost, open the client, press the **i** button in a narrow window, and choose
   **Add secret**.

Google accepts plain HTTP only for the computer itself. To connect from a phone,
the server therefore needs a public HTTPS address, see [Hosting](HOSTING.md). With
a server at home, connect from the Windows application on the same computer.

## 3. Settings of the server

Write into `.env`, or into the secrets of the hosting service:

| Variable | Value |
| --- | --- |
| `GOOGLE_CLIENT_ID` | Client ID |
| `GOOGLE_CLIENT_SECRET` | Client secret. It never belongs into the application |
| `GOOGLE_REDIRECT_URI` | Exactly the redirect address from above |
| `MAIL_TOKEN_KEY` | The result of the command below |

```powershell
python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"
```

The key encrypts Google's permission in the database. After losing or changing it,
connect the mailbox again. Save the file; a restart is not needed.

## 4. Application

1. Enter the address and token of the server in the settings.
2. Open **Mail protection** and press **Connect Gmail**. Google opens in the
   browser. During testing it warns that the application is not verified; this is
   your own registration.
3. Return to the application. It shows the connected address. If the server is published,
   the last page shows a code of 6 digits: enter it in the application. This way a link sent
   by somebody else cannot connect your mailbox to their device.
4. Turn on **Check new messages automatically** and choose the pause. Allow
   notifications on Android.

**Disconnect** cancels the permission at Google, stops the checks, and deletes the results
on the server, for this mailbox only. Connecting another account on the same device does the
same with the previous one. The permission can also be removed in the
[Google account](https://myaccount.google.com/connections).

## Several people on one server

1. The server needs a public HTTPS address, see [Hosting](HOSTING.md). `127.0.0.1` on the
   device of a friend is the device of the friend.
2. Add the Gmail address of each person as a test user.
3. Give each person an own invitation, see
   [The server in the cloud](CLOUD_DEPLOYMENT.md#connect-a-second-laptop). Never send `.env`.
4. Each person connects their own mailbox and chooses their own pause.

The owner of the server has the database and `MAIL_TOKEN_KEY` and could therefore read the
connected mail. The application says so before the sign-in.

## How soon a message is checked

| Where | When |
| --- | --- |
| Server that runs all the time | At the chosen pause, 15 minutes or more |
| Server that sleeps between requests, as in the cloud | When an application asks for it, 30 minutes or more |
| Android application in the background | When Android allows it, not more often than every 15 minutes. Battery saving can delay it for hours |
| Windows application | While it is open |
| With Pub/Sub | Usually soon after arrival; the notification appears at the next check of the application |

There is no instant push notification: it would need Firebase, another Google
service.

## Limits set by Google

- In the state **Testing**, a permission ends
  [after 7 days](https://developers.google.com/identity/protocols/oauth2#expiration).
  The application then asks to connect again.
- For [personal use](https://developers.google.com/identity/protocols/oauth2/production-readiness/restricted-scope-verification)
  by a few people you know, Google asks for no verification. Press **Publish app**
  under **Audience**: the 7-day limit no longer applies, and Google shows a
  warning about an unverified application at the sign-in.
- `gmail.readonly` is a
  [restricted permission](https://developers.google.com/workspace/gmail/api/auth/scopes).
  A service for everybody needs a verification by Google and, because the mail
  passes through a server, a security assessment by an approved company every year:
  [Google sign-in for everybody](GOOGLE_PRODUCTION.md).
- The rules for Google data do not allow using mail to improve AI models. The free
  Gemini plan does use content this way. For yourself this is your decision, which
  is why Gemini is off for mail until you agree. For other people, use a paid
  Gemini plan.

## Optional: announcements through Pub/Sub

This needs a published HTTPS server.

1. Enable **Cloud Pub/Sub API** and create a topic, for example `gmail`.
2. Give `gmail-api-push@system.gserviceaccount.com` the role **Pub/Sub Publisher**
   on this topic.
3. Create a service account for the deliveries.
4. Create a **push** subscription with the address
   `https://YOUR-SERVER/api/v1/mail/push`, enable authentication, and choose that
   service account and an audience, for example the same address.
5. Set `GMAIL_PUBSUB_TOPIC` (`projects/PROJECT_ID/topics/gmail`),
   `GMAIL_PUSH_AUDIENCE`, and `GMAIL_PUSH_ACCOUNT` (the address of the service
   account).

The server renews the announcements before they end after 7 days and accepts only
deliveries signed by Google for this account.

## Problems

| Message | Reason |
| --- | --- |
| Gmail is not set up on the server | One of the four variables is empty; the application names it |
| `redirect_uri_mismatch` on Google's page | The addresses in Google and in `.env` differ |
| Access blocked, `access_denied` | The address is not among the test users |
| Gmail API is disabled | Enable it in the same project |
| Access has ended | 7 days of testing passed, or the permission was removed |
