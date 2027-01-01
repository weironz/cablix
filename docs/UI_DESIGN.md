# Cablix UI/UX 交互与视觉设计规范

- **项目名称**：Cablix
- **关联文档**：`docs/ARCHITECTURE.md` · `docs/DEVELOPMENT_PLAN.md`
- **前端技术基线**：`Dioxus 0.7 (v0.7.12)` + 本地归档 `dx components` 无头可访问性原语 + 嵌入式 `wgpu` 画布（裁剪版 `Bevy 0.20` 3D 视口 & `Vello 0.12` 大规模拓扑视口）+ `Ratatui 0.30`（跳板机 TUI）
- **设计定位**：面向高密数据中心（IDC / AI 智算集群）、网络架构师与现场巡检工程师的 **IDE 级工业高密度工作台（Dark-First Industrial Workbench）**
- **文档版本**：v1.0（2027-01）

---

## 1. 核心设计原则（Design Tenets）

传统 NetBox（Django Admin 模式）在千台服务器与万条光纤规模下的交互瓶颈，本质上是「网页后台表单思维」与「物理空间+图网络拓扑运维心智」之间的错位。Cablix 的 UI/UX 严格遵循以下五项第一性原则：

1. **单页同源工作台，零标签页迷失（Zero-Tab-Sprawl Workbench）**：彻底摒弃「查一个端口跳线要新开 6 个浏览器标签页」的整页跳转模式。空间树导航、主画布（表格/2D/3D/拓扑）与右侧属性检查器（Inspector Drawer）共享同一套响应式选择集信号，任意视图点选在 `< 16 ms` 内跨栏同步。
2. **高信息密度与克制语义色（High Density, Restrained Chroma）**：NOC 监控大屏与桌面工作台默认采用深色低饱和中性灰底色（Dark-First），杜绝花哨渐变与大面积装饰留白；所有高饱和色彩**100% 绑定物理业务语义**（设备生命周期状态、A/B 路供电冗余、TIA-598-D 标准光纤介质色、链路告警与暂存变更）。
3. **绝对防混淆排版（Zero-Ambiguity Typography）**：凡涉及 IPv4/IPv6 CIDR、MAC 地址、InfiniBand GUID、资产序列号（SN）、端口号、U 位坐标、功率（W）与光衰（dBm），强制采用**带斜杠零（Slashed Zero）的等宽字体**与等宽表格数字（`tabular-nums`），从视觉根源杜绝 `0/O`、`1/l/I`、`8/B` 误读。
4. **键盘与批量优先（Keyboard-First & Pattern Bulk Ops）**：高频操作全部支持键盘直达（`Cmd/Ctrl + K` 全局命令面板 + Vim 风格表格移动）；针对上架与布线提供**区间表达式批量向导**，将传统 CMDB 点击 64 次表单的交换机连线压缩为 10 秒一次预览确认。
5. **优雅降级与零功耗静默（Graceful Degradation & Zero Idle GPU）**：WebGPU 3D/拓扑画布静止时保持 `0%` GPU 占用；在无 WebGPU 的老旧运维虚拟桌面（Citrix/VDI）自动降级至 WebGL2 或原生矢量 `<svg>` / 2D 立面图，确保核心排障路径永不白屏。

---

## 2. 三栏工作台空间架构（Three-Pane Workbench Shell）

桌面与 Web 端采用类现代 IDE（VS Code / Linear / CAD 工具结合体）的五区固定视口骨架，浏览器窗口本身不出现外层全局滚动条，所有滚动局部收敛在表格体与抽屉内部：

