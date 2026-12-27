# Changelog

## 4.0.0

### Added

- One application for Windows, macOS, Linux, Android, iPhone, iPad, and browsers, from one source and
  with one server.
- macOS: a disk image for Apple chips and Intel processors, with the Keychain, notifications, the
  camera, screenshots from the clipboard, a menu that opens every page, and the title bar in the
  colour of the theme.
- Linux: AppImage, DEB, RPM, and a folder without installation, for x86_64 and ARM64, with the
  Secret Service, notifications, and an entry in the menu.
- iPhone and iPad: all pages for both sizes, the swipe back from the edge, the Keychain, the camera,
  notifications, and the mail check in the background. The archive is ready for a signature.
- The browser version. The server hands it out under its own address, so there is nothing to install
  and nothing to configure. The checks run in the page itself.
- The process check works on macOS and Linux with rules of their own.
- On a computer the window opens again where it was and as large as it was. On Linux the desktop
  chooses the place.
- An Android App Bundle for Google Play.
- A script for every platform, and GitHub Actions that build, start, and test all versions.

### Fixed

- Reading a code from a picture never ended in a browser.
- When a browser blocks the page of Google, a button opens it again.
- Parts that open and close no longer break the layout when the system or the settings switch
  animations off.

### Changed

- A server answers its first requests while it still reads the model.
- The server address is suggested in a browser, but used only after "Save and check".

## 3.0.0

### Added

- Gemini answers any question, understands follow-up questions, and says exactly what is
  wrong when it cannot answer. Settings can test the connection with real questions. When
  the main model is overloaded at Google, a second free model answers.
- Gmail protection: sign-in at Google with a read-only permission, regular checks,
  notifications, a list of suspicious messages, and explanations by Gemini after a separate
  consent.
- Password center: variants of common passwords, names of services, dates, keyboard rows,
  a comparison with another password, five levels, and a search in known leaks (Have I Been
  Pwned) that sends 5 characters of a hash.
- Learning center: 31 lessons instead of 6, on three levels, with examples, schemes,
  practical tasks, control questions, tests, and an overview of the progress. Reading goes
  on where it stopped.
- Overview: checked messages and passwords, progress of learning, and the state of the
  server, Gemini, and Gmail. Settings show the last connection and why it fails.
- Protection sources: every label comes from a real check. A tap shows the reason, the last
  check, and what to do, and repeats the check.
- Lists of phishing sites from CERT Polska and Phishing Army, downloaded and checked by the
  server every 6 hours. The list was always empty before.
- Several people can use one server: each connects an own Gmail and sees only own checks,
  lessons, and mail. The personal key can be copied to a second own device.
- The server can run in the cloud, on Google Cloud Run with a PostgreSQL database at Neon. Scripts
  prepare it, publish a new version after its tests, and return to the former one when a check
  fails.
- An invitation connects another laptop: one line with the address and an own token, which can be
  taken back without disturbing anybody else.
- The overview leads through the first start: first the server, then the own Gmail.
- "Delete my data" removes everything of a person from the server.
- Overview: charts of the checks, found threats, risk levels, and kinds of threats for 7, 30,
  or 90 days, compared with the period before. They use saved checks only.
- Notifications about dangerous messages and broken protection sources, until they are read.
- Process check: a table of every checked program with a search, a filter, and sorting. Before,
  only marked programs were listed.
- Assistant: earlier dialogs of the session, the time of an answer, and "send again".
- History: sorting by the headings of the table and a view of every check.
- The card of Google Safe Browsing has its own buttons for a check and the setup. The details
  show every step of the way to Google: the key, the request, the answer, its time, the last
  success, and the last error.

### Fixed

- The assistant gave the same answer to different questions: only the built-in guide
  existed, and it had one text for everything it did not know. It now names itself, and
  Gemini is supported.
- An address of a PostgreSQL database as hosting services show it stopped the start.
- The server refuses to keep data in files that a hosting service throws away.
- Headings with a long button no longer overflow on narrow phones with large text.
- Gmail protection no longer marks confirmed mail because of a redirect within one site or
  through the sender's own site, a long service address, or the click counter of a mailing
  service. Other redirects and a foreign address in the text of a link are still reported.
- Known threats are also found when a link in a message leads to them through another site.
- Ubisoft is a known service: its confirmed mail is not marked, and imitations are.
- The history, statistics, and lessons on a server were shared by everybody who used it.
- Connecting another Google account revokes the permission of the previous one.
- The links of a pasted message and of the text in a QR code are now compared with the lists of
  phishing sites and with Google Safe Browsing. Until now this happened only for Gmail and for
  single addresses. A known site is also recognised with an unusual port.
- The link scanner recognises a known dangerous site behind a redirect such as
  `google.com/url?q=...`. Before, such a link got only a low risk.
- Messages of Google Classroom are no longer called dangerous. A downloaded list of phishing sites
  names an address that Google itself uses in its notifications. Such entries for the own addresses
  of known services are left out; pages of strangers on their storages are still reported.
- An error in one mailbox no longer stops the automatic check of the others.
- When a request does not reach the server, the sources lose their green labels at once, and not
  only after the next regular test. The same applies to a changed address of the server.
- The results of a mail check are stored before Gemini explains them. A slow answer of Gemini
  cannot lose them any more.
- A new database counts as ready only when its tables exist. When they cannot be created, the
  log of the server names the reason.
