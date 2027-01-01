# Cablix 分阶段开发计划与实施路线图

- **项目名称**：Cablix
- **关联架构文档**：`docs/ARCHITECTURE.md`
- **技术基线**：`Rust 2024 Edition` · `PostgreSQL 17+` · `Axum 0.8` · `SQLx 0.8` · `Dioxus 0.7 (v0.7.12)` · `Bevy 0.20` · `Vello 0.12` · `rmcp 3.17` · `Ratatui 0.30`
- **交付产物**：`cablix-server`（服务端守护进程）、`cablix`（轻量静态 CLI + TUI + `mcp` 子命令）、`cablix-app`（Dioxus Web WASM 及桌面/移动端应用）
- **文档版本**：v1.0（2027-01）

---

## 1. 总体迭代策略与工程红线

### 1.1 核心演进哲学

重写 NetBox 体量的基础设施事实源（DCIM / IPAM），最忌讳「一次性铺开所有表结构与 3D 界面导致长期无法闭环可用」。Cablix 采用**「协议与网络存储内核先行 $\rightarrow$ CLI / MCP 率先打通自动化数据灌入 $\rightarrow$ Web 2D 高密度工作台 $\rightarrow$ 拓扑与 3D 视口模块化挂载 $\rightarrow$ 插件与跨端离线闭环」**的渐进式路线：

1. **CLI 与 MCP 前置驱动研发（Dogfooding First）**：在 M1/M2 优先交付 `cablix apply/diff` 与 `cablix mcp`，使得在 Web 复杂表单尚未全部完工前，研发团队即可一键导入 NetBox 社区数千款 `devicetype-library` 设备型号 YAML，批量生成「200 机柜 + Spine-Leaf / AI 智算集群」全量仿真拓扑压测数据，并通过 AI Agent 直接做端到端接口回归验证。
2. **图形视口沙盒化并行推进**：`cablix-topology`（图算法）与 `cablix-view3d`（Bevy 3D 引擎）仅依赖 `cablix-protocol` 中的纯数据结构快照（`Rack3DSnapshot` / `TopologyGraphDto`），可在独立示例工程中基于 Mock 快照并行研发与调优帧率，成熟后像积木一样嵌入 Dioxus 路由页面。
3. **存量 NetBox 平滑迁移兼容**：内置 NetBox 模型导入器（支持设备型号库 YAML 及存量 NetBox API / 数据库导出快照转换），降低真实生产机房从 NetBox 切换至 Cablix 的迁移阻力。

### 1.2 阶段演进依赖关系图

```mermaid
flowchart LR
    M0["M0: Workspace 基建\n与共享协议底座"] --> M1["M1: PG 网络存储内核\ncablix-server + 核心 CLI"]
    M1 --> M2["M2: Dioxus 0.7 Web 工作台\n2D 机柜立面 + cablix mcp"]
    M1 --> M3["M3: 递归跳线追踪\n双模网络拓扑 + 跳板机 TUI"]
    M0 -->|"基于快照契约独立沙盒并行"| V3DBox["3D 视口原型预研\n(cablix-view3d)"]
    M2 --> M4["M4: 机房/机柜 3D 数字孪生\n参数化建模 + 端口样条跳线"]
    M3 --> M4
    V3DBox --> M4
    M2 --> M5["M5: Apalis Webhook + Minijinja\n配置渲染 + WASI 插件沙箱"]
    M4 --> M6["M6: Dioxus 桌面/移动端\nrusqlite 屏蔽机房离线巡检"]
    M5 --> M6
```

### 1.3 全局质量与性能门禁（Definition of Done）

每个里程碑合入主干前必须通过以下自动化 CI 检查：

- **依赖隔离门禁**：
  - `cargo tree -p cablix-cli` 与 `cargo tree -p cablix-server` 严禁出现 `bevy`、`wgpu`、`vello`、`dioxus-web`；
  - `cargo tree -p cablix-cli` 严禁出现 `sqlx-postgres`、`wasmtime`、`axum`（确保客户端静态 `musl` 二进制体积 `< 12 MB`）；
  - `cargo check -p cablix-protocol -p cablix-topology --target wasm32-unknown-unknown` 必须零警告通过。