```text
+----------------------------------------------------------------------------------------------------+
| [Cablix] [Site: BKK1-DC2 v]  [ 🔍 Cmd+K 搜索 IP / SN / GUID / 机柜 / 动作... ]  [Draft: #14 (3)] [⚙] | <- 顶部全局栏 (44px)
+----+--------------------+-----------------------------------------------+--------------------------+
| 🏢 | 空间与逻辑树        | [台账 Table] [2D 立面] [3D 孪生] [拓扑] [分屏] | 设备检查器: gpu-b04-01   |
| 🖧 |--------------------|-----------------------------------------------| [概览][端口 12][网络][审计]|
| 🌐 | v BKK1-DC2         |                                               |--------------------------|
| 🔌 |   v 2F-Room-A      |                                               | 状态: ● Active           |
| 📦 |     v Row-B (冷道) |          主多模态同源画布区                     | 位置: BKK1 / B04 / U10-17|
| 📋 |       > B01 (42/48)|     (支持单视图全屏 或 左右/上下双视口分屏)     | 机型: 8U GPU Server      |
| 🧩 |       > B02 (40/48)|                                               | 风道: Front-to-Rear      |
|    |       * B04 (38/48)|                                               | 额定/实况功率: 10.2 kW   |
|    |   > 3F-Core-Room   |                                               | 带外 BMC: 10.64.16.24    |
|    |--------------------|                                               |--------------------------|
|    | 快速图层过滤:      |                                               | 选中端口: osfp0 (800G)   |
|    | [x] 电源 A/B 路    |                                               | 跳线追踪:                |
|    | [x] 液冷 CDU 环路  |                                               |  osfp0 -> pp-b04:F1      |
|    | [ ] 仅看漂移告警   |                                               |  == leaf-r0-01:swp1 (UP) |
+----+--------------------+-----------------------------------------------+--------------------------+
| ● 在线 (WS 已连接) | 过滤: 38 台设备 | 已选: 1 | 视口: WebGPU Idle (0%) | BKK 11:33 (04:33 UTC)    | <- 底部状态栏 (24px)
+----------------------------------------------------------------------------------------------------+
 48px       240px~300px                       Flex 自适应                         360px~460px (可折叠)
```

### 2.1 五大功能区职责规范

1. **顶部全局控制栏（Top Bar，`height: 44px`）**：
   - **全局上下文切换器**：快速切换当前聚焦的数据中心站点（Site）或租户（Tenant）作用域。
   - **`Cmd/Ctrl + K` Spotlight 触发框**：居中常驻，显示当前快捷键提示。
   - **活动变更集胶囊（Active Changeset Pill）**：当工程师开启「草稿编辑模式」或有待审批的 CLI/MCP 变更提案时，醒目展示靛蓝色胶囊（如 `Draft #14 · 3 项待提交`），点击直接切入可视化 Diff 审批视图。
   - **实况遥测开关（Live Telemetry Toggle）**：一键开启/关闭来自 Prometheus / Alertmanager 的实时功耗热力与链路告警染色叠加。
2. **左侧双层导航（Activity Rail `48px` + Context Tree `240px`，支持 `Ctrl + B` 折叠）**：
   - **最左图标栏（Activity Rail）**：固定七大顶级域：`物理空间 (DCIM)`、`地址与路由 (IPAM)`、`网络拓扑 (Fabric & Topology)`、`布线与专线 (Cabling & Circuits)`、`备件与光模块库 (Inventory & RMA)`、`变更集与漂移对账 (Changesets & Drift)`、`模板与插件系统 (Automation)`。
   - **次左层级树（Context Tree）**：根据当前顶级域动态切换树结构——在 DCIM 下为 `Region -> Site -> Location/Room -> Row -> Rack`（节点旁直接渲染微型 U 位/功率占用环）；在 IPAM 下为 `VRF -> Supernet (/16) -> Subnet (/24)` 利用率树；在 Fabric 下为 `Cluster -> Pod -> Rail / Plane` 树。
3. **中央同源多模态视口（Unified Center Viewport）**：
   - 顶部带轻量面包屑、视图模式分段控制器（`Table` | `2D 立面` | `3D 孪生` | `拓扑图`）、分屏按钮（`Split View`）以及当前视图专属工具条（如过滤条件胶囊、导出 SVG/ZPL 按钮）。
