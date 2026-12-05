# syntax=docker/dockerfile:1

# ---------- 1) Frontend (SvelteKit static build) ----------
FROM node:24-slim AS frontend
ENV PNPM_HOME=/pnpm PATH=/pnpm:$PATH
RUN corepack enable
WORKDIR /app/frontend
COPY frontend/package.json frontend/pnpm-lock.yaml frontend/pnpm-workspace.yaml ./
RUN --mount=type=cache,id=pnpm,target=/pnpm/store \
    pnpm install --frozen-lockfile
COPY frontend/ ./
RUN pnpm build

# ---------- 2) Backend (Rust, edition 2024) ----------
FROM rust:1-bookworm AS backend
WORKDIR /app/backend
COPY backend/Cargo.toml backend/Cargo.lock ./
# Cache dependencies dulu pakai main.rs dummy
RUN mkdir src && echo "fn main() {}" > src/main.rs \
    && cargo build --release \
    && rm -rf src target/release/deps/gdrive_s3* target/release/gdrive-s3*
COPY backend/ ./
RUN cargo build --release

# ---------- 3) Runtime ----------
FROM debian:bookworm-slim AS runtime
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --uid 10001 --home-dir /app gdrive

WORKDIR /app/backend
COPY --from=backend /app/backend/target/release/gdrive-s3 /app/backend/gdrive-s3
COPY --from=frontend /app/frontend/build /app/frontend/build

RUN mkdir -p /app/data && chown -R gdrive:gdrive /app/data
VOLUME ["/app/data"]

ENV S3_LISTEN=0.0.0.0:9000 \
    ADMIN_LISTEN=0.0.0.0:9001 \
    DATABASE_URL=sqlite:///app/data/gdrive-s3.db \
    FRONTEND_DIR=/app/frontend/build

EXPOSE 9000 9001
USER gdrive

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
    CMD curl -fsS -o /dev/null http://127.0.0.1:9001/ || exit 1

CMD ["/app/backend/gdrive-s3"]