- **核心性能基线**：
  - **IPAM 分配延迟**：10 万级已分配 IP 规模下，从 `/16` 地址池原子分配下一个空闲 IP 或 `/28` 子网 P99 `< 5 ms`；
  - **物理跳线追踪**：跨 16 层配线架（32 跳以内）端到端 `Cable Trace` P99 `< 10 ms`；
  - **Web 首屏体积**：进入常规表格/表单路由时，首屏核心 WASM（Brotli 压缩后）`< 400 KB`，`cablix-view3d` 必须通过 `wasm-split` 在进入 3D/GPU 拓扑路由时才异步加载；
  - **GPU 功耗红线**：3D 机房与 GPU 拓扑画布在无相机交互、无动画、无实时数据帧变更时，持续 GPU 占用率必须降至 `0%`。

---

## 2. 分阶段详细开发计划（M0 ~ M6）

---

### Phase 0 (M0)：Workspace 工程基建、协议底座与研发流水线

- **预计周期**：1 ~ 1.5 周
- **核心目标**：跑通双二进制 + Dioxus Web WASM 的完整构建、迁移、静态检查与测试骨架，确立前后端共享协议规范。
- **涉及模块**：根 `Cargo.toml`、`Dioxus.toml`、`crates/cablix-protocol`、`apps/cablix-server`、`apps/cablix-cli`、`apps/cablix-app`

#### 详细任务清单
1. **Workspace 与构建配置**：
   - 初始化全部子 Crate 目录与统一依赖版本锁（`[workspace.dependencies]`），配置 `[profile.dev.package."bevy*"]` 二级优化与 `[profile.wasm-release]` 体积优化。
   - 配置 `apps/cablix-cli/Cargo.toml` 的 `[[bin]] name = "cablix"` 与 `apps/cablix-server/Cargo.toml` 的 `[[bin]] name = "cablix-server"`。
   - 配置 `rustfmt.toml`、`clippy.toml`（禁用生产路径中的裸 `unwrap()`）及 GitHub Actions / 本地 `justfile` 一键验证脚本。
2. **基础协议原语 (`cablix-protocol`)**：
   - 定义时间有序的 `UUIDv7` 强类型实体 ID 包装宏（例如 `SiteId`、`RackId`、`DeviceId`、`TerminationId`、`PrefixId`，在编译期杜绝不同资源 ID 混传，同时提升 PostgreSQL B-Tree 索引顺序写入性能）。
   - 定义统一分页响应（Cursor & Offset 双支持）、标准过滤查询算子、RFC 9457 标准错误响应结构（区分校验冲突、乐观锁版本不匹配、权限拒绝）。
   - 定义通用 `CustomFields` 值类型、乐观锁 `version: i32` 字段规范与基础网络值类型（封装 `ipnet::IpNet`、MAC 地址、U 位编号 `RackUnit`、风道方向 `Airflow`）。
3. **服务端与 CLI 最小闭环**：
   - `cablix-server` 接入 `clap`（`run` / `migrate`）、`figment` 或 `toml` 配置加载、OpenTelemetry `tracing` 结构化日志、`sqlx` 连接池与 `/healthz` 探针。
   - `cablix` CLI 接入配置文件管理（`~/.config/cablix/config.toml` 多环境 Context 切换）与版本握手检查（`cablix version`）。

#### M0 验收标准（DoD）
- `cablix-server migrate` 能自动连接本地测试 PostgreSQL 初始化基础元数据表；`cablix-server run` 启动 HTTP 服务；`cablix version` 能同时打印客户端与远端服务端版本信息；`dx build --platform web` 能成功编译空白工作台外壳并由 `cablix-server` 静态托管访问。

---

### Phase 1 (M1)：DCIM / IPAM 核心存储内核、多协议 API 与声明式 CLI

- **预计周期**：3 ~ 4 周
- **核心目标**：落地核心数据模型、PostgreSQL 原生网络查询、REST + GraphQL API、事务级审计与 `kubectl` 风格声明式 CLI，实现无 UI 状态下的完整资产与 IP 自动化管理。
- **涉及模块**：`migrations/`、`crates/cablix-core`、`crates/cablix-api`、`crates/cablix-client-core`、`apps/cablix-server`、`apps/cablix-cli`

