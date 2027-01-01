# Cablix 架构设计与技术栈选型方案

- **项目名称**：Cablix
- **项目定位**：纯 Rust 技术栈重写的下一代基础设施唯一事实源（DCIM / IPAM / Network Source of Truth），对标并超越 [NetBox](https://github.com/netbox-community/netbox)
- **目标形态**：Web 端为主，平滑扩展桌面端（Windows / macOS / Linux）与移动端（iOS / Android），原生内置机房/机柜 3D 数字孪生视口与大规模网络拓扑自动生成引擎
- **文档版本**：v1.0（2027-01）

---

## 1. 背景痛点与核心设计目标

NetBox（Python / Django）确立了现代数据中心基础设施管理（DCIM）与 IP 地址管理（IPAM）的领域模型标准，但在大规模算力中心（IDC / AI 智算集群）与高并发自动化场景下存在以下结构性瓶颈：

1. **部署与运行时笨重**：生产部署强依赖 Python 运行时、Gunicorn/uWSGI、PostgreSQL、Redis 与 RQ Worker 多进程组合，升级时第三方 Python 插件极易因内部 ORM 变更而崩溃。
2. **大规模网络与链路计算性能受限**：跨多层配线架（Patch Panel）的跳线追踪依赖反规范化路径缓存表，大段 IPv4/IPv6 地址池的空闲子网分配与冲突校验在应用层开销较高。
3. **缺乏原生空间与拓扑可视化**：原生仅提供静态 2D 机柜立面表，无法表达机箱深度、前后风道、刀片/线卡槽位、0U PDU 及机柜间三维走线；网络拓扑依赖外部社区插件拼凑，在数百台交换机与数千条光纤的 Spine-Leaf / Clos 架构下极易卡顿或布局混乱。
4. **现场弱网巡检体验缺失**：屏蔽机房内往往无移动网络信号，纯 Web 服务端渲染架构无法支撑移动端离线查线、扫码核对与变更草稿暂存。

### Cablix 核心架构目标

- **职责清晰的双核心二进制交付**：服务端仅需 **`1 个静态编译的 cablix-server 二进制 + 1 个 PostgreSQL 实例`** 即可完整承载 API、Web UI、GraphQL、异步任务队列与配置模板渲染（零 Redis 强制依赖）；客户端与运维端统一收敛为 **`1 个极轻量的 cablix 二进制`**（集成声明式 CLI、跳板机 TUI 与 `cablix mcp` 子命令，零服务端数据库驱动与 Wasmtime 依赖）。
- **双引擎混合前端（DOM + WebGPU）**：以响应式 DOM 承载 80% 的高密度企业级表单、多维过滤表格与 URL 深层路由；以嵌入式 `wgpu` 硬件加速 `<canvas>` 承载 20% 的机房/机柜 3D 视口与万级节点网络拓扑图。
- **PostgreSQL 原生网络计算内核**：深度压榨 PostgreSQL `inet` / `cidr` / `macaddr` GiST 索引、`ltree` 空间树与 `WITH RECURSIVE` 单次往返物理跳线追踪。
- **一次编写，多端同构演进**：前后端共享强类型协议、校验逻辑与拓扑布局算法核（同时支持 Native 与 `wasm32`）；前端采用 **薄 UI 壳（`Dioxus 0.7`）+ 无头客户端内核（`cablix-client-core` + `rusqlite` WAL）**，通过单一 `dx` 工具链从 Web 平滑扩展至桌面端与 iOS/Android 现场离线巡检，并具备向 `Blitz` 原生 `wgpu` 渲染平滑演进的上限。
- **自动化与 AI 原生**：一等公民支持 REST（OpenAPI 3.1）、GraphQL（`DataLoader` 零 N+1 查询）、WebSocket 实时状态流、受限沙箱 WASI 插件及 MCP（Model Context Protocol）运维 Agent 接口。

---

## 2. 总体分层架构

### 2.1 为什么采用「DOM 宿主 + 嵌入式 WebGPU 画布」混合架构

若为了 3D 和拓扑图采用纯 GPU 即时模式 GUI（如全屏 `egui`），在 Web 端会丢失原生 DOM 文本选择、`Ctrl+F` 页内检索、大型数据表复制粘贴、浏览器表单自动填充与流畅的中文输入法（IME）体验；反之，若仅用 DOM/SVG 渲染 3D 机柜与数千节点的胖树（Fat-Tree）拓扑，DOM 节点破千后即会引发严重的重排抖动（Layout Thrashing）。

Cablix 将 CRUD 工作台与硬件加速图形视口在架构上解耦，并通过内存级强类型响应式信号（Signals / Channels）实时联动：

```mermaid
flowchart TB
    subgraph Client["跨端图形客户端运行时 (Dioxus Web WASM / Desktop / Mobile / Blitz)"]
        UI["响应式工作台宿主 (Dioxus 0.7 + dx components 无头组件)"]
        V3D["3D 机房与机柜视口 (裁剪版 Bevy 0.20 / wgpu)"]
        VTopo["双模拓扑渲染器 (SVG 矢量直出 / Vello GPU 2D)"]
        TopoCore["同构图算法核 (petgraph + Sugiyama / Barnes-Hut)"]
        LocalDB["客户端离线同步核 (cablix-client-core + rusqlite WAL)"]

        UI <-->|"双向响应式信号 / PickEvent"| V3D
        UI <-->|"选中联动 / 过滤图层"| VTopo
        TopoCore -->|"节点坐标与正交折线"| VTopo
        UI <--> LocalDB
    end

    subgraph TermAndAI["轻量客户端二进制: cablix (CLI + TUI + MCP)"]
        CLI["cablix 主命令 (apply / diff / trace / ip / rack --tui)"]
        McpCli["cablix mcp 子命令 (rmcp 3.17 stdio / HTTP Proxy)"]
        Agent["AI 运维 Agent / IDE (Claude Code / Cursor / 自研 Agent)"]
        CLI -->|"复用离线缓存与 API 客户端"| LocalDB
        McpCli -->|"复用认证态与离线快照"| LocalDB
        Agent <-->|"stdio / 本地会话"| McpCli
    end

    subgraph Server["服务端守护进程二进制: cablix-server (--role=all|api|worker)"]
        Gateway["多协议网关 (Axum HTTP/WS + Utoipa OpenAPI 3.1 + async-graphql)"]
        McpSrv["可选远端 MCP 路由 (共享 cablix-mcp 库 /mcp Streamable HTTP)"]
        Domain["领域内核 (DCIM / IPAM / Circuits / Tenancy / Changeset / Changelog)"]
        Worker["异步任务与事件总线 (Apalis Postgres Queue + Webhook)"]
        Template["配置渲染与插件沙箱 (Minijinja + Wasmtime WASI Component)"]

        Gateway --> Domain
        McpSrv --> Domain
        Domain --> Worker
        Domain --> Template
    end

    subgraph Storage["持久化存储层"]
        PG[("PostgreSQL 17+ (inet/cidr GiST + ltree + Recursive CTE + JSONB)")]
    end

    UI <-->|"REST / GraphQL / WebSocket"| Gateway
    CLI <-->|"REST / GraphQL (apply / diff / trace)"| Gateway
    Agent <-->|"Streamable HTTP + OAuth 2.1 / Token"| McpSrv
    LocalDB <-->|"增量快照与乐观锁合并"| Gateway
    Domain <-->|"SQLx 编译期校验 + SeaQuery 动态过滤"| PG
    Worker <-->|"FOR UPDATE SKIP LOCKED"| PG
```

---

## 3. 技术栈选型矩阵与定型决策

所有选型严格遵循**当前活跃维护、生产级稳定、纯 Rust 生态优先**原则，剔除已停止维护或生态萎缩的早期库。

### 3.1 跨端前端与图形渲染栈

| 架构分层 | 选定技术栈 | 版本基线 | 备选方案对比 | 核心选型理由 |
| :--- | :--- | :--- | :--- | :--- |
| **Web 与跨端 UI 宿主** | **`Dioxus` + `dx components`** | `dioxus 0.7.12`（平滑演进 `0.8`） | `Leptos 0.8 + Tauri 2`（Leptos 已转入轻量维护/功能冻结，且跨端需双工具链）；`egui 0.38`（不适合重表单主壳） | 全职团队持续高频维护；RSX + 细粒度 Signals 兼顾开发人体工学、亚秒级热补丁（Hot-Patching）与 `wasm-split` 路由级分包；官方无头组件库 `dx components` 可直接将源码拉入仓库定制（类似 `shadcn/ui`，规避第三方 UI 库断代风险）；单一 `dx` CLI 原生覆盖 Web、Desktop 与 iOS/Android，且桌面端未来可通过 `dioxus-native (Blitz)` 零 WebView 直接泵送 `wgpu` 3D 纹理。 |
| **机房与机柜 3D 引擎** | **裁剪版 `Bevy` (`wgpu`)** | `bevy 0.20` | 裸 `wgpu`（手写 PBR/拾取工作量过大）；`three-d`（生态较小） | 仅启用 `bevy_render`、`bevy_pbr`、`bevy_picking`、`bevy_gltf` 子插件。ECS 架构天然映射 `机房 -> 机柜 -> U位设备 -> 线卡槽位 -> 端口` 变换树；内置 GPU Instancing、PBR 光照与网格级射线拾取，Web 端走 WebGPU（自动兼容 WebGL2），桌面/移动端走 Vulkan/Metal/DX12。 |
| **网络拓扑算法核** | **`petgraph` + `rust-sugiyama`** | `petgraph 0.8+` / `rust-sugiyama 0.4` | 纯力导向库（无法保证交换机层级结构） | `petgraph::StableGraph` 前后端同构运行（支持编译至 `wasm32`）；针对 Clos / Spine-Leaf / 核心-汇聚-接入网络采用扩展 Sugiyama 分层布局锁定 `DeviceRole` 层高，针对 WAN / 自由互联采用 Barnes-Hut $O(N \log N)$ 力导向布局。 |
| **大规模拓扑 2D 渲染** | **响应式 `<svg>` + `Vello`** | `vello 0.12` / `bevy_vello 0.15` | 纯 HTML Canvas 2D | **双路径分级渲染**：$\le 300$ 节点直接用 Dioxus RSX 驱动响应式 `<svg>`，文字锐利且支持一键导出矢量架构图；$> 300$ 至万级节点（如千卡/万卡集群全光纤拓扑）切换至基于 `wgpu` Compute Shader 的 `Vello` 渲染管线，与 3D 视口共享 GPU 上下文并支持语义化缩放（LOD）。 |
| **命令行与跳板机 TUI** | **`clap` + `ratatui` + `tabled`** | `clap 4.5+` / `ratatui 0.30` | 纯脚本包装器（无声明式 Diff 与交互式立面图） | 一等公民 `kubectl` 风格声明式 CLI（`apply`/`diff`/`trace`/`ip alloc`），并在纯 SSH 跳板机环境下通过 `ratatui` 直接渲染双列 42U/48U 终端机柜立面图与交互式跳线追踪面板。 |

### 3.2 后端服务、存储、MCP 与扩展栈

| 架构分层 | 选定技术栈 | 版本基线 | 备选方案对比 | 核心选型理由 |
| :--- | :--- | :--- | :--- | :--- |
| **异步运行时与网关** | **`tokio` + `axum` + `tower`** | `tokio 1.x` / `axum 0.8` | `actix-web` | 与 Tower 中间件生态（限流、审计、OTel 追踪、CORS、压缩）无缝组合，WebSocket 与流式响应类型安全度最高。 |
| **API 契约与查询协议** | **`utoipa` + `async-graphql`** | `utoipa 5.x` / `async-graphql 7.x` | 纯 REST | `utoipa` 从 Rust 结构体自动派生 OpenAPI 3.1 文档与客户端 SDK；`async-graphql` 配合 `DataLoader` 解决 3D 机房与拓扑图一次性拉取 6 层嵌套资源时的 N+1 查询瀑布问题。 |
| **原生 MCP 智能体协议** | **`rmcp` (`rmcp-macros`)** | `rmcp 3.17+` (MCP `2026-07-28`) | OpenAPI 自动转 MCP（上下文极度膨胀） | 官方 Model Context Protocol Rust SDK，同时支持远端 **Streamable HTTP (`/mcp`)** 与本地 CLI **`stdio`** 双传输模式，提供高信息密度领域工具与「读直通、写暂存（Staged Changeset）」安全护栏。 |
| **数据库与 SQL 访问层** | **`PostgreSQL` + `sqlx` + `sea-query`** | `PG 17+` / `sqlx 0.8` / `sea-query 0.32+` | `SeaORM` / `Diesel` | PostgreSQL 原生 `inet`/`cidr` GiST 索引与 `WITH RECURSIVE` 不可替代；核心查询用 `sqlx` 保证编译期 SQL 校验与零 ORM 反射开销，多维动态筛选列表用 `sea-query` 类型安全拼接查询条件。 |
| **IP 前缀与网络原语** | **`ipnet` + `macaddr`** | `ipnet 2.x` | 手写整数转换 | 纯 Rust 高性能 IPv4/IPv6 CIDR 位运算、超网聚合（Supernetting）、子网切分与地址范围迭代，前后端共用。 |
| **后台队列与定时任务** | **`apalis` (`apalis-postgres`)** | `apalis 0.6+` | Redis + Sidekiq 类外部队列 | 基于 PostgreSQL `FOR UPDATE SKIP LOCKED` 实现持久化任务队列、指数退避重试与并发信号量背压，省去生产环境必须额外部署 Redis 的负担（超大规模下亦可按 feature 切换 `apalis-redis`）。 |
| **设备配置模板引擎** | **`minijinja`** | `minijinja 2.x` | `tera` | 100% 纯 Rust 实现，语法高度兼容 NetBox 存量 Jinja2 网络设备配置模板（SONiC / EOS / NX-OS / FortiOS），零 Python 依赖。 |
| **安全插件与自定义校验** | **`wasmtime` (Component Model)** | `wasmtime 27+` | 动态库 `.so`/`.dll`（内存不安全）或 `rhai` | 基于 WIT（WebAssembly Interface Types）定义强类型扩展点（Custom Validators、IP 分配策略、外部资产同步器），内存与 CPU 指令配额（Fuel）严格受控，插件崩溃绝不影响主服务。 |
| **认证、权限与可观测** | **`argon2` + `openidconnect` + `tracing`** | OpenTelemetry 原生 | 自研会话加密 | 原生支持本地 Argon2id、OIDC / OAuth 2.1、API Token（带细粒度 Scope 与过期时间）、基于对象属性的行级 RBAC，以及 OpenTelemetry Trace/Metrics 输出。 |
| **桌面/移动端离线内核** | **`rusqlite` (WAL 模式)** | `rusqlite 0.32+` | `sled` | 移动端/桌面端与 CLI 共享站点机柜、设备与跳线本地缓存快照，支持屏蔽机房断网检索、扫码对线与变更草稿本地落盘。 |

---

## 4. 核心子系统深度架构设计

### 4.1 机房与机柜 3D 数字孪生子系统 (`cablix-view3d`)

NetBox 社区存量 `devicetype-library` 包含数千款设备型号 YAML，但几乎没有现成的 `.glb` 三维美术模型。为确保开箱即用，Cablix 采用**「参数化程序建模（Procedural Mesh）兜底 + 重点机型 glTF 2.0 精细资产覆盖」**的双轨机制：

1. **物理空间三级坐标系契约**：
   - **机房坐标系（Room Grid）**：以可配置地板砖（默认 $600\text{mm} \times 600\text{mm}$）与冷/热通道朝向（`North/South/East/West`）定位机柜列（Rack Row）及头顶桥架（Overhead Cable Tray）/地板下走线槽高程。
   - **机柜坐标系（Rack Space）**：严格遵循 EIA-310 标准（宽度 $19\text{in} / 482.6\text{mm}$，单 U 高度 $44.45\text{mm}$，可配置总高度 $42\text{U} / 48\text{U} / 52\text{U}$ 与机柜深度 $1000\text{mm} / 1200\text{mm}$），独立建模前立柱（`Front`）、后立柱（`Rear`）及两侧 `0U` 垂直槽位（用于挂载智能 PDU 与垂直理线槽）。
   - **机箱与子槽位坐标系（Chassis & Bay Space）**：支持多 U 刀片机框或高密 GPU 节点（如 8U 机箱内嵌计算托盘与交换托盘）、模块化交换机线卡（`ModuleBay`）及端口面板二维偏移坐标。

2. **前后端/视口解耦的数据契约（严禁业务 UI 直接耦合 Bevy 版本）**：

```rust
use serde::{Deserialize, Serialize};
use uuid::Uuid;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum RackFace {
    Front,
    Rear,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Rack3DSnapshot {
    pub rack_id: Uuid,
    pub name: String,
    pub u_height: u8,             // 例如 42, 48
    pub depth_mm: u16,            // 例如 1000, 1200
    pub grid_pos_mm: [f32; 3],    // 在机房中的物理坐标 (x, y, z)
    pub rotation_deg: f32,        // 机柜朝向角度（对齐冷热通道）
    pub devices: Vec<MountedDevice3D>,
    pub cables: Vec<CableSpline3D>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MountedDevice3D {
    pub device_id: Uuid,
    pub label: String,
    pub u_position: u8,           // 起始 U 位 (1-indexed)
    pub u_span: u8,               // 占用 U 高 (支持 1U..16U)
    pub depth_mm: u16,            // 设备实际深度（区分半深交换机与全深服务器）
    pub face: RackFace,
    pub status: DeviceVisualState,
    pub power_watts: Option<u32>, // 用于渲染机柜功率与热力图层
    pub gltf_asset_url: Option<String>, // 若无则由引擎按尺寸+端口表程序化生成机箱网格
    pub ports: Vec<PortAnchor3D>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PortAnchor3D {
    pub port_id: Uuid,
    pub name: String,
    pub media_type: String,       // 例如 "OSFP-800G", "SFP28", "RJ45", "C13"
    pub local_offset_mm: [f32; 3],// 相对于设备前面板左下角的毫米偏移
    pub link_up: bool,
}

/// DOM 工作台向 3D Canvas 发送的控制指令
#[derive(Debug, Clone)]
pub enum Viewport3DCommand {
    LoadRoom(Vec<Rack3DSnapshot>),
    FlyToDevice { device_id: Uuid, face: RackFace },
    HighlightCablePath { cable_ids: Vec<Uuid> },
    SetOverlayMode(OverlayMode),  // 标准视图 / 功耗热力图 / U位碎片视图 / 链路状态视图
}

/// 3D Canvas 向 DOM 工作台回传的交互事件
#[derive(Debug, Clone)]
pub enum Viewport3DEvent {
    DeviceSelected(Uuid),
    PortPicked { device_id: Uuid, port_id: Uuid },
    EmptySlotClicked { rack_id: Uuid, u_position: u8, face: RackFace },
}
```

3. **性能与功耗红线（按需重绘与实例化批处理）**：
   - **零静态 GPU 空转**：关闭游戏引擎默认的 60/120 FPS 持续帧循环，采用事件/脏标记驱动（Reactive Rendering）——仅当鼠标轨道相机旋转缩放、射线拾取移动、过渡动画播放或收到 WebSocket 状态变更时才唤醒 `wgpu` 渲染一帧，静止查看表单时 GPU 占用率严格为 `0%`。
   - **GPU Instancing**：标准机柜导轨、盲板（Blanking Panel）、SFP/OSFP 笼子与状态 LED 采用实例化渲染，确保同屏 200+ 机柜、4000+ 台设备在集成显卡浏览器上保持 60 FPS 流畅交互。

---

### 4.2 跨配线架跳线追踪与多层网络拓扑子系统 (`cablix-topology`)

1. **单次往返物理跳线追踪（穿透 Patch Panel / 光纤配线架）**：
   在数据中心中，A 机柜服务器网卡往往经过 `跳线 1 -> 本柜配线架 FrontPort -> RearPort -> 主干光缆 -> 核心柜配线架 RearPort -> FrontPort -> 跳线 2 -> 交换机端口`。Cablix 不依赖易损坏的缓存路径字段，直接通过 PostgreSQL 递归 CTE 在毫秒内求解完整链路：

```sql
WITH RECURSIVE cable_trace AS (
    -- 起点：从指定设备接口出发
    SELECT
        0 AS hop,
        t.id AS termination_id,
        t.device_id,
        t.kind,            -- 'interface' | 'front_port' | 'rear_port' | 'circuit_term'
        t.cable_id,
        t.splice_peer_id,  -- 配线架内部 FrontPort <-> RearPort 映射关系
        ARRAY[t.id] AS visited_path
    FROM dcim_termination t
    WHERE t.id = $1

    UNION ALL

    -- 递推：沿物理跳线对端 (cable_id) 或配线架内部跳接 (splice_peer_id) 前进
    SELECT
        ct.hop + 1,
        next_t.id,
        next_t.device_id,
        next_t.kind,
        next_t.cable_id,
        next_t.splice_peer_id,
        ct.visited_path || next_t.id
    FROM cable_trace ct
    JOIN dcim_termination next_t ON (
        (ct.hop % 2 = 0 AND next_t.cable_id = ct.cable_id AND next_t.id <> ct.termination_id)
        OR
        (ct.hop % 2 = 1 AND next_t.id = ct.splice_peer_id)
    )
    WHERE NOT (next_t.id = ANY(ct.visited_path))
      AND ct.hop < 32
)
SELECT hop, termination_id, device_id, kind, cable_id
FROM cable_trace
ORDER BY hop ASC;
```

2. **多逻辑图层拓扑融合**：
   基于 `petgraph::StableGraph` 将同一批设备节点投影为可独立开关与叠加的四类视图：
   - **L1 物理走线视图**：展示包含配线架（Patch Panel）、光模块类型、线缆颜色/长度与衰减告警的真实物理链路。
   - **L2 交换视图**：折叠中间无源配线架，直连有效通信接口，叠加 LACP / Bond / MLAG 聚合束与 VLAN Trunk 标记。
   - **L3 路由与控制面视图**：叠加 VRF、子网网关、BGP Peer 会话关系及带外管理网（BMC / OOB Management）拓扑。
   - **AI Fabric / Rail 视图**：面向 RoCEv2 / InfiniBand 智算集群，按 `Pod -> Rail / Leaf -> Spine -> Core` 自动聚合多轨并行链路束，当某条聚合束存在降速或断链时以比例色带直观告警。

3. **双算法自动布局与双路径渲染**：
   - **分层网络（Spine-Leaf / Clos / 传统三层）**：采用扩展 `rust-sugiyama` 算法，支持由设备的 `topology_tier`（如 `Tier 0: Superspine`、`Tier 1: Spine`、`Tier 2: Leaf`、`Tier 3: Compute/Storage`、`Tier 4: OOB Switch`）强制锁定垂直层（Rank），仅执行重心法（Barycenter Heuristic）减少连线交叉，配合正交曼哈顿路由（Orthogonal Edge Routing）生成媲美手工绘制的标准架构图。
   - **自由互联网络（多站点 WAN / 园区网）**：在 Web Worker / 后台线程池中运行 Barnes-Hut 四叉树力导向布局，支持手动拖拽钉住（Pin）节点坐标并持久化保存为拓扑视图布局预设（Saved Layout）。
   - **分级渲染与矢量导出**：节点数 $\le 300$ 时默认使用响应式 `<svg>`，支持直接导出高清矢量 `.svg`；节点数 $> 300$ 或开启全网宏观测绘模式时，无缝切换至 `Vello` WebGPU 2D 画布，利用语义化缩放（Semantic Zoom）在远景聚合 Pod 节点，拉近时渐进渲染端口细节。

---

### 4.3 IPAM 高性能网络内核与不可变变更审计

1. **PostgreSQL 原生 CIDR/INET 计算**：
   - 地址前缀表（`ipam_prefix`）与 IP 地址表（`ipam_ip_address`）统一采用 `(vrf_id, prefix cidr)` 复合结构并建立 **`USING gist (vrf_id, prefix inet_ops)`** 索引。
   - 子网包含树（Parent/Child Prefixes）无需维护易失步的外键树层级，直接通过 `child.prefix << parent.prefix` 毫秒级动态命中索引；分配「下一个可用 IP / 子网」直接在单个序列化/行锁事务中结合 `ipnet` 差集运算原位完成，彻底杜绝并发自动化装机时的 IP 撞车。
2. **自定义字段（Custom Fields）与 JSON Schema 编译校验**：
   - 所有核心实体表保留 `custom_fields JSONB NOT NULL DEFAULT '{}'::jsonb` 列与 GIN 索引；服务端在内存中缓存编译后的 `jsonschema::Validator`，保证每次写入与 PATCH 操作具备微秒级强类型校验。
3. **事务级变更审计（Changelog）、变更集草稿（Changeset）与 Webhook 事务一致性**：
   - 引入轻量级 **变更集草稿（Staged Changeset）** 表：支持 CLI `diff/apply` 与 AI MCP Agent 提交带乐观锁基线版本的预变更提案，经人工或 CI 规则审批后在单事务内原子合并入主表。
   - 采用 Transactional Outbox 模式：每一次实体落盘在同一数据库事务中写入 `core_changelog`（记录操作人、`actor_type` 区分 `human / cli / mcp_agent`、TraceID、前后 JSON Diff 快照）与 `apalis` 任务队列表，确保**「数据落盘即必有审计、必不丢 Webhook」**。

---

### 4.4 声明式 CLI、跳板机 TUI 与内置 `mcp` 子命令 (`cablix`)

NetBox 长期缺乏官方一等公民 CLI，导致工程师在 SSH 跳板机排障或裸金属装机流水线中高度依赖零散的 Python 脚本。Cablix 将服务端守护进程与用户端命令行彻底拆分为两个职责纯净的二进制：**`cablix-server`**（服务端）与 **`cablix`**（客户端 CLI + TUI + `mcp` 子命令）。

由于 `cablix` 客户端二进制**完全剥离**了 PostgreSQL 数据库驱动（`sqlx`）、WASI JIT 引擎（`wasmtime`）与图形渲染引擎（`Bevy/wgpu`），静态编译（`musl`）后体积仅数 MB、毫秒级冷启动，可直接分发至工程师个人电脑、Linux 跳板机，甚至内置到裸金属装机 LiveCD 镜像中：

1. **`kubectl` 风格声明式 GitOps 与高频运维子命令**：
   - 支持将整座机房、单个机柜上架清单、Spine-Leaf 线缆矩阵或 VRF 子网规划编写为声明式 YAML/TOML 文件，通过 `diff` 与 `apply` 实现幂等收敛与物理冲突预检（如 U 位重叠、端口光模块速率不匹配、CIDR 地址段碰撞）：

```bash
# [服务端二进制 cablix-server] 数据库迁移与多角色服务启动
cablix-server migrate
cablix-server run --role=all --listen 0.0.0.0:8080

# [客户端二进制 cablix] 登录绑定远端实例上下文 (~/.config/cablix/config.toml)
cablix login --endpoint $CABLIX_ENDPOINT --token $CABLIX_TOKEN

# 声明式 GitOps：预览物理上架与跳线变更 Diff，校验通过后幂等提交（或生成待审批 Changeset）
cablix diff -f ./manifests/bkk1-pod01-racks.yaml
cablix apply -f ./manifests/bkk1-pod01-racks.yaml --changeset "BKK1 Pod01 扩容上架"

# 高频排障：单行命令穿透多层配线架打印完整物理跳线路径
cablix trace gpu-b04-01:eth0

# 自动化装机管道友好：原子申请下一个空闲 BMC IP 并输出纯 JSON
cablix ip alloc --vrf mgmt --prefix 10.64.16.0/20 --hostname gpu-b04-01 -o json

# 纯 SSH 跳板机无浏览器环境下，启动终端交互式双列 (Front/Rear) 42U 机柜立面与查线 TUI
cablix rack view BKK1-B04 --tui

# 断网进屏蔽机房前拉取站点离线快照至本地 rusqlite，现场离线查线或供本地 MCP 离线问答
cablix offline pull --site BKK1

# 启动内置 MCP 子命令（默认 stdio 协议直连 Claude Code / Cursor，亦支持 --offline 离线快照模式）
cablix mcp
cablix mcp --offline --site BKK1
```

2. **统一输出与管道规范**：
   - 所有查询与分配子命令原生支持 `-o table`（默认自适应终端宽度彩色表格）、`-o json`、`-o yaml`、`-o csv`，退出码严格区分网络超时、鉴权失败、资源未命中与物理校验冲突，可直接嵌入 Shell / Ansible / CI 流水线。

---

### 4.5 原生 MCP（Model Context Protocol）智能运维子系统 (`cablix-mcp`)

若直接将传统 CMDB 的数百个底层 REST CRUD 接口机械转换为 MCP Tools，会导致大模型上下文被海量冗余 JSON 字段撑爆（单台 64 口交换机的接口列表即可耗尽数万 Token），且多跳查询延迟极高、写操作缺乏安全边界。Cablix 基于官方 **`rmcp 3.17`（符合 MCP `2026-07-28` 稳定规范）** 构建独立的 `crates/cablix-mcp` 核心库，通过抽象 `CablixBackend` Trait 同时服务于 `cablix` CLI 与 `cablix-server`（**无需单独维护第三个 MCP 二进制**）：

1. **主推 CLI 内置集成 + 服务端可选挂载的双模拓扑**：
   - **CLI 内置子命令（`cablix mcp`，默认 `stdio`）**：日常个人开发、IDE（Claude Code / Cursor）与跳板机 Agent 的首选接入方式。直接复用 `cablix login` 保存的凭据连接远端 `cablix-server`，且支持 `--offline` 直接基于本地 `rusqlite` 缓存快照提供断网 MCP 查询能力。
   - **服务端可选直连路由（`cablix-server` 挂载 `/mcp` Streamable HTTP）**：在服务端复用同一套 `cablix-mcp` 工具定义直连 `cablix-core`（可通过 `--enable-mcp-http` 开关控制），支持 OAuth 2.1 / Scope Token，方便云端多租户 Agent 平台或外部知识库免安装 CLI 直接远程调用。

2. **高信息密度复合工具集（拒绝机械暴露底层 CRUD，Token 消耗降低 80%+）**：
   - **MCP Resources（按需挂载上下文）**：
     - `cablix://sites/{site}/overview`：站点机房布局、机柜总数、电力与子网水位紧凑摘要；
     - `cablix://racks/{rack}/elevation`：专为 LLM 阅读优化的紧凑型 42U/48U 立面占用与空闲区间表；
     - `cablix://schemas/custom-fields`：当前实例所有自定义扩展字段的 JSON Schema 定义。
   - **MCP Tools（围绕运维意图聚合）**：
     - `search_infrastructure`：跨设备、IP、MAC、序列号（SN）、光模块与跳线标签的全局语义/精确混合检索；
     - `trace_connectivity`：单次调用穿透配线架返回端到端物理跳线链、光模块型号、L2 VLAN 及对端交换机 BGP/LLDP 状态；
     - `inspect_rack_capacity`：输入目标设备的 U 高、深度、风道方向与额定功率，直接返回满足上架条件的候选机柜与连续空闲 U 位；
     - `analyze_blast_radius`：直接调用 `cablix-topology` 的 `petgraph` 连通性与割点算法，评估指定交换机、配线架或 PDU 下线维护时受影响的单归属（Single-Homed）服务器与业务范围；
     - `render_device_config`：调用内置 `minijinja` 引擎并结合设备实时端口/IP 事实数据，渲染预览目标交换机或裸金属网络配置；
     - `propose_changeset`：提交批量资产上架、跳线变更或 IP 分配提案。

3. **AI 写操作安全红线：「读直通、写暂存（Read-Direct, Write-Staged）」**：
   - **强制预检（Dry-Run）**：所有变更操作先经核心校验器执行完整物理与网络约束检查（U 位碰撞、端口占用、IP 重叠、必填 Custom Fields Schema），返回精确的结构化冲突报告与变更前后 Diff。
   - **Human-in-the-Loop 审批闭环**：生产环境下，MCP Token 默认授予 `mcp:read` + `mcp:stage` 权限（不授予直接覆写主分支的 `write:direct` 权限）。Agent 调用 `propose_changeset` 后仅生成待审批变更集草稿并返回 Web 对比链接与 CLI 审批指令（`cablix changeset approve <id>`），经工程师一键确认后方可原子生效，且审计日志永久留存 Agent 会话指纹。

---

### 4.6 原生运维生态联动：Ansible 动态清单与 Prometheus 监控闭环

在 NetBox 生态中，对接 Ansible（`nb_inventory`）与 Prometheus（第三方 `netbox-plugin-prometheus-sd`）存在两大痛点：**外部插件容易随主版本升级断裂**，且**数千台设备规模下高频轮询会导致 Python ORM 产生数秒级的分页拼装风暴**。Cablix 将这两项能力下沉为服务端与 CLI 的**零插件原生内置引擎**，并基于 `changelog_seq` 游标实现内存态零拷贝快照缓存：

1. **Ansible 原生联动（服务端高速端点 + CLI 零依赖可执行清单）**：
   - **双通道 Dynamic Inventory**：
     - **CLI 直接作为 Ansible Inventory 脚本（零 `pynetbox` 依赖）**：在 Ansible 中直接指定 `ansible-playbook -i "cablix ansible-inventory --site bkk1" site.yml`（完整兼容 `--list` 与 `--host <name>` 协议）；
     - **服务端直出端点**：`GET /api/v1/integrations/ansible/inventory?site=bkk1&role=gpu-node&status=active`，在 Rust 侧单次查询生成标准 `{ "_meta": { "hostvars": { ... } } }` 结构，自动按 `site_*`、`rack_*`、`role_*`、`tenant_*`、`tag_*` 生成主机组，并将层级合并后的 **`Config Context`（含网关、BGP ASN、VLAN、BMC IP、自定义字段）直接注入 `hostvars`**。
   - **状态回写闭环**：Ansible Playbook 完成裸金属装机、固件升级或交换机刷机后，可直接调用 `cablix apply` 或幂等 PATCH API 将设备状态从 `staging / provisioning` 原子切换为 `active`，并回写实际采集的序列号与 OS 内核版本。

2. **Prometheus / VictoriaMetrics 双向监控闭环（服务发现 + 容量指标 + 3D 实时态势染色）**：
   - **原生 `http_sd_configs` 高速服务发现端点**：
     - 内置 `GET /api/v1/integrations/prometheus/targets?exporter=node|ipmi|snmp|dcgm|blackbox&site=bkk1`，无需任何第三方插件即可供 Prometheus `http_sd_configs` 每 15s~30s 直接拉取。
     - 自动注入全套拓扑与物理空间元标签：`__meta_cablix_site`、`__meta_cablix_rack`、`__meta_cablix_u_position`、`__meta_cablix_device_role`、`__meta_cablix_device_type`、`__meta_cablix_primary_ip`、`__meta_cablix_oob_ip`（BMC 带外 IP，专供 `ipmi_exporter` / Redfish 采集）、`__meta_cablix_tenant` 及白名单自定义标签。
     - **基于 `changelog_seq` 的内存快照加速**：只要 CMDB 资产未发生变更，服务端直接命中序列化好的内存 Bytes 缓冲区并配合 `ETag` 返回，万级监控目标轮询耗时 `< 1 ms`，数据库负载为零。
   - **Cablix 自身与基础设施容量 `/metrics` 暴露**：
     - 原生输出 OpenMetrics 指标：除 HTTP/GraphQL 延迟与 `apalis` 队列积压外，直接导出**业务容量水位指标**（如 `cablix_ipam_prefix_utilization_ratio{vrf,prefix}`、`cablix_dcim_rack_u_utilization_ratio{site,rack}`、`cablix_dcim_rack_power_allocated_watts{site,rack}`），让 Prometheus 可直接配置「管理网段剩余 IP 不足 10%」或「机柜规划功率超阈值」告警。
   - **实时遥测与告警反向驱动 3D 机房与拓扑染色（事实源与时序库严格边界分离）**：
     - **不污染事实表原则**：高频变化的 CPU/GPU 实时功耗、进风口温度、光模块收发光衰（dBm）**绝不写入 PostgreSQL 事实表与 `core_changelog`**。
     - `cablix-server` 内置轻量内存态 `TelemetryOverlayStore`：一方面接收 **Alertmanager Webhook** 推送的活跃故障告警，另一方面支持按需只读代理查询外部 Prometheus / VictoriaMetrics（PromQL），通过 WebSocket 将实时功耗热力、端口 Down 闪烁与光衰越限告警直接叠加在 Web 端 **3D 机柜数字孪生视口** 与 **网络拓扑连线** 上，实现「静态规划事实源 + 动态运行态监控」同屏排障。

---

## 5. 二进制产物划分与 Cargo Workspace 工程目录

### 5.1 交付产物矩阵（Binary Artifacts）

| 二进制 / 产物名称 | 对应入口工程 | 运行位置 | 依赖特征与职责边界 |
| :--- | :--- | :--- | :--- |
| **`cablix-server`** | `apps/cablix-server` | 服务端容器 / 物理机 | 服务端唯一守护进程（`run` / `migrate` / `healthcheck`），内嵌 `axum`、PostgreSQL `sqlx`、`apalis`、`minijinja`、`wasmtime` 插件宿主、Ansible/Prometheus 原生集成端点、静态 Web 前端资源及可选 `/mcp` HTTP 路由。 |
| **`cablix`** | `apps/cablix-cli` | 工程师终端 / 跳板机 / Ansible 控制机 / LiveCD | 客户端唯一命令行工具，内置声明式 CRUD/GitOps、`ansible-inventory` 动态清单输出、跳板机 `ratatui` TUI、离线 `rusqlite` 同步及 **`cablix mcp` 子命令**；**零服务端 DB 驱动、零 Wasmtime、零 WGPU 依赖**，极小体积静态分发。 |
| *(Web 前端 WASM 包)* | `apps/cablix-app` (`dx build --platform web`) | 浏览器（由 `cablix-server` 托管） | Dioxus 主工作台 WASM 首屏包 + `wasm-split` 按路由懒加载的 3D 机房/大规模拓扑 WebGPU 分包。 |
| *(后续跨端安装包)* | `apps/cablix-app` (`dx bundle --platform desktop/ios/android`) | Windows / macOS / Linux / iOS / Android | Phase 4 基于同一套 `Dioxus` 代码产出的原生桌面端与移动端现场巡检 App（不参与服务端或跳板机命令行部署）。 |

### 5.2 Cargo Workspace 目录结构

为防止 `Bevy` / `wgpu` 庞大的图形依赖拖慢 `cablix-server` 与 `cablix` CLI 的增量编译，并坚持**「薄 UI 壳」原则**将状态通信与 UI 框架解耦，仓库严格按职责边界划分为以下 Workspace 结构：

```text
cablix/
├── Cargo.toml                  # Workspace 根配置：统一锁死依赖版本与编译 Profile
├── Dioxus.toml                 # Dioxus 跨端构建、资源打包与 wasm-split 路由分包配置
├── justfile                    # 跨平台本地快速开发、架构隔离检查、容器构建与发布任务集
├── compose.dev.yml             # 本地研发编排 (PostgreSQL 17 + 可选 Prometheus / Jaeger 联调)
├── compose.prod.yml            # 生产高安全编排 (独立迁移 Job、只读容器根文件系统、Worker 可选分离)
├── deploy/
│   ├── Dockerfile              # 多阶段纯 Rust 生产构建镜像 (cargo-chef + Dioxus Web + Slim Runtime)
│   ├── cablix.example.toml     # 服务端配置模板
│   ├── postgres/               # PostgreSQL 初始化脚本 (自动开启 btree_gist 与 ltree)
│   └── prometheus/             # Prometheus http_sd 服务发现与自监控联调配置
├── docs/
│   ├── ARCHITECTURE.md         # 架构设计与技术选型规范（本文档）
│   ├── UI_DESIGN.md            # UI/UX 三栏工作台、2D/3D/拓扑交互手势与视觉 Token 规范
│   └── DEVELOPMENT_PLAN.md     # M0 ~ M6 分阶段开发计划与验收标准
├── migrations/                 # SQLx 数据库迁移脚本 (PostgreSQL 17+)
├── crates/
│   ├── cablix-protocol/        # [no-io, wasm32 兼容] 共享 DTO、声明式 Manifest 模型、校验器、OpenAPI Schema
│   ├── cablix-topology/        # [no-io, wasm32 兼容] petgraph 链路推导、爆炸半径分析、Sugiyama 与力导向布局
│   ├── cablix-core/            # [服务端领域层] SQLx + SeaQuery 存储、IPAM 分配器、递归跳线、Changeset、RBAC、审计
│   ├── cablix-mcp/             # [MCP 协议抽象层] 基于 rmcp 3.17 的意图工具集定义（供 cablix CLI 与 cablix-server 复用）
│   ├── cablix-plugin-host/     # [服务端扩展层] WIT 接口契约、wasmtime Component Model 沙箱与 Minijinja 引擎
│   ├── cablix-api/             # [服务端路由层] Axum REST、GraphQL、Prometheus http_sd、Ansible Inventory、Apalis 任务
│   ├── cablix-client-core/     # [跨端无头客户端] 零 UI 依赖：HTTP/WS 客户端、Manifest Diff 引擎、rusqlite WAL 离线同步
│   ├── cablix-view3d/          # [图形隔离层] 裁剪版 Bevy 0.20 + Vello 机房/机柜 3D 视口与万级拓扑 GPU 画布
│   └── cablix-ui/              # [薄 UI 组件层] Dioxus 0.7 RSX 组件库、本地化 dx components 无头原语、SVG 拓扑视图
└── apps/
    ├── cablix-server/          # -> 编译产出 `cablix-server` 二进制 (服务端守护进程与数据库迁移)
    ├── cablix-cli/             # -> 编译产出 `cablix` 二进制 (CLI + TUI + `ansible-inventory` + `cablix mcp`)
    └── cablix-app/             # -> Dioxus 统一跨端宿主入口 (Web WASM 生产包 / Phase 4 Desktop & Mobile 安装包)
```

### 5.3 编译提速与产物体积优化基线

```toml
# 根 Cargo.toml 关键优化配置策略示例
[profile.dev.package."bevy*"]
opt-level = 2          # 开发期给图形底层开启二级优化，保证 Debug 模式下 3D 视口依然满帧且主业务代码极速增量编译

[profile.dev.package."wgpu*"]
opt-level = 2

[profile.wasm-release]
inherits = "release"
opt-level = "z"        # 面向 Web 端的 WASM 极小体积优化，配合 Dioxus wasm-split 按路由懒加载 3D 分包
lto = true
codegen-units = 1
```

> **二进制与前端薄壳隔离红线**：
> 1. `cablix`（CLI）绝不反向依赖 `cablix-core`、`cablix-plugin-host`、`cablix-ui` 或 `cablix-view3d`，保证客户端无 Postgres/Wasmtime/WGPU 体积膨胀，秒级静态编译为纯 `musl` 单文件。
> 2. `cablix-ui` 保持为纯粹的 **薄 UI 展示层**：所有网络状态机、离线缓存与校验全部下沉在 `cablix-client-core`，无头交互组件源码通过 `dx components` 直接归档在仓库内，彻底免疫外部第三方 UI 组件库断更风险。
> 3. Web 端利用 Dioxus `wasm-split` 实现路由级代码分割：首屏进入表格/表单工作台时仅加载基础 UI WASM 包；仅当用户切入「3D 机房/机柜视图」或「超大规模 GPU 拓扑视图」时才异步懒加载 `cablix-view3d` 分包。

---

## 6. 分阶段演进路线图 (Roadmap)

### Phase 1：核心数据底座、声明式 CLI 与高密度 Web 工作台（MVP）
- 完成 Cargo Workspace 初始化、PostgreSQL 核心表迁移（Regions / Sites / Locations / Racks / DeviceTypes / Devices / Interfaces / Cables / VRFs / Prefixes / IPAddresses / VLANs / Changesets / Changelog）。
- 基于 `axum` + `sqlx` + `sea-query` + `utoipa` + `async-graphql` 跑通 `cablix-server` 守护进程、RBAC 认证与高频 IPAM 自动分配 API。
- **同步交付核心 CLI（`cablix apply / diff / ip alloc`）** 与 **内置 MCP 子命令（`cablix mcp`）**，作为开发期批量导入 NetBox `devicetype-library`、自动化测试与 AI 辅助运维的第一抓手。
- 基于 **`Dioxus 0.7`（`v0.7.12`）+ `dx components` 无头组件原语** 构建 Web 管理工作台、全局快捷键搜索（`Cmd/Ctrl + K`）、高密度过滤表格、Changeset Diff 审批页及标准 2D 机柜立面编辑器。

### Phase 2：跨配线架跳线追踪、双模网络拓扑与跳板机 TUI
- 实现 `WITH RECURSIVE` 端到端光纤/网线跳线追踪（支持 FrontPort / RearPort / Patch Panel / Circuit），交付 CLI `cablix trace` 与 `ratatui` 终端机柜立面 TUI（`cablix rack view --tui`）。
- 落地 `cablix-topology`，打通 L1/L2/L3/Fabric 拓扑推导、爆炸半径割点分析（接入 MCP `analyze_blast_radius` 工具）、Spine-Leaf `rust-sugiyama` 分层正交自动布局与矢量架构图一键导出。
- 接入 WebSocket 实时状态推送与 `Vello` 大规模集群拓扑渲染模式。

### Phase 3：原生机房与机柜 3D 数字孪生视口
- 落地 `cablix-view3d`（裁剪版 `Bevy 0.20` 按需重绘引擎），实现基于 `DeviceType` U 高、深度与端口表的**程序化机箱 3D 自动建模**，以及重点设备 `.glb` 模型挂载。
- 实现机房冷热通道布局视图、单机柜正背面推拉抽检、三维端口射线拾取、3D 样条曲线跳线高亮及机柜功耗/U位余量热力图叠加。

### Phase 4：配置渲染、安全插件沙箱与桌面/移动离线巡检端
- 集成 `apalis-postgres` Webhook 队列、`minijinja` 网络配置模板渲染（同时暴露为 CLI 与 MCP 工具）以及 `wasmtime` WASI 插件沙箱。
- 基于 **`Dioxus` 跨端构建（`dx bundle --platform desktop/ios/android`，并按成熟度接入 `dioxus-native / Blitz` 原生 `wgpu` 渲染）+ `cablix-client-core` (`rusqlite` WAL)** 交付桌面端与移动端现场巡检 App，支持屏蔽机房离线查线、扫码定位 3D U 位及出机房增量同步。
