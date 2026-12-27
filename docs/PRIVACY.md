# Privacy

## Without a server

The application has no account, no advertising, and no analytics. One function uses the
internet: the leak check of a password, and only after you press its button.

- Passwords are reviewed in memory. They are not stored, logged, or sent. The leak check
  sends the first 5 of 40 characters of a hash to Have I Been Pwned, which cannot tell
  the password from them. Only the number of checks is counted.
- The history is a file on the device. It keeps the site name or the sender domain,
  the signs, the score, and the time, but not the full address, the text of a
  message, or the content of a QR code.
- The process review on Windows, macOS, and Linux reads the names and paths of running
  programs, shows them, and stores nothing.
- Pictures with QR codes are read on the device. The camera is on only while the
  scanner looks for a code. The usage reports of the barcode library are removed
  from the Android application.
- Android backups do not include the data of the application. On an iPhone the token and the
  personal key stay out of backups, but the history is part of them.

## In a browser

The same application runs in the page. The checks, the passwords, and the pictures stay in the
browser until you connect a server.

- The history, the settings, and the token are in the storage of this browser profile. Everybody
  who uses the profile sees them, and they disappear with the data of the browser.
- The page comes from the server, so its owner and the hosting service see your IP address and when
  you open the page.
- Letters that the application does not have, for example Chinese ones or emoji, are fetched from
  `fonts.gstatic.com`. Google then sees the IP address and which set of letters was needed, not the
  text. Nothing else comes from other sites.

## With your own server

Everything the server keeps belongs to the personal key of the application, so people on one
server do not see each other's data. The owner of the server could.

The checked link, message, or QR content and the questions to the assistant are
sent to the address you entered. The server stores the same limited history as the
application. Passwords and the list of processes are never sent.

The server downloads lists of phishing sites and compares addresses itself. Its operator
decides about two outside services:

- Google Safe Browsing receives checked addresses and the links of checked messages, also of
  Gmail, when its key is set. A sign-in name, a port, and the part after `#` are not sent.
- Gemini or OpenAI receives the conversation when it is the selected provider. On the free
  plan of Gemini, Google may use this content to improve its products.

## Gmail

Nothing is read until you connect a mailbox on Google's page. The server can then read
messages, but not send, change, or delete them.

- Checked messages are not stored. Of a suspicious one the server keeps the sender, the
  subject, the domains of its links, and the signs of fraud.
- Gemini receives a shortened text of suspicious messages only after a separate consent.
  Links, codes, and numbers are removed first. Withdrawing the consent deletes the
  explanations.
- Disconnecting cancels the permission at Google and deletes the results. After 90 days
  without the application, the server does this by itself.

The access token is kept by the protected storage of the system.

## A server in the cloud

The data is then stored by the hosting services, see
[The server in the cloud](CLOUD_DEPLOYMENT.md#privacy): the database at Neon in the USA, and a log
of the requests with time, path, and IP address at Google for 30 days.

## Deleting

One check, or all of them, can be deleted in the application. Older checks are
deleted automatically when a period is chosen in Settings, and on the server after
`HISTORY_RETENTION_DAYS`. The results of the mail check can be deleted one by one or
together. **Delete my data** in the settings of the server removes everything of this person from
it, also the progress of the lessons, ends the access to Gmail, and disconnects the application.
Whoever loses the access to a server can no longer press it, so do it before.