#### 详细任务清单
1. **核心数据库 Schema 与索引迁移 (`migrations/`)**：
   - **空间与租户域**：`tenancy_tenant_group`、`tenancy_tenant`；`dcim_region`、`dcim_site`、`dcim_location`（引入 PostgreSQL `ltree` 扩展存储层级路径，实现单条索引扫描聚合整栋楼或整个区域的机柜/功率统计）。
   - **机柜与设备型号域**：`dcim_rack`（U 高、宽度、深度 mm、前后立柱间距、机房网格坐标 `grid_x/grid_y`、朝向角、额定功率预算 W）；`dcim_manufacturer`、`dcim_device_role`（含 `topology_tier` 默认拓扑层级）、`dcim_device_type`（含 U 高、深浅、风道、子槽位模板、端口模板与可选 `gltf_asset_path`）。
   - **设备实例与统一端点域**：`dcim_device`（含机柜 U 位唯一性与防重叠排除约束 `EXCLUDE USING gist`！利用 PostgreSQL `int4range` 在数据库引擎层硬性阻止同一机柜同一立面 U 位重叠上架）、`dcim_module_bay`、`dcim_device_bay`、`dcim_termination`（统一建模网卡接口、前后配线架端口、电源口与串口）。
   - **IPAM 核心域**：`ipam_vrf`（含 Route Distinguisher `rd`）、`ipam_vlan_group`、`ipam_vlan`、`ipam_prefix`、`ipam_ip_address`（建立 `USING gist (vrf_id, prefix inet_ops)` 索引）。
   - **安全、变更集与审计域**：`auth_user`（Argon2id）、`auth_api_token`（含前缀标识与细粒度读写/暂存 Scope）、`core_changeset`（`draft | approved | applied | rejected`，保存操作列表与基线版本号）、`core_changelog`（不可变前后快照与 JSON Diff）与 Custom Fields 定义表（带内存中预编译 `jsonschema` 校验缓存）。
2. **高性能领域服务 (`cablix-core`)**：
   - **并发安全 IPAM 分配器**：实现 `allocate_next_ip` 与 `allocate_next_prefix`（在数据库事务锁保护下，通过 GiST 子网查询与 `ipnet` 区间差集毫秒级返回可用地址，支持跳过网关位与保留地址）。
   - **动态组合过滤构建器**：封装 `sea-query` 通用过滤层，支持按站点、角色、标签、状态、自定义 JSONB 字段及 CIDR 包含关系（`?within=10.64.0.0/16`）做高性能分页查询。
   - **Transactional Outbox 审计写入器**：封装领域事务上下文 `TxContext`（强制携带 `Actor` 身份与 `TraceId`），所有写操作自动在同一事务内记录 `core_changelog`。
3. **REST (OpenAPI 3.1) 与 GraphQL 网关 (`cablix-api`)**：
   - 基于 `axum` + `utoipa` 暴露标准 REST 接口与 `/api/openapi.json`；
   - 基于 `async-graphql` + `DataLoader` 暴露深度关联查询树（单次请求无 N+1 拉取 `Site -> Racks -> Devices -> Terminations -> IPs`）。
4. **声明式 CLI 与型号导入器 (`cablix-client-core` & `cablix`)**：
   - 实现 `cablix import devicetypes <path>`：兼容解析上游 NetBox `devicetype-library` 的 YAML 文件并批量入库。
   - 实现声明式 Manifest 引擎：`cablix diff -f manifest.yaml`（对比远端状态，彩色高亮新增/修改/冲突项）与 `cablix apply -f manifest.yaml [--stage]`（直接生效或创建待审批 `Changeset`）。
   - 实现高频子命令：`cablix get/describe <resource>`、`cablix ip alloc`、`cablix changeset list/show/approve`（全部支持 `-o table|json|yaml|csv`）。

#### M1 验收标准（DoD）
- 成功导入 500+ 款真实 NetBox `devicetype-library` 设备型号 YAML 无报错；
- 50 个并发协程同时对同一 `/22` 子网执行 `cablix ip alloc`，零重复 IP、零死锁，P99 `< 5 ms`；
- 在同一机柜同一立面故意提交 U 位重叠的两台 2U 服务器时，数据库 `int4range` GiST 排除约束与领域预检均能精准拦截并返回冲突设备详情。

---

### Phase 2 (M2)：`Dioxus 0.7` 高密度 Web 工作台与内置 `cablix mcp` 智能体闭环

- **预计周期**：3 ~ 4 周
- **核心目标**：交付可投入日常生产使用的 Web 管理前端（含 2D 交互式机柜立面编辑器与变更集审批台），并同步打通 `cablix mcp` 供 AI 运维 Agent 安全接入。
- **涉及模块**：`crates/cablix-ui`、`apps/cablix-app`、`crates/cablix-mcp`、`apps/cablix-cli`

