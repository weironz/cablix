# syntax=docker/dockerfile:1.7
# ==============================================================================
# Cablix 多阶段纯 Rust 生产镜像构建 (Dioxus Web WASM + cablix-server + cablix CLI)
# ==============================================================================

ARG RUST_VERSION=1.92

# ------------------------------------------------------------------------------
# Stage 1: Cargo Chef 依赖拓扑提取（最大化利用 Docker 层缓存加速增量构建）
# ------------------------------------------------------------------------------
FROM rust:${RUST_VERSION}-bookworm AS planner
RUN cargo install cargo-chef --locked
WORKDIR /src
COPY . .
RUN cargo chef prepare --recipe-path recipe.json

# ------------------------------------------------------------------------------
# Stage 2: 构建 Dioxus 0.7 Web 前端静态产物（含 wasm-split 3D 按需分包）
# ------------------------------------------------------------------------------
FROM rust:${RUST_VERSION}-bookworm AS web-builder
RUN rustup target add wasm32-unknown-unknown \
    && cargo install dioxus-cli@0.7.12 --locked \
    && apt-get update && apt-get install -y --no-install-recommends binaryen && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY . .
RUN dx build --release --platform web --package cablix-app

# ------------------------------------------------------------------------------
# Stage 3: 编译服务端守护进程 `cablix-server` 与客户端 CLI `cablix`
# ------------------------------------------------------------------------------
FROM rust:${RUST_VERSION}-bookworm AS server-builder
RUN cargo install cargo-chef --locked
WORKDIR /src
COPY --from=planner /src/recipe.json recipe.json
RUN cargo chef cook --release --bin cablix-server --bin cablix --recipe-path recipe.json

COPY . .
RUN cargo build --release --locked --bin cablix-server --bin cablix \
    && strip /src/target/release/cablix-server /src/target/release/cablix

# ------------------------------------------------------------------------------
# Stage 4: 极简非特权生产运行时镜像
# ------------------------------------------------------------------------------
FROM debian:bookworm-slim AS runtime
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates tzdata \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid 10001 cablix \
    && useradd --uid 10001 --gid 10001 --create-home --shell /usr/sbin/nologin cablix

WORKDIR /app

COPY --from=server-builder /src/target/release/cablix-server /usr/local/bin/cablix-server
COPY --from=server-builder /src/target/release/cablix /usr/local/bin/cablix
COPY --from=web-builder /src/target/dx/cablix-app/release/web/public /app/web

USER cablix:cablix

ENV CABLIX_LISTEN_ADDR=0.0.0.0:8080 \
    CABLIX_ROLE=all \
    CABLIX_WEB_DIST_DIR=/app/web

EXPOSE 8080

# 使用二进制自带原生探针子命令，无需在运行时镜像内额外安装 curl/wget
HEALTHCHECK --interval=15s --timeout=3s --start-period=10s --retries=3 \
    CMD ["/usr/local/bin/cablix-server", "healthcheck"]

ENTRYPOINT ["/usr/local/bin/cablix-server"]
CMD ["run"]
