# Production image for the hashroute binary.
# Build from the REPO ROOT (it needs the workspace Cargo.lock and migrations/):
#   docker build -f crates/hashroute/Dockerfile -t hashroute .
# Same build as the `builder` + `prod` stages of the root Dockerfile.

FROM rust:1-slim-trixie AS builder

RUN apt-get update \
    && apt-get install -y --no-install-recommends pkg-config libssl-dev \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /build

COPY Cargo.toml Cargo.lock rustfmt.toml ./
COPY crates ./crates
COPY migrations ./migrations

RUN --mount=type=cache,target=/usr/local/cargo/registry \
    --mount=type=cache,target=/build/target \
    cargo build --release --locked -p hashroute --bin app \
    && cp target/release/app /build/hashroute

FROM debian:trixie-slim AS prod

RUN apt-get update \
    && apt-get install -y --no-install-recommends libssl3t64 ca-certificates \
    && rm -rf /var/lib/apt/lists/*

RUN useradd --system --no-create-home --uid 10001 hashroute
USER hashroute

COPY --from=builder /build/hashroute /usr/local/bin/hashroute

ENV HOST=0.0.0.0 \
    PORT=8080
EXPOSE 8080

CMD ["hashroute"]