4. **右侧上下文检查器抽屉（Contextual Inspector Drawer，`360px ~ 480px` 可拖拽宽度，`Esc` 收起）**：
   - 采用非模态无遮罩侧滑面板（不遮挡中央画布交互），固定划分为 5 个紧凑子标签页：
     - `概览 (Overview)`：核心字段行内双击编辑、资产二维码微缩预览、外部凭据 URI 引用状态、Custom Fields 分组表单；
     - `端口与跳线 (Ports & Trace)`：紧凑面板接口矩阵图 + 单击端口即时展开跨配线架完整 `Cable Trace` 树；
     - `网络与配置 (IP & Config)`：管理口/业务口 IP、BGP 邻居及 `minijinja` 实时配置渲染预览与 Diff；
     - `实况与漂移 (Telemetry & Drift)`：展示 LLDP / Redfish 最新观测快照与规划态的差异对比，提供 `[采纳实况]` / `[标记错连]` 快捷按钮；
     - `审计履历 (Changelog)`：该对象的完整时间线及 JSON 字段级 Diff（清晰标注操作来源图标：`👤 人工` / `⌨ CLI` / `🤖 MCP Agent`）。
5. **底部遥测状态栏（Status Footer，`height: 24px`）**：
   - 左侧展示 WebSocket 实时流连接状态（或离线快照版本时间）；中部展示当前过滤命中计数、多选计数；右侧展示 WebGPU/WebGL2 渲染管线静止/活跃帧率指示器，以及**「站点本地时区 + UTC 标准时」双时钟**。

---

## 3. 分屏联动机制与 URL 深层状态契约（Split-Pane & Deep-Linking）

### 3.1 四大高频分屏组合（Split-Pane Presets）

运维排障极少只看单一维度，点击中央工具栏的 `分屏 (Split)` 按钮可开启左右（或上下）双画布联动：

| 分屏预设模式 | 左（或上）视口 | 右（或下）视口 | 核心解决的高频运维场景 |
| :--- | :--- | :--- | :--- |
| **1. 空间查线模式** | **3D 机柜数字孪生**（或 2D 立面） | **设备端口与跳线明细表** | 表格内上下移动光标或悬停某条跳线时，左屏 3D 机柜自动高亮对应端口并渲染三维跳线样条，核对现场理线走向。 |
| **2. 拓扑定位模式** | **Spine-Leaf / IB 网络拓扑图** | **3D 机房全局俯瞰图** | 在左屏逻辑拓扑图中框选一组异常降速的 Leaf-Server 链路，右屏 3D 机房同步高亮对应物理机柜列与跨柜桥架路径，评估现场换线距离。 |
| **3. 子网规划模式** | **IPAM CIDR 前缀树表** | **子网地址网格热力矩阵 (`256-Grid`)** | 左屏选中某个 `/24` 子网，右屏以 $16 \times 16$ 紧凑色块矩阵展示 `.0 ~ .255` 每个 IP 的占用、网关、保留与 DHCP 状态，框选空闲块一键分配。 |
| **4. 变更审批模式** | **规划基线视图（Before）** | **暂存变更集视图（After + Diff）** | 审批 CLI `apply` 或 MCP Agent 提交的批量上架提案时，左看原机柜 U 位，右以虚线蓝框预览新增设备 U 位、功率增量与新增跳线。 |

### 3.2 跨视口响应式信号总线与 URL 序列化

所有视口通过 Dioxus 全局上下文中的单一强类型 `WorkbenchContext` 同步，绝不通过 DOM 事件散乱耦合；同时核心视图状态实时双向同步至浏览器 URL Query，确保**任意排障现场一键复制 URL 发到群里，同事打开即还原一模一样的分屏、高亮设备与三维图层**：

```mermaid
flowchart LR
    URL["浏览器 URL Query\n(?site=bkk1&split=3d,ports&rack=B04&sel=dev_01&overlay=power)"]
    Sig["Dioxus 全局响应式状态\nWorkbenchSignals (selected_ids / hovered_id / active_overlay)"]
    Table["VirtualDataTable\n(表格行高亮与自动滚动居中)"]
    Elev2D["2D Rack Elevation\n(SVG U位边框高亮)"]
    Twin3D["cablix-view3d\n(唤醒单帧渲染 + 相机平滑飞入 + 样条高亮)"]
    Topo["cablix-topology\n(节点聚光灯 + 邻接边高亮)"]
    Drawer["InspectorDrawer\n(异步加载选中实体详情)"]

    URL <--> Sig
    Sig <--> Table
    Sig <--> Elev2D
    Sig <-->|"Viewport3DCommand / Event"| Twin3D
    Sig <--> Topo
    Sig --> Drawer
```