- `scripts\cloud_people.ps1` finishes a change that was interrupted, and does not work with a
  version of the server that did not start.
- "Ready" was shown for DNS and the server without asking them, and Gemini stayed "not
  checked" after a successful check.
- Google Safe Browsing stayed "Not set up" after the key was written into `.env`: the server
  read this file only at its start. A changed file now works from the next request.
- "Check again" showed nothing when the state stayed the same. Every press now ends with the
  result, its reason, and the time.
- `scripts/start_backend.ps1` failed while an older server was running, which then went on with
  the old settings. The script now replaces it.
- A link that cannot be checked no longer hides a dangerous one next to it from Google.
- One message with a forged subject or sender stopped the check of the whole mailbox.
- While the database is away, checks are still answered, and everything else says so. The server
  starts without it and opens it later.

### Security

- On a published server the sign-in of Gmail ends with a code. A link sent by somebody else
  can no longer connect your mailbox to their device.

### Changed

- New design of every screen with one [design system](DESIGN_SYSTEM.md): two separately chosen
  themes, own fonts and icons inside of the application, navigation in groups, layouts for
  phones and for windows of every size, and a new mark of the application.
- Settings have sections, and other pages open the right one directly.
- Google Safe Browsing is asked through version 5 of the API; version 4 is deprecated. The key
  is sent in a header and never appears in an address.
- The pages of the link and message checks say that the server also asks Google about the links
  when Safe Browsing is connected.
- A created password stays hidden until it is shown on purpose.
- The title bar of Windows 11 has the colour of the chosen theme.
- The server needs the header `X-Mailbox-Key` for the history, statistics, and lessons. Rows
  saved before have no owner and are no longer shown; the history in the application stays.
- A lesson counts as finished from 60 % of right answers. Lessons finished before stay so.
- The container uses the port given by the hosting service.
- `scripts/setup.ps1` installs the server into `.venv` in the project, works without Flutter,
  and no longer removes finished builds.
- New tables for Gmail; an existing database is updated at the first start.

## 2.1.0

### Added

- All checks, the guide, and the lessons work on the device without a server.
- QR codes on Windows: from a file, by drag and drop, and from the clipboard.
- Server address and token in Settings, kept by the protected storage of the system.
- Password generator, quizzes, CSV export, history retention, seven-day chart.
- New design system with light and dark themes, a desktop layout, and animations that
  respect the reduced motion setting.

### Fixed

- A site that does not exist, or that nothing confirms, is no longer called safe.
- `amazon.de`, `google.co.uk`, `pineapple.com`, and other real sites are not reported as
  imitations; look-alike Cyrillic domains are.
- The URL model no longer reports every address with a path as phishing.
- Google Safe Browsing requests were invalid and errors counted as "clean".
- Ukrainian phrases in messages are recognised; one failed mail check no longer reports
  SPF, DKIM, and DMARC together.
- Plain text in a QR code is not counted as a threat.
- `.env` is loaded; `/ready` works with SQLite; learning progress and time zones are stored.
- The Android release had no internet permission.
- The back button of Android returns to the overview instead of closing the application.
- Requests for codes from SMS are recognised in more wordings.
- A QR code with unreadable text is reported instead of being ignored.
- The first link check after a server start no longer falls back to the device: the model is
  loaded at the start.
- `finance.yahoo.com`, `cloud.oracle.com`, `google-analytics.com`, and other listed sites
  are not reported as imitations of Binance, iCloud, or Google.
- Links without `https://`, as in most SMS, are checked in messages and QR codes. So are a
  link in the subject, a link with a port, and a link inside the text of a QR code.
- Every link of a message is checked, not only the first 50.
- An address that Google Safe Browsing does not list is no longer called confirmed.
  Neither are pages that anyone can publish, for example on `t.me` or in cloud storage.
- "Delete everything" names the number of all checks, also while a filter is active.
- A second start on Windows shows the open window. Two windows overwrote each other's
  history.
- A damaged settings file no longer stops the start on Windows: the file is kept, and the
  settings of the last start are restored.
- A copied password is cleared on Android as soon as the application is open again; other
  copied text stays.
- In the light theme on Android, the clock, the icons of the status bar, and the navigation
  buttons are dark on a light background. They were white and hardly visible.
- Checks in the web version stopped with an error before the result was shown.
- Flutter commands work again after a build with the scripts from a folder with a
  Cyrillic name.

### Security

- With a token set, every endpoint except the health checks requires it.
- The access token is no longer compiled into the application.
- The barcode library cannot send its usage reports from Android.
- Limits also apply to chunked bodies and no longer grow in memory.
- Requests with the token have their own limit. Docker Compose trusts only the reverse
  proxy of this computer, so people behind it no longer share one limit. The Compose
  network has a fixed address now: run `docker compose down` once before the update.

### Changed

- The Android application ID is `com.aiguardian.mobile`. Version 2.0 is a separate
  application for Android and has to be removed by hand.
- Build scripts work inside the project folder.

## 2.0.0

- Unknown QR content now returns UNKNOWN instead of SAFE.
- Added dangerous-scheme and sensitive-data QR checks.
- Added Flutter live camera, camera switch, flashlight, and image fallback support.
- Added URL IP, Punycode, Unicode, suspicious port, keyword, and redirect indicators.
- Added URL feature extraction for an external real ML classifier.
- Added local, Ollama, and OpenAI provider abstraction.
- Added history search, sorting, CSV/JSON export endpoints.
- Added migration and index setup for scan history.
