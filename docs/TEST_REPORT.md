# Test Report

Version 3.0.0, 26 December 2026. Windows 11 Pro (build 26300), Flutter 3.41.5,
Python 3.12.

## Automatic checks

| Check | Result |
| --- | --- |
| Server tests with SQLite and the newest libraries a new installation gets | 456 passed |
| Server tests with PostgreSQL 16 | 456 passed |
| `flutter analyze` | No issues |
| Application tests | 352 passed |
| Two people on a separately running server | 24 of 24 checks, see the [audit](MULTI_USER_AUDIT.md) |
| Integration test in the real Windows application with a running server | 8 passed |
| Update of a database with data by the last migration, on SQLite and PostgreSQL | The data stayed |
| Markdown lint | 0 issues |
| `pip-audit` for the 48 packages a new installation gets | No known vulnerabilities |
| Search for the real keys, addresses, and permissions of the author in the source and in both releases | Nothing found |

The automatic tests of Gemini, the sign-in at Google, and Gmail use prepared answers in the
format of the official documentation. The real services were tried separately, see below.

## Builds

| File | Result |
| --- | --- |
| `build/AI-Guardian-Windows.zip` | Built with `scripts/build_windows.ps1`, 16,359,343 bytes |
| `build/AI-Guardian-Android.apk` | Built with `scripts/build_android.ps1`, 82,841,519 bytes |

SHA-256:

```text
945b68c41cb3ca65f879fd56a5d7e5f489ce4086e2be62bebed3b77e684dbeaf  AI-Guardian-Windows.zip
1331f5e2f3a0c6bd107f64cf1c7ad7215f7e491707e95531450d8efbfe204885  AI-Guardian-Android.apk
```

The APK has the debug certificate and must not be published. The Windows files are not
signed.

Every file inside both releases was searched for the values of `.env`, the client of Google,
the connected address, the encrypted permission, stored senders and subjects, the names of
user folders, and the usual patterns of keys. Neither contains any of them, a database, or a
server address.

## Protection sources with the real services

| Source | Checked on 26 December 2026 | Result |
| --- | --- | --- |
| Rules on the device | Self-test with a known official and an imitated address | Ready, version 2026.12 |
| Server | `/session` and `/protection` asked by the application; stopped server | Connected; "Temporarily unavailable" without the server |
| Gemini API | Five different questions with the real key | Five different generated answers in 48 seconds, then "Verified". Google refused the main model with "too many requests" (HTTP 429), and the second model `gemini-3.5-flash-lite` answered |
| Gemini API | An invented key | Google refused it; "Connection error" |
| Gmail | The connected mailbox after the update of the database | Still connected. The server itself started the checks every 15 minutes, without an error. A new person on the same server sees "Sign-in required" |
| DNS | Existing and invented names | Existing ones resolved, invented ones not |
| Google Safe Browsing | No key exists | "Not set up". An invented key was refused by Google: "Connection error". **Recognising dangerous pages was not tried** |
| Lists of phishing sites | Real download, twice | 147,675 domains from CERT Polska and Phishing Army in 5 seconds. A listed address got 70 of 100; four well-known sites were not affected |

Damaged downloads, unavailable sources of the lists, and all other errors of Google were
tested with prepared answers only.

## Other real services

| Service | Result |
| --- | --- |
| Have I Been Pwned | `password123` was found 2,266,677 times, `Google2024!` 451 times. An invented phrase was not found |
| Gmail | A real mailbox was connected read-only from the Windows application. The first checks showed false alarms on confirmed mail; the rules were corrected with tests and the same messages have no signs any more |

## Checked by hand in the release builds

Windows, the last build, started from the unpacked archive as a new person with empty data:

- the first start invites to connect an own Gmail; no address, server, or history is present
- the panel of the protection sources with a working server, with wrong keys, and without a
  server; when the server disappears, a repeated check takes back every earlier "Ready"
- the details of Google Safe Browsing with the steps for a key, and of the lists with
  sources and dates

Android 16 (emulator), the last build:

- installed over the previous build: the history stayed
- the panel without a server and with the server of the author, as a new person
- a repeated check without internet

Earlier builds of version 3.0.0 were checked in more detail:

- Windows: overview, mail, passwords, assistant, learning center, settings, both themes
- Android: update over 2.1 and 3.0 with the history, both themes, learning center, leaked
  passwords, a server with a token, the whole way of Gmail with prepared answers of Google,
  and a notification while the application was closed

Server in the configuration of Google Cloud Run, started on this computer, before the lists
were added: 5.9 seconds to start, 212 MB of memory. With the lists the server on Windows uses
about 246 MB.

## Not tested

- The sign-in of a second real Google account. The separation of two people was tested with a
  stand-in for Google
- Google Safe Browsing with a real key
- A real mailbox: a new message found by a repeated check, and disconnecting
- Google Cloud Run itself, a public HTTPS server, and announcements through Pub/Sub: nothing
  was published. The range of proxy addresses in `cloudrun.yaml` has to be confirmed there,
  see [Hosting](HOSTING.md)
- Docker: not installed on this computer
- A physical Android phone, a real camera, ARM processors, and Android versions older than 16
- Notifications on Windows with a real message
- OpenAI and Ollama with real accounts
- A production signature: no key exists
- The web version, iOS, macOS, and Linux
