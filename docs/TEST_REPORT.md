# Test Report

Version 3.0.0, 27 December 2026. Windows 11 Pro (build 26300), Flutter 3.41.5,
Python 3.12.

## Automatic checks

| Check | Result |
| --- | --- |
| Server tests with SQLite and the newest libraries a new installation gets | 562 passed |
| Questions to the real Google Safe Browsing | 14 passed. Without a key, as on GitHub, they are skipped |
| Server tests with PostgreSQL 18, on GitHub | 561 passed. The test of a script for Windows is skipped there |
| `flutter analyze` | No issues |
| Application tests | 492 passed. More than 80 of them draw every page and state with the real fonts |
| Text contrast of both themes on every surface | At least 4.5 : 1 |
| Two people on a separately running server | 24 of 24 checks, see the [audit](MULTI_USER_AUDIT.md) |
| Integration test in the real Windows application with a running server | 8 passed |
| Update of a database with data by the last migration, on SQLite and PostgreSQL | The data stayed |
| Markdown lint | 0 issues |
| `pip-audit` for the 48 packages a new installation gets | No known vulnerabilities |
| Search for the real keys, addresses, and permissions of the author in the source and in both releases | Nothing found |

The automatic tests of Gemini, the sign-in at Google, and Gmail use prepared answers in the
format of the official documentation. The real services were tried separately, see below.

Repeated on 27 December with the final code: the tests of the server and of the application,
`flutter analyze`, the integration test, both builds, and the search for private values. The
other rows are from the day before.

## Builds

| File | Result |
| --- | --- |
| `build/AI-Guardian-Windows.zip` | Built with `scripts/build_windows.ps1`, 17,232,185 bytes |
| `build/AI-Guardian-Android.apk` | Built with `scripts/build_android.ps1`, 83,955,755 bytes |

SHA-256:

```text
907dc87ad2ee34540a7694256a79cb80d8951d7deaaf8745af5d29b6d4e3f516  AI-Guardian-Windows.zip
11f2e03cb1241e6cc222b725d9ac4eeae4895f57f8c22d704e386ae0794e26a0  AI-Guardian-Android.apk
```

The APK has the debug certificate and must not be published. The Windows files are not
signed.

Every file inside both releases was searched for the values of `.env`, the client of Google,
the connected address, the encrypted permission, stored senders and subjects, the names of
user folders, and the usual patterns of keys. Neither contains any of them, a database, or a
server address.

## The server in the cloud

The published server `https://ai-guardian-772808312253.us-central1.run.app`, checked over the
internet on 27 December 2026. Nothing in this section is a stand-in. The table is about version
`3.0.0-d546530`. What was repeated with the corrected one, `3.0.0-a517c16`, is said below.

| Check | Result |
| --- | --- |
| Start on Cloud Run | `/health` and `/ready` answer 200, valid certificate. `http://` leads to `https://` |
| From another network | Asked from a computer of Google: `/health` 200, `/ready` 200, `/session` without a token 401 |
| Strangers | 33 routes answer 401 without a token and with a wrong one. A forged message of Google gets 404, a forged return from the sign-in 400. No description of the interface |
| Limits | Of 150 quick requests of a stranger 83 were refused with 429, although each named another address in `X-Forwarded-For`. People with a token noticed nothing. A body of 2 MB: 413, also without a declared length |
| PostgreSQL at Neon | Version 18, connection encrypted, tables created by the migrations |
| Google Safe Browsing | Connected. Google's test page: `unsafe`, risk 100 of 100; a harmless page: `clean` |
| Gemini | Answered in Ukrainian and remembered a word from the question before. One answer took 22 seconds |
| DNS and lists of phishing sites | Ready, 147,335 domains |
| Two people with own tokens and keys | Separate history, lessons, and export; foreign entries: 404. Each gets an own sign-in at Google, which asks only for `gmail.readonly` |
| Restart | The history and the lessons were still there after three new versions had started |
| Shutting a person out | Their token was refused at once, the tokens of the others went on working |
| Redirect address | The real sign-in page of Google accepts it and refuses another one |
| Client secret | Google accepts it: a request with an invented sign-in code was refused only because of the code |
| Log of Google | 1,164 entries searched for 25 values: no secret, token, personal key, checked address, or sign-in code |
| Memory | About 330 of 512 MB |
| First answer after a pause | 18.6 seconds after 17 minutes without a request, because the server and the database had been asleep. The next answers: 0.25 to 0.35 seconds |

The released Windows program, two separate copies with empty data, as on two new laptops:

- nothing has to be installed: started without Java and without any tools in the path, the program
  loaded only libraries of Windows and of its own archive
- a whole message with an invitation, pasted into the middle of the old address: the program found
  the address and hid the token. While the server was waking up, it explained the wait. The token was
  an invented one, and the program said that the server refused it
- connected by a pasted invitation and by one typed by hand; the connection was still there after
  a new start; 6 of 7 sources worked, the seventh was Gmail, which nobody had connected
- one copy checked Google's test page: critical risk, reported by Google Safe Browsing. The history
  of the other copy stayed empty until the personal key had been carried over
- the real Gemini answered a question in Ukrainian
- **Delete my data**: the program said that the data is deleted and disconnected itself; the other
  copy with the same personal key had an empty history afterwards

The Android program on a virtual phone with Android 16, the build of the same day before the last
corrections:

- a pasted invitation was divided into the address and the token. The token was an invented one:
  the server refused it over HTTPS, and the program said exactly that
- with the access of a test person 6 of 7 sources worked, the seventh was Gmail. Critical risk for
  Google's test page and for a forged message, high risk for a forged address of PayPal
- a lesson with its test was stored, the history came from the server, and Gemini answered in
  Ukrainian after 24 seconds
- connected again within 3 seconds after a restart
- without the internet the rules of the phone still warned of the forged address, and the result
  said that the server had taken no part. After that the next check used the server again
- **Delete my data** left no row in the tables of the server

For this run the program had an invented token, and a small program on the test computer exchanged
it for the real one on the way to the server.

The start without an installation and the two copies used builds of the same day from before the
last small change of the address field and its messages. Repeated with a later one: the start,
the pasted message, the refused token, and the explained wait.

A failure of the database, tried with a separate copy of the published server in the cloud. The
copy had a PostgreSQL 18 of its own, which was stopped and started:

| Moment | Result |
| --- | --- |
| The server starts, the database is away | Started. Links were checked, also by Google Safe Browsing. Everything that needs the database answered 503 `database_unavailable` within 0.4 seconds |
| The database appears | Found by the server itself, tables created |
| The database fails during the work | Links and questions to Gemini were answered as before, the rest said again that the database is away. Deleting did not pretend to have worked |
| The database is back | The server went on by itself. The history and the lesson from before the failure were still there |
| Log of the copy | No token and no key |

All data of these checks was deleted afterwards; the tables of the server were empty.

These checks found mistakes, which are corrected:

- an invitation typed by hand lost the end of its token
- an invitation pasted beside the old address, or copied together with other words of a message,
  was not recognised or gave a wrong token
- the settings called a server unavailable that had only refused the token
- in some consoles the script put an invisible mark in front of a stored secret

The run on Android, the failure of the database, and a review of the code for the cloud found more
of them. They are corrected in version `3.0.0-a517c16`. Each correction has a test and was tried
again for real on 27 December:

| Mistake | Now |
| --- | --- |
| The connection broke while `cloud_people.ps1` shut somebody out: the server still accepted this person, but the next call said that there is no such person | On the published server: the same command finished the interrupted change. Before it the test person got 200, after it 401 |
| When the connection was lost, the overview and the labels of the link page showed the sources as working for up to 30 minutes | In the Windows release with a server that was stopped and started: the labels changed with the next check, in both directions |
| A new empty database that appeared after the start of the server gave HTTP 500 for some seconds | In a separate copy in the cloud: 503 until the tables existed, and everything answered 4 seconds after the start of the database. No request got HTTP 500 |
| When the tables could not be created, `/ready` said that the database is ready, and the log was silent | In a second copy, whose database did not allow it: `/ready` never said ready, links were still checked, and the log named the reason |
| A check of the mailbox with explanations could last longer than Cloud Run allowed and lose its result | Four invented messages and the real Gemini on this computer: the results were stored after 0.4 seconds, three explanations followed until second 81. Cloud Run now allows 180 seconds |
| The instructions did not say that the data of a person who was shut out stays | They and the script say so |

The published server was asked again after this update: `/health` and `/ready` 200, valid
certificate, 401 without a token. A test person checked an address, found it in the history, and
deleted it. The log of the last 40 minutes, 1,255 entries, contained no secret, token, or password.

After that the author connected the own program and the own Gmail to the published server: pasted
the invitation, gave the permission to read at Google, and entered the code of the browser. The
first check read 25 messages and called two of them dangerous:

- a message of Google Classroom got 70 of 100. This was a false alarm: a downloaded list names
  `notifications.googleapis.com`, through which Google leads the links of its own notifications.
  Corrected in version `3.0.0-ac934a3`: exactly this one of 276,736 entries is left out now. An
  invented message with such a link got 70 before and 0 after it. The real message was not checked
  again, because the server reads every message only once
- the other message had failed the check of its sender and showed the address of another site

The mailbox was still connected after three new versions of the server had started. Two minutes
after the hour had passed, the open application asked for the next check by itself: the server read
three new messages without an error and found no sign of fraud. The permission of Google and the
personal key stand nowhere in the log, and the address only in Google's own record of what the
owner of the project did.

The same evening showed that the links of a pasted message were not compared with the lists of
phishing sites or with Google: six invented messages with listed pages got no such sign. The link
scanner did not look behind a redirect: listed pages got only 22 of 100 there. Corrected in the
versions `3.0.0-a94133d` and `3.0.0-0eb6262` and tried on the published server with real requests,
of which nothing was stored:

| Checked text | Result |
| --- | --- |
| A message with one of 20 listed pages | Named in 20 of 20, at least 94 of 100 |
| The same with an unusual port, or behind a redirect | Named in 20 of 20 each |
| The text of a QR code with one of these pages | Named in 20 of 20, at least 70 of 100 |
| A message with Google's own test page | Google Safe Browsing called it dangerous, 97 of 100 |
| Two harmless messages, one with the address of Google's notifications | No such sign, 12 of 100 |
| A message with 500 harmless links | Answered after 1.6 seconds |
| The scanner: a link such as `google.com/url?q=...` to one of the 20 pages, also in a QR code | Named in 20 of 20 each, at least 92 of 100 |
| The scanner: the same link to Google's own test page | Google Safe Browsing called it dangerous, 100 of 100 |
| The scanner: the same link to a harmless page | Only the redirect is named, 22 of 100 |

## Speed and size of the new design

Measured on 26 December with the build of that day, on the same computer and with the same data
as before the new design. Windows: the release with a server
and 90 checks. Android: the release on an emulator with Android 16.

| Measurement | Before | After |
| --- | --- | --- |
| Windows archive | 16,359,343 bytes | 17,216,503 bytes |
| Android package | 82,841,519 bytes | 83,857,451 bytes |
| Windows: window visible after the start | 0.41 to 0.74 s | 0.42 to 0.74 s |
| Windows: memory after the start | 165 MB | 171 to 195 MB |
| Android: cold start, median of six | 1.71 s | 1.54 s |
| Android: memory after the start | 99 MB | 102 MB |

Frames of the new design on Windows, measured in a profile build with 1,000 saved checks, while
every page was opened and scrolled from one end to the other:

- 1,266 frames, 9 of them (0.7 %) took longer than one step of a 60 Hz screen
- half of the frames of a page were built in 0.2 to 2.2 ms and drawn in 0.9 to 2.3 ms
- the longest build of a page took 26 ms (learning center)

The archives grew by the fonts and the icons inside of the application. The Android package
keeps only the used icons.

## Protection sources with the real services

| Source | Checked on 26 December 2026 | Result |
| --- | --- | --- |
| Rules on the device | Self-test with a known official and an imitated address | Ready, version 2026.12 |
| Server | `/session` and `/protection` asked by the application; stopped server | Connected; "Temporarily unavailable" without the server |
| Gemini API | Five different questions with the real key | Five different generated answers in 48 seconds, then "Verified". Google refused the main model with "too many requests" (HTTP 429), and the second model `gemini-3.5-flash-lite` answered |
| Gemini API | An invented key | Google refused it; "Connection error" |
| Gmail | The connected mailbox after the update of the database | Still connected. The server itself started the checks every 15 minutes, without an error. A new person on the same server sees "Sign-in required" |
| DNS | Existing and invented names | Existing ones resolved, invented ones not |
| Google Safe Browsing | The real key, on 27 December | "Connected": Google recognised its own test page, see the next section |
| Lists of phishing sites | Real download, twice | 147,675 domains from CERT Polska and Phishing Army in 5 seconds. A listed address got 70 of 100; four well-known sites were not affected |

Damaged downloads, unavailable sources of the lists, and all other errors of Google were
tested with prepared answers only.

## Google Safe Browsing with the real key

Running servers with their own settings files sent these requests on 26 and 27 December 2026 through
version 5 of the API. The page of the tests was never opened: only Google was asked about it.