#### 详细任务清单
1. **企业级无头组件库本地化 (`cablix-ui`)**：
   - 使用 `dx components` 将基础无头可访问性原语（Dialog、Popover、Combobox/Select、Tabs、Tooltip、Toast）归档至 `crates/cablix-ui/src/primitives/`，结合现代工业风暗黑/亮色双主题 CSS 变量体系定制高信息密度样式。
   - 自研三大 CMDB 核心复合组件：
     - **虚拟滚动高密度数据表 (`VirtualDataTable`)**：支持万行数据流畅滚动、列宽拖拽、固定首尾列、多选批量编辑与键盘上下键导航；
     - **多维过滤与全局命令面板 (`FilterBar` + `Cmd/Ctrl + K` Spotlight)**：输入 IP、MAC、SN、主机名或机柜号毫秒级跳转；
     - **右侧联动详情抽屉 (`InspectorDrawer`)**：点击表格行、2D 机柜设备或后续 3D/拓扑节点时，统一在右侧滑出设备属性、接口列表与审计历史，无需频繁整页刷新。
2. **核心业务视图与 2D 机柜立面编辑器**：
   - 完成空间管理（Region / Site / Location 树形导航）、设备台账、设备型号面板预览、IPAM 子网树表（带可视化地址利用率色条与空闲区间一键申请）。
   - **2D 交互式机柜立面图（2D Rack Elevation）**：正背面（Front / Rear）双列并排 SVG/DOM 渲染，支持按角色/状态着色、鼠标拖拽调整 U 位、点击空白 U 位直接弹出已过滤 U 高的快速上架抽屉。
   - **Changeset 可视化 Diff 审批台**：并排对比 CLI 或 AI Agent 提交的暂存变更集（U 位变动预览、JSON 字段级 Diff），一键批准合并或驳回。
3. **原生 MCP 子系统落地 (`cablix-mcp`)**：
   - 基于 `rmcp 3.17` 实现抽象 `CablixBackend` Trait：在 `cablix` CLI 中挂载 `cablix mcp`（`stdio` 传输），在 `cablix-server` 中通过 `--enable-mcp-http` 可选挂载 `/mcp`（Streamable HTTP + OAuth 2.1 / Scope Token）。
   - 交付专为大模型 Token 瘦身优化的 Resources（`cablix://sites/{site}/overview`、`cablix://racks/{rack}/elevation`、`cablix://schemas/custom-fields`）及首批意图 Tools（`search_infrastructure`、`inspect_rack_capacity`、`propose_changeset`）。
   - 实施 `Read-Direct, Write-Staged` 权限校验：持 `mcp:stage` Token 的 Agent 调用写操作一律进入 `core_changeset` 待审批池，并在审计日志打标 `actor_type = 'mcp_agent'`。

#### M2 验收标准（DoD）
- Web 首屏 WASM 构建产物经 Brotli 压缩后 `< 400 KB`，10,000 行 IP 地址列表滚动与筛选无卡顿；
- 在 Claude Code / Cursor 中配置 `"command": "cablix", "args": ["mcp"]` 后，能够用自然语言询问「帮我在 BKK1 站点找一个剩余功率大于 6kW 且有连续 8U 空闲冷通道进风空间的机柜，并提交一台 8U GPU 服务器的上架变更草稿」，随后在 Web 审批台看到完整 Diff 并一键批准生效。

---

### Phase 3 (M3)：跨配线架物理跳线追踪、双模网络拓扑引擎与跳板机 TUI

- **预计周期**：3.5 ~ 4.5 周
- **核心目标**：补齐物理布线（含多层光纤配线架与 MPO 分支缆）、L2/L3 逻辑网络关联，交付原生多图层网络拓扑自动生成引擎（SVG + Vello WebGPU）及纯 SSH 跳板机交互式 TUI。
- **涉及模块**：`crates/cablix-core`、`crates/cablix-topology`、`crates/cablix-ui`、`crates/cablix-view3d`（2D Vello 管线）、`crates/cablix-mcp`、`apps/cablix-cli`

#### 详细任务清单
1. **物理跳线与多层网络关联模型 (`cablix-core`)**：
   - 落地 `dcim_cable`（介质类型如 `SMF-OS2` / `OM4` / `DAC` / `AOC` / `Cat6A`、线缆颜色、长度 m、标签号、两端多芯端点绑定以支持 1 分 4 / 1 分 8 Breakout Cable）及 `circuits_circuit`（跨机房运营商专线）。
   - 实现基于 PostgreSQL `WITH RECURSIVE` 的单次往返物理跳线追踪引擎（支持批量接口并行追踪，供拓扑图构建全网物理边）。
   - 落地 L2/L3 逻辑关系表：接口聚合组（LAG / MLAG）、接口 VLAN 绑定（Access / Tagged Trunk）、BGP Peer 会话表与期望 LLDP 邻居矩阵（可用于与真实交换机采集的 LLDP 做接线一致性稽核 Cable Audit）。
