# HashRoute

[![Rust](https://img.shields.io/badge/rust-2024%20edition-orange?logo=rust)](https://www.rust-lang.org/)
[![Axum](https://img.shields.io/badge/axum-0.8-blue)](https://github.com/tokio-rs/axum)
[![PostgreSQL](https://img.shields.io/badge/postgres-18-336791?logo=postgresql&logoColor=white)](https://www.postgresql.org/)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

HashRoute is a lightweight, open-source URL shortener written in Rust. Users sign up, shorten long
URLs into short codes, and manage their links. Anyone who opens `/{code}` is redirected to the
original address.

The backend is a JSON API built with Axum, PostgreSQL and JWT authentication. Every response uses
the same envelope, so a web or mobile frontend can handle them all with one code path.

---

## Table of contents

- [Features](#features)
- [Tech stack](#tech-stack)
- [Project structure](#project-structure)
- [Getting started](#getting-started)
  - [Prerequisites](#prerequisites)
  - [Run with Docker Compose (recommended)](#run-with-docker-compose-recommended)
  - [Run locally without Docker](#run-locally-without-docker)
  - [Quick tour with curl](#quick-tour-with-curl)
- [Configuration](#configuration)
- [Database](#database)
- [API reference](#api-reference)
- [Testing](#testing)
- [Development workflow](#development-workflow)
- [Deployment](#deployment)
- [Security notes](#security-notes)
- [Known limitations and roadmap](#known-limitations-and-roadmap)
- [Contributing](#contributing)
- [License](#license)

---

## Features

- **Accounts:** register, log in, and fetch your profile. Passwords are hashed with Argon2.
- **JWT auth:** short-lived access tokens plus refresh tokens, rotated with
  `POST /auth/rotate-refresh`.
- **Short links:** random 6-character alphanumeric codes (62-character alphabet). On a collision
  it retries up to 5 times, adding one character each time.
- **Safe redirects:** only `http`/`https` URLs with a host are accepted. `javascript:`, `data:` and
  `file:` URLs and embedded credentials (`https://bank.com@evil.example`) are rejected. URLs are
  normalized before they are stored.
- **Link management:** list your links (newest first), fetch one, or deactivate it so the short code
  stops redirecting.
- **Frontend-friendly API:** one JSON envelope for every response, stable machine-readable error
  codes, per-field validation messages, RFC 3339 dates, and a ready-to-use `short_url` on each link.
- **Configurable CORS** for browser clients.
- **Automatic migrations** on startup. They are embedded in the binary at compile time.
- **Structured JSON logs** via `tracing`.
- **Docker-ready:** a hot-reload dev image and a small, non-root production image from one
  `Dockerfile`.

## Tech stack

| Concern         | Choice                                                               |
| --------------- | -------------------------------------------------------------------- |
| Language        | Rust (edition 2024)                                                  |
| Web framework   | [Axum 0.8](https://github.com/tokio-rs/axum) on Tokio                |
| CORS            | `tower-http`                                                         |
| Database        | PostgreSQL via [`sqlx`](https://github.com/launchbadge/sqlx) 0.9     |
| Auth            | `jsonwebtoken` (HS256), `argon2` password hashing                    |
| Validation      | `validator`, `url`                                                   |
| Short codes     | `nanoid` with a custom alphanumeric alphabet                         |
| Config          | `envconfig` + `dotenvy` (`.env` is optional)                         |
| Logging         | `tracing` + `tracing-subscriber` (JSON output)                       |
| Errors          | `thiserror`, `anyhow`                                                |

## Project structure

```text
HashRoute/
├── Cargo.toml                 # workspace (lints, members)
├── Dockerfile                 # dev / builder / prod stages
├── docker-compose.yml         # app (dev, hot reload) + Postgres
├── justfile                   # common commands
├── migrations/                # sqlx migrations (embedded at build time)
└── crates/hashroute/
    ├── src/
    │   ├── bin/app.rs         # entry point
    │   ├── lib.rs
    │   └── internal/
    │       ├── config/        # env config: server, database, JWT, CORS; AppState
    │       ├── platform/
    │       │   ├── api.rs     # response envelope, ApiError, ValidJson<T> extractor
    │       │   └── app/       # Application (tracing, migrations, server), router, CORS
    │       ├── auth/          # handler → usecase → service → repository
    │       │   ├── handler/   # routes + request payloads
    │       │   ├── usecase/   # register / login / rotate / me
    │       │   ├── service/   # JWT, password hashing, AccessClaims/RefreshClaims extractors
    │       │   ├── repository/
    │       │   └── queries/   # SQL
    │       └── routehasher/   # short links: handler → Service<T: TinyRepo> → Repository
    │           ├── domain/    # models (URL, LinkView), errors
    │           ├── handlers/  # /tiny/v1/links + public /{code} redirect
    │           ├── service/   # code generation, URL checks, business logic
    │           ├── repository/
    │           └── queries/   # SQL
    └── tests/api.rs           # router tests (no database needed)
```

Each feature module is layered the same way: **handler** (HTTP) → **use case / service**
(business rules) → **repository** (SQL). The link service is generic over a `TinyRepo` trait, so it
can be unit-tested with a fake repository.

## Getting started

### Prerequisites

- **Docker** and **Docker Compose** (the easiest path), or
- **Rust 1.85+** (edition 2024) and **PostgreSQL 13+** (needs `gen_random_uuid()` and the
  `citext` extension)
- Optional: [`just`](https://github.com/casey/just) for the shortcuts in `justfile`
- Optional: [`sqlx-cli`](https://github.com/launchbadge/sqlx/tree/main/sqlx-cli) to create or run
  migrations by hand:

  ```sh
  cargo install sqlx-cli --no-default-features --features native-tls,postgres
  ```

### Run with Docker Compose (recommended)

```sh
git clone <your-fork-url> HashRoute
cd HashRoute

cp .env.example .env
# edit .env: set JWT_SECRET (long random string) and PG_PASSWORD

just cmp-up        # or: docker compose up --build
```

This starts:

- `hashroute_app`: the API on <http://localhost:8080>. It runs the `dev` image with `cargo watch`
  and reloads when code changes.
- `hashroute_db`: PostgreSQL 18 on port `5432`, with data in the `hashdb` volume.

Migrations run when the app starts. Check that it's up:

```sh
curl http://localhost:8080/
# {"data":{"status":"ok"}}
```

Stop everything with `just cmp-down` (or `docker compose down`).

> Generate a secret with `openssl rand -base64 48`.

### Run locally without Docker

1. Start a PostgreSQL server and create a database and user that match your `.env`.
2. In `.env`, point the app at it: `PG_HOST=localhost`, `PG_PORT=5432`, `HOST=127.0.0.1`.
3. Run the app:

   ```sh
   cargo run -p hashroute --bin app
   ```

The database user needs permission to `CREATE EXTENSION citext` the first time migrations run (or
create the extension beforehand as a superuser).

### Quick tour with curl

```sh
BASE=http://localhost:8080

# 1. Register
curl -s -X POST $BASE/tiny/v1/auth/register \
  -H 'Content-Type: application/json' \
  -d '{"name":"Ada","email":"ada@example.com","password":"Secret#123"}'

# 2. Log in and keep the access token
TOKEN=$(curl -s -X POST $BASE/tiny/v1/auth/login \
  -H 'Content-Type: application/json' \
  -d '{"email":"ada@example.com","password":"Secret#123"}' | jq -r .data.access_token)

# 3. Shorten a URL
curl -s -X POST $BASE/tiny/v1/links \
  -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{"url":"https://www.rust-lang.org/learn"}'
# {"data":{"id":"…","short_code":"aZ3k9Q","short_url":"http://localhost:8080/aZ3k9Q",…}}

# 4. Follow the short link
curl -i $BASE/aZ3k9Q
# HTTP/1.1 307 Temporary Redirect
# location: https://www.rust-lang.org/learn

# 5. List your links
curl -s $BASE/tiny/v1/links -H "Authorization: Bearer $TOKEN"
```

## Configuration

All settings come from environment variables. In development they're read from `.env` if it exists
(see [`.env.example`](.env.example)). In production, set them in the host's environment.

### Server

| Variable          | Required | Default                 | Description                                                  |
| ----------------- | -------- | ----------------------- | ------------------------------------------------------------ |
| `HOST`            | yes      | –                       | Interface to bind (`0.0.0.0` in containers).                 |
| `PORT`            | yes      | –                       | Port to listen on.                                           |
| `PUBLIC_BASE_URL` | no       | `http://localhost:8080` | Where short links are served; used to build `short_url`.     |
| `RUST_LOG`        | no       | `info,tokio=error`      | Log filter (`tracing` `EnvFilter` syntax).                   |

### JWT

| Variable            | Required | Default    | Description                                     |
| ------------------- | -------- | ---------- | ----------------------------------------------- |
| `JWT_SECRET`        | yes      | –          | HMAC secret for signing tokens. Keep it long and random. |
| `ACCESS_EXP`        | no       | `54000`    | Access token lifetime in seconds (15 h).        |
| `REFRESH_TOKEN_EXP` | no       | `36288000` | Refresh token lifetime in seconds (420 days).   |

### CORS

Comma-separated lists. Origins need a scheme and no trailing slash (`http://localhost:5173`), or
`*` for any origin. The app refuses to start if an origin is malformed.

| Variable        | Default                                      |
| --------------- | -------------------------------------------- |
| `ALLOW_ORIGINS` | `http://localhost:5173,http://localhost:3000` |
| `ALLOW_HEADERS` | `authorization,content-type,x-refresh`       |
| `ALLOW_METHODS` | `GET,POST,OPTIONS`                           |

Tokens travel in headers, not cookies, so CORS credentials are off and `*` is safe for local
development.

### PostgreSQL

| Variable             | Required | Default     | Description                                 |
| -------------------- | -------- | ----------- | ------------------------------------------- |
| `PG_PASSWORD`        | yes      | –           | Database password.                          |
| `PG_USER`            | no       | `divine`    | Database user.                              |
| `PG_DB`              | no       | `hash_db`   | Database name.                              |
| `PG_HOST`            | no       | `localhost` | Host (`db` inside Docker Compose).          |
| `PG_PORT`            | no       | `5431`      | Port. **Set this explicitly** (usually `5432`). |
| `PG_SCHEME`          | no       | `postgres`  | Connection URL scheme.                      |
| `PG_MAX_CONN`        | no       | `10`        | Max pool connections.                       |
| `PG_ACQUIRE_TIMEOUT` | no       | `3`         | Seconds to wait for a pooled connection.    |
| `PG_IDLE_TIMEOUT`    | no       | `4`         | Seconds before an idle connection is closed.|

## Database

Migrations live in [`migrations/`](migrations). They are embedded with `sqlx::migrate!` and
applied automatically on startup.

**`users`**

| Column          | Type          | Notes                          |
| --------------- | ------------- | ------------------------------ |
| `id`            | `uuid`        | PK, `gen_random_uuid()`        |
| `name`          | `text`        |                                |
| `email`         | `citext`      | unique, case-insensitive       |
| `password_hash` | `bytea`       | Argon2                         |
| `activated`     | `boolean`     | default `false`                |
| `activated_at`  | `timestamptz` | nullable                       |
| `created_at`    | `timestamptz` | default `now()`                |

**`url_mapping`**

| Column            | Type          | Notes                                              |
| ----------------- | ------------- | -------------------------------------------------- |
| `id`              | `uuid`        | PK                                                 |
| `user_id`         | `uuid`        | FK → `users.id`, `ON DELETE CASCADE`               |
| `short_code`      | `text`        | unique                                             |
| `original_url`    | `text`        | normalized URL                                     |
| `status`          | `text`        | `active` or `expired` (CHECK constraint)           |
| `created_at`      | `timestamptz` | default `now()`                                    |
| `expiration_date` | `timestamptz` | set when the link is deactivated                   |

Index `idx_url_mapping_user_id (user_id, created_at DESC)` serves the "my links" listing.

To add a migration:

```sh
just migrate-up <name>    # sqlx migrate add -r <name>  → creates .up.sql / .down.sql
just migrate-run          # sqlx migrate run (needs DATABASE_URL)
```

## API reference

Base URL: `http://localhost:8080`. Request and response bodies are JSON. Requests with a body must
send `Content-Type: application/json`.

### Response shape

Every response uses one of two envelopes:

```jsonc
// success
{ "data": { ... } }

// error
{
  "error": {
    "code": "validation_failed",          // stable, branch on this
    "message": "some fields are invalid", // human-readable, may change
    "details": { "email": ["email is not valid"] } // validation errors only
  }
}
```

`204 No Content` responses have no body. Dates are RFC 3339 strings (`2026-11-25T14:00:00Z`).
Unknown paths return a `404 not_found` envelope, and wrong methods return `405 method_not_allowed`.

### Authentication

Protected routes need `Authorization: Bearer <access_token>`.

Refresh flow for clients:

1. Log in and store `access_token`, `refresh_token` and `expires_at`.
2. Call protected routes with the access token.
3. On `401` with code `token_expired`, call `POST /tiny/v1/auth/rotate-refresh` with header
   `X-Refresh: <refresh_token>`, store the new pair, and retry once.
4. On any other `401`, or if the refresh fails, clear the tokens and send the user to log in.

### Auth endpoints

| Method | Path                           | Body / headers                       | Success                     |
| ------ | ------------------------------ | ------------------------------------ | --------------------------- |
| POST   | `/tiny/v1/auth/register`       | `{ name, email, password }`          | `201` `{ id, created_at }`  |
| POST   | `/tiny/v1/auth/login`          | `{ email, password }`                | `200` `Token`               |
| POST   | `/tiny/v1/auth/rotate-refresh` | header `X-Refresh: <refresh_token>`  | `200` `Token`               |
| GET    | `/tiny/v1/auth/me`             | bearer                               | `200` `Profile`             |

**Registration rules:** name 3–20 characters; valid email; password at least 8 characters with a
lowercase letter, an uppercase letter, and one of `$ # &`. A taken email returns `409 email_taken`.

**Login:** an unknown email and a wrong password both return `401 invalid_credentials`, so the API
doesn't reveal which emails have accounts.

### Link endpoints (bearer required)

| Method | Path                             | Body                       | Success                         |
| ------ | -------------------------------- | -------------------------- | ------------------------------- |
| POST   | `/tiny/v1/links`                 | `{ "url": "https://..." }` | `201` `Link`                    |
| GET    | `/tiny/v1/links`                 | –                          | `200` `Link[]`, newest first    |
| GET    | `/tiny/v1/links/{id}`            | –                          | `200` `Link`                    |
| POST   | `/tiny/v1/links/{id}/deactivate` | –                          | `204`                           |

- Only `http`/`https` URLs with a host and no embedded credentials are accepted, up to 2048
  characters. The stored URL is normalized (`https://example.com` → `https://example.com/`).
- Users only see and change their own links. Someone else's link id returns `404`.
- Deactivated links stop redirecting and no longer appear in the list or in `GET /{id}`.

### Public endpoints

| Method | Path      | Result                                                     |
| ------ | --------- | ---------------------------------------------------------- |
| GET    | `/{code}` | `307` redirect to the original URL, or `404` JSON          |
| GET    | `/`       | `200` `{ "data": { "status": "ok" } }` (health check)      |

### Types (TypeScript)

```ts
type ApiSuccess<T> = { data: T };
type ApiError = {
  error: { code: ErrorCode; message: string; details?: Record<string, string[]> };
};

type Token = { access_token: string; refresh_token: string; expires_at: string };
type Profile = { id: string; name: string; email: string; created_at: string };
type Link = {
  id: string;
  short_code: string;
  short_url: string;          // PUBLIC_BASE_URL + "/" + short_code
  original_url: string;
  status: "active" | "expired";
  created_at: string;
  expires_at: string | null;
};

type ErrorCode =
  | "validation_failed" | "invalid_body" | "unsupported_media_type"
  | "invalid_credentials" | "email_taken"
  | "missing_token" | "invalid_token" | "token_expired"
  | "invalid_url" | "invalid_id" | "invalid_status"
  | "not_found" | "method_not_allowed"
  | "timeout" | "service_unavailable" | "internal_error";
```

### Error codes by status

| Status | Codes                                                                                   |
| ------ | --------------------------------------------------------------------------------------- |
| 400    | `invalid_body` (malformed JSON), `invalid_id`                                           |
| 401    | `invalid_credentials`, `missing_token`, `invalid_token`, `token_expired`                |
| 404    | `not_found`                                                                             |
| 405    | `method_not_allowed`                                                                    |
| 409    | `email_taken`                                                                           |
| 415    | `unsupported_media_type`                                                                |
| 422    | `validation_failed`, `invalid_url`, `invalid_status`, `invalid_body` (missing or wrongly typed field) |
| 500    | `internal_error`                                                                        |
| 503    | `timeout`, `service_unavailable`                                                        |

## Testing

```sh
cargo test
```

- **Unit tests** (in `src/`): URL validation, and short-code retry logic run against a fake
  repository.
- **Router tests** (`crates/hashroute/tests/api.rs`): routing, the JSON envelope, auth rejections,
  validation errors, 404/405 fallbacks and CORS headers. They use a lazy connection pool that never
  connects, so **no database is needed**.

Paths that read or write the database are not covered by automated tests yet. Test those manually
against the Docker Compose stack.

## Development workflow

| Command                 | What it does                                         |
| ----------------------- | ---------------------------------------------------- |
| `just cmp-up`           | Build and start app + Postgres (hot reload)          |
| `just cmp-down`         | Stop the stack                                       |
| `just migrate-up NAME`  | Create a reversible migration                        |
| `just migrate-run`      | Apply migrations with `sqlx-cli`                     |
| `cargo fmt`             | Format (settings in `rustfmt.toml`)                  |
| `cargo clippy`          | Lint (workspace lints in the root `Cargo.toml`)      |
| `cargo test`            | Run all tests                                        |

Code style: `rustfmt.toml` uses `max_width = 100`, crate-level import grouping, and the 2024 style
edition. Some `rustfmt` options in it are nightly-only.

## Deployment

The root `Dockerfile` has three stages. The last one, `prod`, is the default:

| Stage     | Base                    | Purpose                                            |
| --------- | ----------------------- | -------------------------------------------------- |
| `dev`     | `rust:1-alpine`         | `cargo watch` hot reload (used by Compose)         |
| `builder` | `rust:1-slim-trixie`    | `cargo build --release --locked` with cache mounts |
| `prod`    | `debian:trixie-slim`    | Just the binary + OpenSSL + CA certs, non-root user (uid 10001) |

Build and run the production image:

```sh
docker build -t hashroute .

docker run -p 8080:8080 \
  -e JWT_SECRET='…' \
  -e PG_HOST=… -e PG_PORT=5432 -e PG_USER=… -e PG_PASSWORD=… -e PG_DB=… \
  -e PUBLIC_BASE_URL=https://your-domain.example \
  -e ALLOW_ORIGINS=https://your-frontend.example \
  hashroute
```

The image sets `HOST=0.0.0.0` and `PORT=8080`. No `.env` file is needed: everything comes from the
environment. Migrations run on startup.

**Hosting on a PaaS** (Render, Fly.io, Railway, …): point it at the root `Dockerfile`, add a managed
PostgreSQL database, and set the variables above. TLS is handled by the platform. If the platform
gives you a `PORT`, it overrides the default.

`crates/hashroute/Dockerfile` is an equivalent production build. Build it from the repository root:
`docker build -f crates/hashroute/Dockerfile .`

### Production checklist

- [ ] Strong, unique `JWT_SECRET`
- [ ] `PUBLIC_BASE_URL` set to the public domain (it's used in every `short_url`)
- [ ] `ALLOW_ORIGINS` set to the exact frontend origin(s), not `*`
- [ ] `PG_PORT` set explicitly
- [ ] Consider a shorter `ACCESS_EXP` (default is 15 h)
- [ ] HTTPS in front of the app

## Security notes

- Passwords are hashed with Argon2. Plaintext passwords are never stored or logged.
- Login errors don't reveal whether an email is registered.
- Short-link targets are restricted to `http`/`https`, which blocks `javascript:`/`data:` redirects
  and credential-disguised URLs.
- Users can only read or change their own links. The user id comes from the token, never from the
  request.
- The startup log shows the database host, port and name, never the password.

If you find a vulnerability, please report it privately to the maintainer instead of opening a
public issue.

## Known limitations and roadmap

- [ ] Rate limiting on register, login and link creation
- [ ] Revocable refresh tokens (they're stateless JWTs today)
- [ ] Graceful shutdown on `SIGTERM`
- [ ] Refresh token as an `HttpOnly` cookie for browser clients
- [ ] Password reset flow
- [ ] Custom aliases and link expiry dates
- [ ] Click analytics and pagination for link lists
- [ ] Show deactivated links (history and undo)
- [ ] Integration tests against a real database
- [ ] OpenAPI specification

## Contributing

Contributions are welcome.

1. Fork the repository and create a branch: `git checkout -b feature/my-change`
2. Make your change, with tests where it makes sense.
3. Make sure these pass: `cargo fmt --check`, `cargo clippy`, `cargo test`
4. Open a pull request that says what changed and why.

If you change the API (a new route, field or error code), update the API reference in this README
in the same pull request.

## License

Released under the [MIT License](LICENSE). © 2026 Ositadinma Divine.
