# AI Guardian authentication and session architecture

Phase 1.2 uses server-side sessions with opaque, signed access tokens and hashed refresh tokens.

- `User` stores a normalized email and a password hash produced by scrypt. Plaintext passwords are never persisted or logged.
- `Session` stores only a SHA-256 hash of the refresh token, its expiry, revocation timestamp, and a replacement marker. The raw refresh token is returned only by the login/refresh response.
- Access tokens are short-lived (15 minutes by default) and signed with a server-only HMAC key. They contain only a user id, session id, issue time, and expiry.
- Refresh rotates atomically: the old hash is revoked before the replacement is issued. Reuse of a revoked refresh token revokes the whole session.
- Logout revokes the session. Private history endpoints resolve the user from the access token and filter records by owner.
- `API_PRODUCTION=true` enables mandatory authentication. Development tests may explicitly leave it false while exercising public scanner endpoints.
- No credential or token is stored in the Flutter source. The client receives tokens only from authentication responses; secure platform storage is the next Flutter integration step.

The design deliberately keeps the existing API and scan behavior intact while establishing an explicit identity boundary for private data.