2. **同构图算法与双模自动布局核 (`cablix-topology`)**：
   - 基于 `petgraph::StableGraph` 实现四大拓扑投影器：**L1 物理全路径视图**（展开 Patch Panel）、**L2 逻辑交换视图**（折叠无源配线架并合并 LAG 束）、**L3 路由视图**（VRF / BGP）、**AI Fabric 视图**（按 `Pod / Rail / Leaf / Spine` 聚合多轨并行高速链路束）。
   - 实现 **割点与故障爆炸半径分析算法**（计算任意交换机、配线架或机柜断电/下线时受影响的单归属设备列表），并接入 MCP 工具 `trace_connectivity` 与 `analyze_blast_radius`。
   - **双模自动布局求解器**：
     - 分层网络：扩展 `rust-sugiyama 0.4`，按 `topology_tier` 锁定垂直层高 Y 坐标，执行重心法交叉最小化与正交曼哈顿折线路由（Orthogonal Routing）；
     - 自由互联网络：在 Web Worker / 后台线程运行 Barnes-Hut $O(N \log N)$ 力导向布局，支持手动拖拽节点后钉住坐标并保存自定义拓扑视图（`SavedTopologyLayout`）。
3. **双路径拓扑渲染器与跳板机 TUI**：
   - **响应式 `<svg>` 视口（默认 $\le 300$ 节点）**：支持滚轮平滑缩放、框选、链路利用率/告警着色、悬停展示两端端口光模块与配线架跳接明细，以及**一键导出高清矢量 `.svg` 架构图**。
   - **`Vello` WebGPU 2D 画布（$> 300$ 至 $20,000+$ 节点）**：通过 `wasm-split` 按需加载，支持语义化缩放（Semantic Zoom / LOD：远景展示 Pod 聚合节点与总带宽色带，近景渐进展开交换机具体面板端口号）。
   - **跳板机 CLI 查线与 `ratatui` TUI**：交付 `cablix trace <dev>:<port>` 终端彩色链路树打印，以及 `cablix rack view <rack> --tui`（在纯 SSH 终端内渲染双列 Front/Rear 42U/48U 立面、键盘上下移动光标实时显示选中设备端口对端跳线）。

#### M3 验收标准（DoD）
- 在「8 台 Spine + 32 台 Leaf + 256 台 8 卡服务器（含中间光纤配线架共 4,000+ 条物理光纤）」仿真数据集下：
  - Sugiyama 分层拓扑图自动生成严格对齐 Spine-Leaf-Server 层级，无层级倒挂，计算耗时 `< 150 ms`；
  - 大规模 `Vello` 视口平移缩放保持 60 FPS，静止时 GPU 占用率 `0%`；
  - 导出的 `.svg` 拓扑图可直接嵌入技术文档或浏览器无损放大查看。

---

### Phase 4 (M4)：原生机房与机柜 3D 数字孪生视口 (`cablix-view3d`)

- **预计周期**：4 ~ 5 周
- **核心目标**：在不牺牲 Web 首屏加载速度和笔记本电池续航的前提下，交付原生支持参数化自动建模、三维端口拾取、3D 样条跳线与功率/空间热力叠加的机房/机柜 3D 视口。
- **涉及模块**：`crates/cablix-view3d`、`crates/cablix-ui`、`apps/cablix-app`

#### 详细任务清单
1. **裁剪版 `Bevy 0.20` 按需渲染底座与双向桥接**：
   - 配置最小化 Bevy 插件集（`bevy_render`、`bevy_pbr`、`bevy_picking`、`bevy_gltf`，禁用默认游戏循环音频/物理/内置 UI），实现基于脏标记（相机矩阵变化、指针移动射线拾取、过渡动画播放、数据快照更新）的**按需单帧唤醒机制**。
   - 打通 Dioxus Signal 与 `cablix-view3d` 的无锁双向通道（`Viewport3DCommand` $\leftrightarrow$ `Viewport3DEvent`）：左侧或右侧 DOM 搜索/点击设备时，3D 相机平滑插值飞入目标机柜对应立面；3D 视口点击设备或空 U 位时，右侧自动滑出 Dioxus `InspectorDrawer`。
