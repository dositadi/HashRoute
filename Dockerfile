# One Dockerfile, three stages:
#   dev      - hot reload with cargo watch (used by docker-compose.yml)
#   builder  - compiles the release binary
#   prod     - small runtime image with only the binary (the default)
#
# Dev:  docker compose up --build          (compose picks `target: dev`)
# Prod: docker build -t hashroute .        (last stage = prod)

# ---------- dev ----------
FROM rust:1-alpine3.24 AS dev

# Install OpenSSL headers and C compilation tools required by alpine
RUN apk add --no-cache pkgconfig openssl-dev openssl-libs-static musl-dev build-base
ENV OPENSSL_STATIC=1

# install cargo watch
RUN cargo install cargo-watch

WORKDIR /hash_route

COPY . .

RUN cargo fetch

CMD ["cargo", "watch", "-w", "crates", "-x", "run -p hashroute --bin app RUST_BACKTRACE=1"]

# ---------- builder ----------
FROM rust:1-slim-trixie AS builder

# sqlx uses native-tls, which links OpenSSL
RUN apt-get update \
    && apt-get install -y --no-install-recommends pkg-config libssl-dev \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /build

# Workspace files, the crate, and the migrations (`migrate!` embeds them at compile time)
COPY Cargo.toml Cargo.lock rustfmt.toml ./
COPY crates ./crates
COPY migrations ./migrations

# Cache mounts keep downloaded crates and compiled deps between builds.
# The target dir is a cache mount, so copy the binary out of it.
RUN --mount=type=cache,target=/usr/local/cargo/registry \
    --mount=type=cache,target=/build/target \
    cargo build --release --locked -p hashroute --bin app \
    && cp target/release/app /build/hashroute

# ---------- prod ----------
FROM debian:trixie-slim AS prod

# OpenSSL runtime library + CA certificates for TLS to the database
RUN apt-get update \
    && apt-get install -y --no-install-recommends libssl3t64 ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Don't run as root
RUN useradd --system --no-create-home --uid 10001 hashroute
USER hashroute

COPY --from=builder /build/hashroute /usr/local/bin/hashroute

# Listen on all interfaces inside the container. Everything else
# (JWT_SECRET, PG_*, PUBLIC_BASE_URL, ALLOW_*) comes from the host's env.
ENV HOST=0.0.0.0 \
    PORT=8080
EXPOSE 8080

CMD ["hashroute"]
