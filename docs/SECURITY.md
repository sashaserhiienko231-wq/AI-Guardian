# Security

## Application

- Passwords are reviewed on the device and are never sent or stored. The leak check sends
  5 of the 40 characters of a SHA-1 hash, with padding, and compares the rest itself. If
  the service does not answer, the application says so and never "no leaks".
- The key of the mailbox is random and kept by the same protected storage as the token.
- The access token is kept by Data Protection on Windows, the Keychain on macOS and iOS, the
  Secret Service (GNOME Keyring, KWallet) on Linux, and Android Keystore on Android. On an iPhone
  it stays on this device and out of backups. It is not part of the build and not written to the
  settings file. Without the store the application says that the token could not be saved.
- **A browser has no protected storage.** The token and the personal key are encrypted, but the key
  lies next to them, so a program with access to the browser profile can read them. Every page of
  the same address could too; the server hands out only this application. The settings say so. Use a
  token in a browser only on your own device.
- The server address must use HTTPS. HTTP is accepted only for this computer and
  private networks. Redirects are not followed, so the token cannot be forwarded.
- A link opens only after a tap. A suspicious or unknown one needs a confirmation
  that shows the address.
- Exported CSV cells cannot run as formulas.
- A copied password leaves the clipboard after 60 seconds, but only if it is still
  there. A phone lets an application read the clipboard only while it is open, so on
  Android this happens when you return to it. If it is closed instead, the password
  stays. The clipboard history of Windows (Win+V), when it is on, keeps its own copy.
- Only one copy of the application runs at a time on Windows and Linux, so two windows cannot
  overwrite each other's history. macOS and phones do not start a second one.
- The process review on Windows, macOS, and Linux is manual and read-only. It looks at locations
  and names, can list legitimate software, and is not a malware verdict. Programs that the system
  hides are counted and named as such.
- The Mac application does not run in the sandbox of the App Store, because the sandbox hides the
  running programs. It is signed with the protected runtime when a certificate is there.

## Server

- With `API_AUTH_TOKEN` set, everything except the health checks needs the token;
  the comparison takes constant time. `API_PRODUCTION=true` without a token refuses
  all requests.
- A server has one token for everyone, or one for each person, who can then be shut out alone.
  The token only opens the server. What belongs to whom is decided by a
  random key of 256 bits that each application creates; the server keeps only its SHA-256.
  See the [audit](MULTI_USER_AUDIT.md).
- The owner of a server has its database and keys, and could read the connected mail.
- Links to private, loopback, link-local, and reserved addresses, unusual ports, and
  other schemes are refused, also when a public name resolves to such an address.
- The server never opens a checked link and does not follow redirects.
- Bodies are limited to 1 MiB, also when they are sent in chunks. Requests and
  questions to the assistant are limited per client address. Requests with the token
  are counted apart from all others, so strangers cannot use up the limit of its owner.
- "Not listed by Google Safe Browsing" never makes an address confirmed. Only the
  official domains of known brands can be, and not their pages that anyone can publish.
- Keys are read from the environment or the `.env` file and sent in headers, not in addresses
  that could be logged. The logs name the settings that were found or changed, never their
  values, and no address of a request to Google.
- A failed request to Google Safe Browsing is reported as failed and never counts as "clean".
- Gmail: read-only permission, sign-in with PKCE and a state that works once, the
  permission encrypted in the database, no message text in the database or the logs.
  Disconnecting revokes the permission at Google. On a published
  server the sign-in ends with a code that has to be entered in the application that started
  it, so a link sent by somebody else does not connect your mailbox to their device.
- Text of a message is given to Gemini as data between random markers, without links,
  codes, and numbers. An answer of Gemini never lowers the risk found by the rules.
- Errors do not reveal details. Headers include CSP, frame denial, and no-sniff.
- Docker Compose binds the service to loopback and has no default password.

## In the cloud

- The secrets are in the Secret Manager. Only the account of the server can read them, and it may
  do nothing else in the project. The scripts pass them on without writing them to a file, a
  command line, or the screen.
- Everybody can reach the address, so the server itself refuses strangers. It has no public page
  of its interface, and `/ready` does not wake the database for them.
- Errors of the database are logged without the values in them. Requests with a search text or the
  code of a sign-in are left out of the log of Google.
- At most one instance runs, and a spend cap pauses it. See [The server in the
  cloud](CLOUD_DEPLOYMENT.md).

## Before opening the server to the internet

Set `API_PRODUCTION=true`, a random `API_AUTH_TOKEN`, and strong database
credentials, and put a reverse proxy with HTTPS in front. The token is the only
protection of the data, so use at least 32 random characters.

The limits need the real address of each client. The server takes it from the
`X-Forwarded-For` header, but only if the request comes from a proxy it trusts:

| Setup | Trusted proxy |
| --- | --- |
| uvicorn and the proxy on one computer | `127.0.0.1`, the default of uvicorn |
| Docker Compose, proxy on the same computer | `10.201.83.1`, the gateway of the Compose network, already set |
| Docker Compose, proxy in another container | Set `TRUSTED_PROXY_IP` to the address of that container |
| uvicorn, proxy on another computer | Set `FORWARDED_ALLOW_IPS` to its address |
| Google Cloud Run | `169.254.0.0/16`, set in `cloudrun.yaml` and confirmed on the running server |

Never use `*`: then anyone can invent an address and avoid the limits. For the same
reason keep the port of the container on `127.0.0.1`. The proxy has to add the address
of the client to the header; nginx does so with
`proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;`, and Caddy by itself.