2. **程序化参数建模管线（Procedural Chassis Builder）+ glTF 混合加载**：
   - **零美术资产兜底生成器**：根据 `Rack3DSnapshot` 自动构建标准 19 英寸机柜骨架（前/后方孔立柱、U 位刻度贴图、可开关网孔门、两侧 0U PDU 挂载条）；根据 `MountedDevice3D` 的 U 高、深度 mm、前后立面与端口坐标自动生成带倒角金属 PBR 机箱、拉手耳、风道箭头标识及 **GPU Instancing 批量端口模块（RJ45 / SFP / OSFP）与状态 LED**。
   - **精细 `.glb` 模型覆盖**：若 `DeviceType` 配置了 `gltf_asset_url`，异步流式加载并缓存 glTF 2.0 网格，同时按局部毫米偏移对齐 `PortAnchor3D` 拾取碰撞体。
3. **三维交互、3D 跳线样条与数字孪生叠加图层**：
   - **机房级（Room View）与机柜级（Rack Focus View）无缝切换**：机房俯瞰支持地板砖网格、冷热通道气流方向色带与头顶走线桥架；双击机柜进入单柜特写，支持设备**半抽拉悬停预览（Pull-out Preview）**直观检查半深交换机与全深服务器在同层前后立柱是否存在物理深度碰撞！
   - **3D 物理跳线生成**：选中某条链路或点击端口时，沿设备端口锚点 $\rightarrow$ 机柜垂直理线槽 $\rightarrow$ 头顶桥架 $\rightarrow$ 对端机柜理线槽 $\rightarrow$ 对端端口，动态生成 **3D Catmull-Rom 样条管状网格（Tube Mesh）** 高亮走线。
   - **四大三维态势图层（Overlay Modes）**：标准外观图层、机柜功耗负载热力图层（绿 $\rightarrow$ 黄 $\rightarrow$ 红渐变）、连续空闲 U 位空间碎片高亮图层（辅助大容量设备上架选址）、异常/断链告警闪烁图层。

#### M4 验收标准（DoD）
- 200 机柜、4,000 台设备（含 30,000+ 实例化端口 LED）同屏机房视图在主流集显/独显浏览器（WebGPU）下旋转缩放稳定 $\ge 60\text{ FPS}$，相机静止 1 秒后 GPU 占用率回落至 `0%`；
- 无需上传任何 `.glb` 模型，仅凭导入的标准 NetBox `devicetype-library` 数据即可自动生成比例精确（含深度差异对比与正背面端口）的 3D 机柜视图；
- 通过 `wasm-split` 验证：仅访问表格/2D 页面的用户完全不会下载 `cablix-view3d` WASM 分包。

---

### Phase 5 (M5)：Ansible / Prometheus 运维监控闭环、配置渲染与 WASI 安全插件沙箱

- **预计周期**：3 ~ 4 周
- **核心目标**：打通面向 Ansible 自动化编排、Prometheus / Alertmanager 监控体系、网络配置生成与 WASI 安全插件的完整运维自动化生态闭环。
- **涉及模块**：`crates/cablix-api`、`crates/cablix-plugin-host`、`crates/cablix-core`、`crates/cablix-mcp`、`crates/cablix-ui`、`apps/cablix-cli`

#### 详细任务清单
1. **Ansible 与 Prometheus / Alertmanager 原生联动 (`cablix-api` & `cablix` CLI)**：
   - **Ansible 双模 Dynamic Inventory**：在服务端实现基于 `changelog_seq` 内存快照缓存的 `GET /api/v1/integrations/ansible/inventory`（自动分组并将层级合并后的 `Config Context` 映射为 `hostvars`），并在 CLI 中交付零 `pynetbox` 依赖的 `cablix ansible-inventory --list / --host`。
   - **Prometheus 原生 `http_sd` 与业务容量 `/metrics`**：实现 `GET /api/v1/integrations/prometheus/targets`（按 `node | ipmi | snmp | dcgm | blackbox` 视图直出监控目标与 `__meta_cablix_*` 空间/角色/BMC 元标签，内存缓存命中延迟 `< 1 ms`）；在 `/metrics` 暴露 IPAM 子网利用率与机柜功率分配水位指标。
   - **实时遥测与告警叠加至 3D 机柜/拓扑（不写 PostgreSQL 事实库）**：落地内存态 `TelemetryOverlayStore`，支持接收 Alertmanager Webhook 与只读代理查询外部 PromQL，通过 WebSocket 将真实机柜功耗/温度与端口 Down 告警实时染色至 M3 拓扑图与 M4 3D 机房视口。
2. **零 Redis 异步队列与高可靠 Webhook (`apalis-postgres`)**：
   - 消费 Transactional Outbox 事件表，支持按资源类型、事件动作（`created | updated | deleted | changeset_approved`）与站点过滤触发 Webhook；内置 HMAC-SHA256 签名、指数退避重试、死信队列与 Web 端投递报文回放调试页。