| Case | Answer |
| --- | --- |
| Harmless page `https://www.google.com/` | HTTP 200, `clean`, risk 0 of 100 |
| Test page of Google `http://testsafebrowsing.appspot.com/s/phishing.html` | HTTP 200, `unsafe`, risk 100 of 100 |
| Start page `https://testsafebrowsing.appspot.com/` | HTTP 200, `clean`. Google lists single pages of this site and not its table of contents |
| Broken address `http://site.com:99999999/` | HTTP 422, `INVALID_PORT`. Nothing was sent to Google |
| Empty address | HTTP 422. Nothing was sent to Google |
| Wrong key | Google: HTTP 400, `API_KEY_INVALID`. The source shows an error, and an address is `unavailable` |
| No key | `not_configured`. Nothing was sent to Google |
| Google cannot be reached | `unavailable` after 5.5 seconds with one repetition |
| Google does not answer in time | `unavailable` after 5.5 seconds |
| A key written into `.env` while the server runs | The next press of "Check again" leads from "not configured" to "connected" |

Without an answer of Google an address was never called clean. Neither the key nor a checked
address appeared in the log of the server. A used-up limit (HTTP 429) was not provoked at
Google; it was tested with a prepared answer only.

## Other real services

| Service | Result |
| --- | --- |
| Have I Been Pwned | `password123` was found 2,266,677 times, `Google2024!` 451 times. An invented phrase was not found |
| Gmail | A real mailbox was connected read-only from the Windows application. The first checks showed false alarms on confirmed mail; the rules were corrected with tests and the same messages have no signs any more. After an interruption on 27 December the server read the 4 messages of that time by itself |

## Checked by hand in the release builds

Google Safe Browsing on 27 December, in the builds above and with a running server:

- Windows and Android 16 (emulator): "Check again" without a key, with a wrong key, and with the
  real key, each written into `.env` while the server was running. Every press showed its result:
  "The API key is not configured", "Google API authorization error · HTTP 400 · API_KEY_INVALID",
  and "Google Safe Browsing is connected"
- Windows: the connection of the server to Google was cut. The card said "Temporarily
  unavailable", a second press during the check sent nothing, and the next press after the
  repair said "connected"
- Windows and Android: a check of Google's test page gave a critical risk, 100 of 100, with the
  sign "Reported by Google Safe Browsing"
- Windows and Android: the address of the server, the history, and the state were still there
  after a new start. On Android the build was installed over the previous one
- Android: the card and its message in both themes
- Windows with the server and the settings of the author: 7 of 7 sources work

Windows, the build of 26 December with the new design, started from the unpacked archive:

- as a new person with empty data: the first start invites to check something and to connect
  an own Gmail; no address, server, or history is present
- with a server and saved checks: all pages in both themes, a check of an imitated address, a
  weak password, the list of the running programs, and one answer of the real Gemini (3 seconds)
- all pages in windows of 1366 x 768, 1600 x 900, and 1920 x 1080 (one of the builds before)

Android 16 (emulator), the build of 26 December with the new design:

- installed over the previous build: the history, the finished lesson, and the settings stayed
- all pages in both themes on 1080 x 2400, with a server and a check of an imitated address
- all pages on a screen 360 px wide with a text size of 130 %
- on one of the builds before: the picture of the camera, the notifications, a whole lesson with
  its test, an answer of the real Gemini, and the phone on its side

Builds of version 3.0.0 with the previous design were checked in more detail:

- Windows: the panel of the protection sources with a working server, with wrong keys, and
  without a server; when the server disappears, a repeated check takes back every earlier
  "Ready"; the details of Google Safe Browsing and of the lists
- Android: update over 2.1 with the history, leaked passwords, a server with a token, a repeated
  check without internet, the whole way of Gmail with prepared answers of Google, and a
  notification while the application was closed

Server in the configuration of Google Cloud Run, started on this computer, before the lists
were added: 5.9 seconds to start, 212 MB of memory. With the lists the server on Windows uses
about 246 MB.

## Not tested

- The sign-in of a second real Google account. The separation of two people was tested with a
  stand-in for Google
- A used-up limit at Google Safe Browsing with the real service
- Disconnecting a real mailbox
- A second real laptop. Two separate copies of the program on one computer were used instead
- A valid token sent straight from an Android phone to the cloud, without the program in between
- A failure of Neon itself. The database of the test was one beside the server
- Announcements of Gmail through Pub/Sub
- Docker: not installed on this computer
- A physical Android phone, a real camera, ARM processors, and Android versions older than 16
- Notifications on Windows with a real message
- OpenAI and Ollama with real accounts
- The Android package of this version on a phone. The build before the last corrections ran on a
  virtual one
- A production signature: no key exists
- The web version, iOS, macOS, and Linux