---

## 4. 2D 立面、3D 机房/机柜与网络拓扑交互手势规范

### 4.1 2D 机柜立面编辑器交互规范（`2D Elevation`）

- **双立面 + 0U 侧挂并排布局**：单机柜标准视图固定并排展示 **`正面 (Front)`**、**`背面 (Rear)`** 与 **`0U 侧挂槽 (Left/Right PDU & CMA)`**；支持机柜列多柜横向拼排视图（Row Strip View，一屏纵览整排 12~16 个机柜的 U 位对齐度）。
- **深度穿透阴影提示（Depth Collision Shadow）**：当正面 U20 安装了一台半深交换机时，背面 U20 区域会以斜纹半透明轮廓投射正面设备的实际占用深度（例如 `占用前部 450mm / 剩余后部 550mm`），若拖拽一台全深设备到背面 U20，立面图即时触发红色碰撞阻断提示。
- **拖拽与快捷上架手势**：
  - 拖拽已上架设备上下移动时，实时吸附 U 位刻度线，浮窗显示目标起止 U 号（如 `U18 - U25 (8U)`）；
  - 在任意连续空白 U 位上**鼠标框选扫过**（如从 U10 拖到 U17），松手直接弹出已自动锁定 `u_position=10, u_span=8` 并自动过滤 `u_height <= 8` 候选机型的快速上架浮层。

### 4.2 3D 机房与机柜视口手势规范（`cablix-view3d` / Bevy 0.20）

| 输入方式 | 桌面端鼠标 + 键盘操作 | 触控板 / 平板与手机触屏手势 | 视口反馈行为 |
| :--- | :--- | :--- | :--- |
| **轨道旋转 (Orbit)** | `鼠标左键拖拽`（空白处） | `单指滑动` | 围绕当前聚焦机柜中心或地面锚点阻尼旋转（限制仰角防止穿入地下）。 |
| **平面平移 (Pan)** | `鼠标右键拖拽` 或 `Space + 左键拖拽` | `双指同向拖动` | 沿机房水平网格或机柜立面平面平滑移动相机焦点。 |
| **光标中心缩放 (Dolly)** | `鼠标滚轮` | `双指捏合 / 张开` | 向鼠标/双指中心点推近或拉远；拉近单个机柜至阈值时自动半透明淡化相邻遮挡机柜。 |
| **聚焦飞入 (Fly-To)** | `双击机柜/设备` 或按 `F` 键 | `双击目标机柜/设备` | `350ms` 三次贝塞尔缓动插值飞入目标正前方最佳观察距离，按 `Tab` 键一键 `180°` 翻转查看机柜背面。 |
| **抽拉透视 (Pull-Out)** | `Alt + 鼠标悬停设备`（或点击抽拉图标） | `长按设备 0.4s` | 目标设备沿导轨向前平滑抽出 `350mm`，直观查看机箱实际深度、侧面资产铭牌及背板盲区走线。 |
| **三维跳线追踪** | `单击具体端口模块 (RJ45/SFP/OSFP)` | `点选放大后的端口` | 其余无关设备自动压暗至 `30%` 不透明度，沿真实桥架/理线槽生成发光的 **3D Catmull-Rom 管状跳线**直达对端机柜端口。 |
| **态势热力图层快切** | 数字快捷键 `1` / `2` / `3` / `4` | 视口右上角浮动图层胶囊 | `1` 标准金属外观 · `2` 功耗/液冷热力图 · `3` 连续空闲 U 位绿色体块 · `4` 告警与实况漂移高亮。 |

### 4.3 网络拓扑视口与语义化缩放规范（`Topology` / SVG & Vello）