3. **层级化 Config Context 与设备配置渲染 (`minijinja`)**：
   - 实现分层 JSON 配置上下文合并（`Global -> Region -> Site -> Role -> Tenant -> Device` 深度覆盖）。
   - 内置 `minijinja` 渲染沙箱及网络专用过滤器（如 `ipaddr`、`cidr_netmask`、`bgp_asn`、`mac_format`），支持一键生成交换机（SONiC / EOS / NX-OS）与裸金属服务器网络配置；同步暴露为 Web 预览标签页、CLI `cablix render-config <device>` 与 MCP `render_device_config`。
4. **WASI Component Model 插件宿主 (`cablix-plugin-host` / `wasmtime`)**：
   - 编写标准 `cablix-plugin.wit` 接口规范，开放三类安全扩展钩子：
     - **自定义合规校验钩子 (`validate-entity`)**：例如强制校验主机名编码规则、禁止跨安全域跳线直连；
     - **自定义资源分配钩子 (`custom-allocator`)**：自定义 ASN、VLAN 或环回口 IP 计算规则；
     - **外部发现归一化钩子 (`normalize-discovery`)**：将 Redfish BMC 硬件清单、交换机 LLDP/ARP 采集报文转换为标准 Cablix `Changeset` 差异提案（实现「采集实况 vs 规划事实源」自动对账 Drift Detection）。
   - 实施严格沙箱配额：默认无宿主文件系统与任意外网 Socket 权限，限制单次执行内存（如 `64 MB`）与指令数（`Fuel` 超时硬中断），支持不重启 `cablix-server` 热重载插件。

#### M5 验收标准（DoD）
- 10,000 台设备规模下，Prometheus 每 15s 拉取一次 `http_sd` 端点或执行 `cablix ansible-inventory --list`，缓存命中响应耗时 `< 2 ms`，PostgreSQL 查询增量为 `0`；
- Alertmanager 模拟触发某交换机端口 Link Down 告警后，1 秒内 Web 端 3D 机柜对应端口 LED 与拓扑图连线同步闪烁红色告警，且 `core_changelog` 零脏日志写入；
- 编写一个故意包含死循环或内存越界分配的恶意 `.wasm` 校验插件，验证 `wasmtime` 能在耗尽 Fuel 配额（`< 50 ms`）内安全中断并返回结构化错误，`cablix-server` 主进程内存与并发请求零抖动；
- 存量 Jinja2 交换机配置模板可在 `minijinja` 中渲染出完整的 BGP + VLAN + 接口描述配置，单台渲染耗时 `< 3 ms`。

---

### Phase 6 (M6)：Dioxus 桌面端/移动端与屏蔽机房离线巡检闭环

- **预计周期**：3 ~ 4 周
- **核心目标**：基于同一套 Dioxus 前端与 `cablix-client-core` 交付原生桌面端与 iOS/Android 移动端，彻底解决屏蔽机房无信号环境下的离线查线、扫码定位 3D U 位与现场变更同步痛点。
- **涉及模块**：`crates/cablix-client-core`、`apps/cablix-app`、`apps/cablix-cli`

#### 详细任务清单
1. **离线快照与增量同步状态机 (`cablix-client-core` + `rusqlite` WAL)**：
   - 设计本地嵌入式 SQLite WAL 存储表结构与 FTS5 离线全文索引：支持按站点（Site）一键拉取全量机柜、设备、端口、跳线与 IP 快照（`OfflineBundle`，单站点万台设备压缩传输通常仅数 MB），后续基于服务端 `changelog_seq` 游标做毫秒级增量追平。
   - 实现断网状态下的本地预变更队列（Offline Draft Queue）：工程师在屏蔽机房内修改跳线对端标签、记录故障光模块更换或核销资产上架，全部在本地做即时物理约束校验并暂存；走出机房恢复网络后，自动检测基线 `version` 冲突并提交为服务端 `Changeset`。
2. **Dioxus 桌面端与移动端原生构建 (`apps/cablix-app`)**：
   - 使用 `dx bundle --platform desktop` 构建 Windows / macOS / Linux 独立桌面客户端（内置系统托盘、本地多实例快速切换与离线 SQLite 引擎；同步评估验证 `dioxus-native / Blitz` 原生 `wgpu` 直通渲染模式）。
   - 使用 `dx bundle --platform ios` 与 `dx bundle --platform android`（开启 16KB 页对齐）构建移动端巡检应用：
     - 针对手机/平板小屏提供响应式触控布局（单指旋转 3D 机柜、双指缩放拓扑、底部上拉式端口详情卡片）；
     - 集成原生摄像头扫码（扫描机柜门或服务器挂耳上的二维码/条形码资产号，秒级在离线库命中并高亮定位至对应机柜 3D U 位与端口跳线表）及 NFC 线缆标签读写。

