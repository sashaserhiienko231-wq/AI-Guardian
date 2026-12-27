# Audit: Gmail for several people

Version 3.0.0, 26 and 27 December 2026. The question: can several people use Gmail protection
independently, and does a copy of the application carry anything of its author?

## Result in short

| Requirement | State |
| --- | --- |
| Everybody connects their own Gmail | Yes. The first screen offers it; nobody is connected in advance |
| Nobody uses the mailbox of the author | Yes. Without an own sign-in the server answers "not connected" |
| Permissions stored apart and encrypted | Yes, one encrypted row for each person |
| Everybody sees only their own mail, checks, and lessons | Yes, after the corrections below |
| Own interval of 15, 30, 60, or 180 minutes | Yes, checked with the real timer of the server |
| Disconnecting revokes the permission and stops the checks | Yes, for this person only |
| Releases without personal data and keys | Yes, every file of both releases was searched |
| Two different real Google accounts | **Not done yet.** It needs a second person who signs in at Google |

## How people are told apart

The application creates a random key of 256 bits at the first start and keeps it in the
protected storage of the system (DPAPI, Android Keystore). It is sent with every request.
The server stores only its SHA-256 and marks every row with it: checks, lessons, sign-ins,
mailboxes. A token opens the server; it never shows whose data is whose. In the cloud everybody
gets an own token, which can be taken back without disturbing the others.

A person can copy their key to a second own device in Settings. Whoever has the key sees the
data, so it must not be given to others.

## Found and corrected

| Problem | Correction |
| --- | --- |
| The history, statistics, and export were shared by everybody on a server | Every row has an owner; a request without a key is refused |
| The progress of learning was one row for the whole server | One row for each person |
| After connecting another Google account on the same device, the first permission stayed valid at Google | The first account is disconnected and revoked, its results and consent are deleted |
| A sign-in link sent to somebody else would have connected **their** mailbox to the device of the sender | On a published server Google's page ends with a code of 6 digits that has to be entered in the application that started the sign-in. Five attempts |
| An unexpected failure in one mailbox stopped the automatic check of the others | Every mailbox is checked on its own |
| Disconnecting during a running check could leave its results | The results are dropped |

Checks saved by an older version have no owner. Nobody sees them any more, and they are
deleted after `HISTORY_RETENTION_DAYS`. The history inside the application is not affected.

## How it was tested

1. **Automatic tests** in `backend/tests/test_isolation.py`, with two people.
2. **A separately running server** with its own database, reached over HTTP, on
   26 December 2026. Only the addresses of Google led to a stand-in with two mailboxes,
   which wrote down whose mail was read. 24 of 24 checks passed, among them:
   - 50 checks of both people at the same time, then a search for any trace of the other
     person in the history, export, statistics, letters, and lessons
   - reading, explaining, and deleting foreign entries by their identifiers: refused
   - the timer reads only the mailbox that is due, for 15 and for 180 minutes, and never one
     whose automatic check is off
   - after one person disconnected, only that permission was revoked and only the other
     mailbox was still read
   - no permission, key, or text of a letter is readable in the database or in the log
3. **One real mailbox** is connected to the server of the author. It was not used for
   anybody else.
4. **The published server in the cloud**, with its real database, on 27 December 2026: two
   invented people with own tokens, and two separate copies of the Windows release with empty
   data. Nobody saw the history, the export, or the lessons of the other, and foreign entries
   were not found. After one person was shut out, that token was refused and the other one went on
   working. A copy saw the history of the other only after the personal key had been carried over.
   See the [test report](TEST_REPORT.md).

The stand-in proves the separation inside AI Guardian. It does not prove the behaviour of
Google. That Google gives every account its own permission for the same client is
[documented](https://developers.google.com/identity/protocols/oauth2/web-server), but the
sign-in of a second real account has not been tried.

## The address 127.0.0.1

`127.0.0.1:8000` always means the device itself. In the application of a friend it is the
computer of the friend, where no server runs. For this reason:

- no server address is built into the releases
- everything except Gmail, Gemini, DNS, and the lists works without a server
- for these functions a friend needs a server that is reachable over HTTPS, or an own one, see
  [Start here](START_HERE.md)

Such a server has been running since 27 December 2026: [The server in the cloud](CLOUD_DEPLOYMENT.md).

## What a friend needs

1. The file `AI-Guardian-Windows.zip` or `AI-Guardian-Android.apk`.
2. An invitation: one line with the address of the server and a token for this friend only.
   `scripts\cloud_people.ps1 -Invite NAME` creates it. Send it privately. Never send `.env`, a
   database, or the personal key from Settings.
3. While the Google project is in the state **Testing**: the Gmail address of the friend
   among its test users. Google ends such a permission after 7 days, and the friend signs in
   again.
4. In the application: **Connect a server** on the overview, paste the invitation, **Save and
   check**; then **Connect Gmail** and the code from the last page.

## Limits

- The owner of a server has its database and the key `MAIL_TOKEN_KEY`, and could read the
  mail of the people connected to it. The application says so before the sign-in. Use a
  server only if you trust its owner.
- The limits for Gemini and Safe Browsing are shared by everybody on a server.
- Offering `gmail.readonly` to the public needs a verification by Google and a yearly
  security assessment, see [Gmail setup](GMAIL_SETUP.md).
- The free plan of Gemini may use content to improve products of Google. Leave explanations
  of mail by Gemini off for other people, or use a paid plan.