针对智算集群动辄数千条并行光纤易变成“毛线团”的行业难题，拓扑视口实施**三级语义化缩放（Semantic Zoom LOD）+ 平面切片过滤（Rail/Plane Slicing）**：

1. **三级 LOD 视觉降噪**：
   - **宏观态势级（Zoom `< 0.35`）**：折叠单台服务器，仅渲染 `Core / Spine Pod / Leaf Rack Cluster` 聚合块与聚合带宽色带（线宽映射总带宽，颜色映射断链/拥塞比例）。
   - **标准架构级（Zoom `0.35 ~ 1.2`，默认）**：渲染标准设备卡片（角色图标、主机名、主管理 IP/Loopback、BGP 状态圆点），两台设备间的多条并行物理跳线自动合并为带数字角标的**聚合边（如 `8×800G OSFP`）**，点击角标可扇形展开单根光纤。
   - **微观端口级（Zoom `> 1.2`）**：设备卡片边缘展开真实的**端口引脚阵列（Port Pins）与 Breakout 子通道（如 `swp1s0..swp1s3`）**，精确看清每一芯光纤插在配线架与交换机的哪个具体物理口。
2. **AI 智算多平面切片器（Rail / Plane Slicer）**：
   - 针对 Rail-Optimized 拓扑，视口顶部提供专属 `[All Rails | Rail 0 | Rail 1 | ... | Rail 7 | OOB Mgmt]` 快速切片条：点选 `Rail 0` 时，画布立即隐藏其余 7 个平面的数千条交叉连线，仅纯净展示所有 GPU 节点第 0 号网卡构成的独立 Clos 子网。

---

## 5. 视觉设计系统：色彩语义与字体排版 Token（Design Tokens）

以下 CSS 变量规范将直接作为 `crates/cablix-ui/assets/tokens.css` 的单一事实源（3D 与 Vello 画布同步读取对应十六进制色值，保证 DOM 与 WebGPU 视觉浑然一体）。

### 5.1 基础表面与交互状态色板（Dark-First 工业石板灰体系）