#### M6 验收标准（DoD）
- 手机开启飞行模式（完全断网）状态下：打开 Cablix 移动端 App，扫描设备资产二维码，1 秒内渲染出该设备所在机柜的 3D U 位高亮图及所有端口跨配线架对端跳线明细；
- 飞行模式下修改一条跳线记录，关闭飞行模式联网后一键同步至 `cablix-server` 生成待审批 `Changeset`，若期间他人已修改同一端口，客户端能准确弹出乐观锁三方冲突对比提示。

---

## 3. 并行研发分工矩阵与关键风险预案

### 3.1 模块并行解耦矩阵

得益于 Workspace 严格的数据契约边界，从 **M1 完成 `cablix-protocol` 定稿后**，三条研发线即可高度并行，互不阻塞：

| 研发流（Stream） | 负责 Crates / Apps | 前置依赖 | 可独立验证方式 |
| :--- | :--- | :--- | :--- |
| **Stream A：后端内核、CLI 与 MCP 线** | `cablix-core`、`cablix-api`、`cablix-mcp`、`cablix-plugin-host`、`cablix-server`、`cablix-cli` | M0 `cablix-protocol` | 通过 `cargo test`、`cablix apply/trace` 与 `cablix mcp` 全自动化闭环验证，零前端 UI 依赖 |
| **Stream B：Dioxus 跨端工作台与离线同步线** | `cablix-client-core`、`cablix-ui`、`cablix-app` | M1 OpenAPI / GraphQL Schema | 早期可对接 Mock Server 或 M1 API 独立迭代高密度表格、表单与离线 `rusqlite` 状态机 |
| **Stream C：3D 数字孪生与拓扑图形引擎线** | `cablix-topology`、`cablix-view3d` | M0 `Rack3DSnapshot` & `TopologyDto` | 在独立桌面/Web 沙盒 Example 中喂入静态 JSON 机房与胖树快照，独立调优 PBR 建模、Sugiyama 布局与 60 FPS 帧率 |

### 3.2 核心技术风险与工程预案

| 潜在风险点 | 触发场景 | 工程应对预案 |
| :--- | :--- | :--- |
| **1. Web 端 WASM 包体积与冷启动变慢** | 将 `Bevy 0.20`、`Vello` 与主工作台静态打成单一巨型 `.wasm` 文件 | 严格启用 Dioxus `wasm-split` 按路由懒加载图形引擎；服务端开启预压缩静态资源（`.wasm.br` / `.wasm.gz`）与不可变哈希强缓存（`Cache-Control: immutable`），二次打开耗时 `< 100 ms`。 |
| **2. Bevy / Dioxus 版本升级带来 API 震荡** | Bevy 约每季度发布新版本，Dioxus `0.7 -> 0.8` 调整内部模块拆分 | `cablix-view3d` 对外仅暴露纯 Rust 结构体与 Channel，内部完全封闭 Bevy ECS 类型；`cablix-ui` 保持为「薄 UI 壳」，所有业务逻辑下沉 `cablix-client-core`，组件原语通过 `dx components` 源码归档自持。 |
| **3. 万级节点拓扑自动布局阻塞 UI 主线程** | 求解超大规模智算集群（数千节点 + 上万条边）的交叉最小化或力导向收敛时耗时数百毫秒 | `cablix-topology` 纯算法层零 DOM/GPU 依赖：在 Web 端置于独立 **Web Worker**（Native 端置于后台线程）异步计算，完成后仅将平面坐标数组 `(NodeId, f32, f32)` 一次性回传渲染线程做平滑插值过渡。 |
| **4. 复杂企业网络场景下的 WebGPU 兼容性** | 部分老旧运维终端浏览器或虚拟桌面（Citrix / VDI）禁用 WebGPU | `wgpu` 编译至 Web 端时同时开启 `webgpu` 与 `webgl` 双后端特性：优先握手高性能 WebGPU，若当前环境不支持则自动降级至 WebGL2（且 ≤ 300 节点的常规拓扑默认走零 GPU 门槛的原生 `<svg>`，2D 机柜立面图始终保底可用）。 |
