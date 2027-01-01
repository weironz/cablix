# ==============================================================================
# Cablix 本地快速构建、质量门禁、容器编排与发布自动化 (justfile)
# 支持跨平台执行 (Windows PowerShell / Linux / macOS)
# ==============================================================================

set dotenv-load := true
set windows-shell := ["powershell.exe", "-NoLogo", "-Command"]

image_repo := env_var_or_default("CABLIX_IMAGE_REPO", "cablix-server")
image_tag  := env_var_or_default("CABLIX_IMAGE_TAG", "latest")
pg_user    := env_var_or_default("POSTGRES_USER", "cablix")
pg_db      := env_var_or_default("POSTGRES_DB", "cablix")

# 默认列出所有可用命令
default:
    @just --list

# ==============================================================================
# 1. 本地研发基础设施 (Docker Compose Dev)
# ==============================================================================

# 启动本地研发 PostgreSQL 17 (含 btree_gist 与 ltree 扩展)
dev-up:
    docker compose -f compose.dev.yml up -d postgres

# 启动全套研发环境 (PostgreSQL + Prometheus http_sd 联调 + Jaeger OTel 追踪)
dev-up-full:
    docker compose -f compose.dev.yml --profile monitoring --profile observability up -d

# 停止本地研发容器（保留数据卷）
dev-down:
    docker compose -f compose.dev.yml --profile monitoring --profile observability down

# 销毁并重置本地研发数据库卷（慎用）
dev-reset:
    docker compose -f compose.dev.yml --profile monitoring --profile observability down -v
    docker compose -f compose.dev.yml up -d postgres

# 查看本地研发容器日志
dev-logs:
    docker compose -f compose.dev.yml logs -f --tail=100

# 进入本地研发 PostgreSQL 交互式终端
db-psql:
    docker exec -it cablix-dev-postgres psql -U {{pg_user}} -d {{pg_db}}

# 执行数据库 Schema 迁移
db-migrate:
    cargo run -p cablix-server -- migrate

# ==============================================================================
# 2. 本地极速开发与热重载
# ==============================================================================

# 启动本地 cablix-server 服务端守护进程 (--role=all)
run-server:
    cargo run -p cablix-server -- run --role=all

# 启动 Dioxus 0.7 Web 前端亚秒级热补丁开发服务器 (dx serve)
run-web:
    dx serve --platform web --package cablix-app --hot-patch

# 在本地直接调用 cablix 客户端 CLI (示例: just cli trace gpu-01:eth0)
cli *ARGS:
    cargo run -p cablix-cli --bin cablix -- {{ARGS}}

# 在本地以 stdio 模式启动 MCP 服务（用于本地智能体调试）
mcp-stdio:
    cargo run -p cablix-cli --bin cablix -- mcp

# ==============================================================================
# 3. 代码质量与架构依赖隔离门禁 (CI Gates)
# ==============================================================================

# 代码格式化检查与自动修复
fmt:
    cargo fmt --all

# 严格模式静态检查 (Clippy)
lint:
    cargo clippy --workspace --all-targets -- -D warnings

# 运行全量单元与集成测试
test:
    cargo test --workspace

# 校验共享协议与拓扑算法核对 wasm32 目标的零 IO 纯净兼容性
check-wasm:
    cargo check -p cablix-protocol -p cablix-topology --target wasm32-unknown-unknown

# 校验架构红线：确保 cablix-cli 与 cablix-server 未混入图形/重型跨层依赖
check-isolation:
    cargo tree -p cablix-cli -e normal
    cargo tree -p cablix-server -e normal

# 提交前完整本地 CI 自检流水线
ci:
    cargo fmt --all -- --check
    just lint
    just check-wasm
    just test

# ==============================================================================
# 4. 生产二进制与多端前端编译打包
# ==============================================================================

# 构建生产级 Dioxus Web WASM 产物（含 wasm-split 路由分包）
build-web:
    dx build --release --platform web --package cablix-app

# 编译生产级服务端二进制 `cablix-server`
build-server:
    cargo build --release --locked -p cablix-server --bin cablix-server

# 编译生产级宿主平台客户端二进制 `cablix` (含 CLI + TUI + MCP)
build-cli:
    cargo build --release --locked -p cablix-cli --bin cablix

# 交叉编译零外部依赖 Linux musl 静态单文件 `cablix`（可直接拷入跳板机与装机 LiveCD）
build-cli-musl:
    cargo build --release --locked -p cablix-cli --bin cablix --target x86_64-unknown-linux-musl

# 打包 Dioxus 原生桌面端安装包
bundle-desktop:
    dx bundle --release --platform desktop --package cablix-app

# 一键构建全套本地生产发行产物 (Web + Server + CLI)
build-all: build-web build-server build-cli

# ==============================================================================
# 5. 容器镜像构建、生产部署与版本发布
# ==============================================================================

# 构建多阶段生产 Docker 镜像
docker-build tag=image_tag:
    docker build -f deploy/Dockerfile -t {{image_repo}}:{{tag}} .

# 启动生产环境单机编排 (自动先执行 cablix-migrate 再拉起 cablix-server)
prod-up:
    docker compose -f compose.prod.yml up -d

# 启动生产环境 API 与后台 Worker 读写分离部署模式
prod-up-split:
    docker compose -f compose.prod.yml --profile split-worker up -d

# 停止生产环境编排
prod-down:
    docker compose -f compose.prod.yml --profile split-worker down

# 查看生产服务实时运行日志
prod-logs:
    docker compose -f compose.prod.yml logs -f cablix-server

# 打版本标签并校验工作区清洁度 (示例: just release-tag v0.1.0)
release-tag VERSION: ci
    git tag -a {{VERSION}} -m "Release {{VERSION}}"