```css
:root,
[data-theme="dark"] {
  /* 1. 基础层级表面 (低饱和冷石板灰，长时间盯屏不刺眼) */
  --cbx-bg-app:          #0b0e14; /* 全局底层背景 / 3D 机房地面深色虚空背景 */
  --cbx-bg-panel:        #111620; /* 左侧空间树、顶部栏、右侧 Inspector 抽屉底色 */
  --cbx-bg-surface:      #171e2b; /* 表格行悬浮、卡片容器、2D 机柜内腔底色 */
  --cbx-bg-elevated:     #1f293a; /* Cmd+K 浮层、下拉菜单、Tooltip 浮动卡片 */
  --cbx-border-subtle:   #232d3f; /* 高密度表格水平分割细线 */
  --cbx-border-strong:   #33415c; /* 面板分界线、机柜立柱轮廓线 */

  /* 2. 文本层级 */
  --cbx-text-primary:    #e6edf7; /* 主标题、主机名、核心 IP 数据 */
  --cbx-text-secondary:  #94a3b8; /* 表头标签、次要元数据 */
  --cbx-text-muted:      #64748b; /* 空 U 位刻度号、禁用态、辅助占位符 */

  /* 3. 品牌主焦点与暂存变更色 (电光青蓝) */
  --cbx-accent:          #38bdf8;
  --cbx-accent-subtle:   rgba(56, 189, 248, 0.14);

  /* 4. 基础设施生命周期与健康语义色 */
  --cbx-state-active:    #10b981; /* Active 在网运行 / Link UP */
  --cbx-state-staged:    #6366f1; /* Staged 待审批变更集 / Provisioning 装机中 */
  --cbx-state-planned:   #0ea5e9; /* Planned 规划预占 U 位或子网 */
  --cbx-state-drift:     #f59e0b; /* Drift 实况与规划不一致 / 光衰预警 / 维护中 */
  --cbx-state-critical:  #ef4444; /* Offline 离线 / Link DOWN / U位碰撞 / 功率超限 */
  --cbx-state-decomm:    #6b7280; /* Decommissioning 待下架 / Inventory 库存冷备 */

  /* 5. A/B 双路供电与冷热通道工程标准色 */
  --cbx-power-feed-a:    #3b82f6; /* A 路市电/UPS 供电支路 */
  --cbx-power-feed-b:    #e11d48; /* B 路冗余供电支路 (一目了然排查单路误插双电源) */
  --cbx-aisle-cold:      #06b6d4; /* 冷通道进风面标识 */
  --cbx-aisle-hot:       #f97316; /* 热通道排风面标识 */

  /* 6. TIA-598-D 物理线缆介质标准色 (2D/3D 跳线与拓扑连线统一遵循机房国标/美标实物色) */
  --cbx-cable-smf-os2:   #facc15; /* 单模光纤 OS2 (标准明黄) */
  --cbx-cable-mmf-om4:   #22d3ee; /* 多模光纤 OM3/OM4 (标准水蓝 Aqua) */
  --cbx-cable-mmf-om5:   #a3e635; /* 宽带多模 OM5 (青柠绿) */
  --cbx-cable-aoc:       #a78bfa; /* 有源光缆 AOC / InfiniBand 高速光缆 (紫罗兰) */
  --cbx-cable-dac:       #94a3b8; /* 无源铜缆 DAC / Twinax (金属银灰) */
  --cbx-cable-cat6a-oob: #60a5fa; /* 带外管理网 RJ45 Cat6A (工程蓝) */
}

[data-theme="light"] {
  --cbx-bg-app:          #f8fafc;
  --cbx-bg-panel:        #f1f5f9;
  --cbx-bg-surface:      #ffffff;
  --cbx-bg-elevated:     #ffffff;
  --cbx-border-subtle:   #e2e8f0;
  --cbx-border-strong:   #cbd5e1;
  --cbx-text-primary:    #0f172a;
  --cbx-text-secondary:  #475569;
  --cbx-text-muted:      #94a3b8;
  --cbx-accent:          #0284c7;
  --cbx-accent-subtle:   rgba(2, 132, 199, 0.10);
}
```

### 5.2 字体栈、字号阶梯与高密度空间尺度

- **UI 界面字体（`--cbx-font-sans`）**：`'Inter', 'HarmonyOS Sans SC', 'PingFang SC', 'Microsoft YaHei UI', system-ui, sans-serif`。
- **技术标识符字体（`--cbx-font-mono`）**：`'JetBrains Mono', 'Geist Mono', 'Cascadia Mono', ui-monospace, monospace`，全局开启 `font-feature-settings: "zero" 1, "cv01" 1; font-variant-numeric: tabular-nums;`（强制数字零带斜杠且所有字符严格等宽）。
- **两档密度模式（用户可在右上角一键切换）**：
  - **紧凑运维模式（`Compact`，默认）**：表格行高 `28px`，表单控件高 `28px`，正文字号 `13px`，代码/IP 字号 `12.5px`——在 `2560×1440` 显示器上一屏可完整呈现 **42U 机柜全立面** 或 **35+ 行设备台账**，无需滚动即可总览整柜。
  - **舒适浏览模式（`Comfortable`，平板与常规办公可选）**：表格行高 `36px`，表单控件高 `34px`，正文字号 `14px`。

---

## 6. 核心生产力交互流设计（Key Productivity Workflows）

### 6.1 规律批量布线向导（Pattern Bulk Cable Wizard）

为彻底消灭手工逐口连线的苦力活，在机柜或拓扑页面点击 `批量连线 (Bulk Connect)` 打开三步模态向导：

