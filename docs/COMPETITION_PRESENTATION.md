# AI Guardian — Competition Presentation

## Problem

Students and everyday users face phishing links, misleading QR codes, fraudulent
email requests, weak passwords, and social-engineering attempts. Existing tools
often provide opaque scores or require external services.

## Goal

Provide an understandable, privacy-aware, cross-platform security assistant that
combines explainable rules, URL features, QR analysis, educational content, and
an optional probabilistic ML model.

## Core capabilities

- Explainable URL analysis
- Email and message phishing indicators
- QR content classification with UNKNOWN fail-safe
- Local password assessment
- AI assistant with local, Ollama, and OpenAI providers
- Process check on Windows by name and folder; nothing is stopped or deleted
- Lessons with questions and saved progress
- The same rules on the device, so checks work without a server
- Persistent local scan history
- Search, filtering, sorting, and report export
- Dashboard statistics
- Ukrainian and English interface

## Target audience

Students, families, and everyday users who need understandable security
guidance without an advanced cybersecurity background.

## Architecture

- Flutter Android, Windows, and Web client
- Riverpod state management and GoRouter navigation
- FastAPI versioned REST backend
- Shared rule, topic, and model files used by both the client and the server
- SQLite local database or PostgreSQL server database
- SQLAlchemy repositories and Alembic migration support
- Scikit-learn URL classifier
- Provider abstraction for AI assistants

## Security

AI Guardian blocks restricted URL targets, validates hostnames and DNS results,
does not follow redirects, limits request size and rates, protects history in
production, and keeps password analysis on-device.

## ML

The PhiUSIIL UCI dataset (ID 967, CC BY 4.0) was used for real training.
Published metrics are historical test metrics and do not prove universal
phishing recognition.

## Difference from a basic scanner

The system combines deterministic findings with ML probabilities, separates
verified indicators from probabilistic predictions, and explains recommendations
instead of presenting a single opaque verdict.

## Limitations

- Google Safe Browsing works only with a key on the server; without it, the result is based
  on rules, DNS, the lists of phishing sites, and the model.
- The supplied phishing blocklist is empty.
- ML is dataset-specific and never proves that a site is safe.
- One token protects the whole server; there are no separate user accounts.
- Mail authentication is read from the headers and is not verified again.
- A production keystore is not supplied.
- Live camera scanning is available on Android; Windows reads QR pictures.
- External AI providers require configuration and network access.

## Future development

- User accounts and per-user history
- A regularly updated blocklist
- Privacy-preserving breach lookup
- A model trained on newer data
- Tests on physical phones