1. **步骤一：区间模式定义（Range DSL 输入）**：
   - **源端（A-Side）选择器**：支持范围语法与步进映射，例如设备 `gpu-b04-[01..08]`，端口 `osfp[0..7]`（自动展开为 64 个源端口）；
   - **宿端（B-Side）映射策略**：内置三种高频数据中心拓扑模板一键套用：
     - *顺序直连（Sequential 1:1）*：本柜 48 台服务器 `bmc0` $\rightarrow$ 本柜管理交换机 `oob-b04:Eth1/[1..48]`；
     - *Rail 交错矩阵（AI Rail-Optimized Interleave）*：第 `i` 台 GPU 节点的第 `r` 张网卡 `osfp[r]` 自动交叉映射至 `leaf-rail[r]:swp[i]`；
     - *配线架透传（Patch Panel Pass-Through）*：自动映射到本柜光纤配线架 `pp-b04:Front[1..64]`。
   - **介质与标签模板**：选择线缆类型（如 `AOC-800G-OSFP`）、长度（`3.0m`）、线缆颜色，以及自动编号规则 `CBL-{site}-{src_rack}-{dst_rack}-{seq:03}`。
2. **步骤二：实时冲突预检表（Live Dry-Run Matrix）**：
   - 向导下方即时渲染 64 行映射预览表：自动校验两端端口是否已被占用、光模块封装是否兼容；若某端口已占用，行内高亮黄色冲突并提供 `[跳过已占用口]` 或 `[覆写替换]` 单选开关。
3. **步骤三：原子提交与标签打印闭环**：
   - 点击 `[生成 Changeset 草稿]` 或 `[直接执行布线]`，成功后弹窗直接提供 **`[下载 64 条线缆两端折返标签 PDF / ZPL]`** 按钮，交由现场施工人员打印贴线。

### 6.2 `Cmd/Ctrl + K` 全局聚光灯与全键盘快捷键映射

打开 `Cmd/Ctrl + K` 支持无鼠标完成 90% 的导航与高频排障动作：

- **精确前缀过滤**：
  - `10.64.16.` 或 `ip:10.64.16.24` $\rightarrow$ 直接命中 IP 地址、所属子网与绑定网卡；
  - `mac:b8:3f` / `guid:0x9c05...` / `sn:MT2608...` $\rightarrow$ 毫秒级定位硬件实体与所在机柜 U 位；
  - `rack:b04` $\rightarrow$ 提供快捷回车动作：`[打开 3D 机柜]` / `[打开 2D 立面]` / `[查看空闲容量]`；
  - `trace gpu-01:osfp0` $\rightarrow$ 直接在命令面板内展开单行跳线穿透路径预览！
- **全局单键工作台热键（焦点不在输入框时生效）**：
  - `j` / `k`：在当前表格或机柜 U 位列表中上下移动选中项（右侧 Inspector 实时跟随刷新）；
  - `e`：直接激活右侧 Inspector 当前选中实体的快速编辑态；
  - `t`：对当前选中的设备或端口执行端到端 `Cable Trace` 高亮；
  - `v` + `1/2/3/4`：秒切 `Table` / `2D` / `3D` / `Topology` 四种主视图；
  - `[` / `]`：快速折叠或展开左侧空间导航树与右侧 Inspector 抽屉。

### 6.3 暂存变更集（Changeset）与实况漂移（Drift）可视化对比界面

- **并排图形化 Diff（Visual + Structured Diff）**：
  - 审批界面左侧展示文本级结构化差异树（仿 Git Diff 绿增红删），右侧同步渲染 **2D/3D 空间幽灵预览（Ghost Preview）**：新增上架设备显示为带脉冲靛蓝虚线框的半透明机箱，待下架设备显示为红色斜线遮罩，变更跳线显示为虚线动画流向，并顶部汇总展示**「审批后机柜总功率变化：`8.4 kW -> 18.6 kW (+10.2 kW, 占额定上限 74%)`」**。

---

## 7. 移动端离线巡检 App 与跳板机 TUI 适配规范

### 7.1 移动端现场巡检界面（Dioxus iOS / Android）

工程师手持手机进入冷通道（通常单手握持手机、另一只手拨弄线缆或佩戴防静电手套，且屏蔽机房内无 4G/5G/Wi-Fi 信号），移动端严禁照搬桌面三栏布局，采用**「单手拇指区优先 + 离线状态强提示」**的专属自适应布局：

```text
+--------------------------------------+
| 📴 离线快照: BKK1 (8m前) | 待同步(2) | <- 顶部常驻离线与同步状态胶囊栏
+--------------------------------------+
| 机柜 BKK1-B04  [正面 Front | 背面]   |
| 功率: 18.6 / 25 kW  空闲连续: 8U     |
|--------------------------------------|
| U24 [ leaf-r0-01 (1U SONiC)    ● ]   | <- 触控热区 >= 48pt，支持戴手套点按
| U23 [ pp-b04-01 (24口光纤配线架) ]   |
| U18..22 (5U 空闲 - 点击快速登记上架) |
| U10..17 [ gpu-b04-01 (8U GPU)  ▲ ]   | <- 橙色三角提示存在 1 条 LLDP 跳线漂移
+--------------------------------------+
|      ( 📷 扫资产码 / 扫线缆标签 )     | <- 居中悬浮主行动按钮 (FAB)
|  [空间台账]  [机柜视图]  [离线草稿(2)]| <- 底部单手拇指导航栏
+--------------------------------------+
```

- **扫码即飞入（Scan-to-Pinpoint）**：点击底部中央大号扫码按钮，对准机柜门、服务器挂耳或线缆折返标签上的二维码（`cablix://...`），毫秒级在本地 `rusqlite` WAL 离线库命中，底部自动弹起半屏抽屉（Bottom Sheet）展示该线缆**本端应该插在哪个口、对端连在哪个机柜哪个口**，并提供大按钮 `[✔ 现场核对无误]`、`[⚠ 登记换件/改线草稿]`。

### 7.2 跳板机 SSH 终端 TUI 界面（`cablix rack view --tui` / Ratatui 0.30）

面向只能 SSH 登录内网堡垒机的纯终端排障场景，TUI 保持与 Web 端完全一致的色彩语义（支持 TrueColor 与 ANSI-256 自动降级）：

- **左中右三区终端网格**：左列 `Front 立面 (U42..U1)`、中列 `Rear 立面 (U42..U1)`、右列 `选中设备端口矩阵与实时 Cable Trace 树`。
- **纯键盘流转**：`↑/↓` 或 `j/k` 移动 U 位游标，`Tab` 切换正背面与端口子列表，`Enter` 沿着对端跳线**直接跨机柜跳转到对端交换机所在机柜立面**，`q` 退出回到命令行。

---

## 8. `crates/cablix-ui` 组件工程分层规范

为保证 `Dioxus 0.7` 代码清晰可维护且未来平滑升级至 `0.8` / `Blitz`，前端 UI 库内部严格按职责拆分为六个子模块，禁止在视图组件中直接发起裸 HTTP 请求（所有数据获取与变更统一走 `cablix-client-core` 暴露的响应式 Service）：

```text
crates/cablix-ui/
├── assets/
│   ├── tokens.css              # 第 5 节定义的色彩、TIA-598-D 线缆色与字体尺度 CSS 变量
│   └── workbench.css           # 三栏骨架、分屏拖拽条与虚拟表格高性能布局样式
└── src/
    ├── lib.rs
    ├── theme.rs                # Dark/Light 主题、Compact/Comfortable 密度与双时区格式化 Hook
    ├── i18n/                   # 编译期强类型中/英双语词典
    ├── primitives/             # 通过 `dx components` 归档自持的无头原语 (Dialog/Combobox/Tabs/Popover)
    ├── workbench/              # 顶栏、ActivityRail、SpatialTree、SplitPane、InspectorDrawer、CommandPalette
    ├── datagrid/               # VirtualDataTable (万行虚拟滚动、列固定、键盘导航、区间多选)
    ├── elevation/              # 2D SVG 机柜正背面立面图、深度碰撞投影与框选快速上架交互
    ├── canvas_bridge/          # <canvas> 容器生命周期管理、ResizeObserver、PointerCapture 与 Bevy/Vello 信号桥
    └── wizards/                # PatternBulkCableWizard (批量连线向导)、ChangesetDiffView、DriftReconcileView
```
