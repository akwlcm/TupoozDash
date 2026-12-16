# NinebotDash 社区仪表主题开发与投稿指南

欢迎为 **NinebotDash** 创作自定义仪表盘主题！  
基于自研的 **FluxCluster（流光座舱引擎）** 与内置 **FluxVM 双端原生热加载沙盒**，你只需编写 **1 个 Swift 主题文件**（可附可选贴图），即可原生运行在 **iOS / Android / macOS** 全平台。

目前社区主题支持 **两种投稿与发布路线（推荐使用路线 A，免等待主 App 发版）**：

| 投稿路线 | 适用场景 | 代码存放位置 | 发版与更新方式 | 详细文档 |
| :--- | :--- | :--- | :--- | :--- |
| **路线 A：官方热加载主题市场（推荐）** | 想独立维护仓库、**免等待主 App 发版**、随时自己推送更新给全网车友 | **留在你自己的独立 Git 仓库**（GitHub / Gitee / GitCode / AtomGit） | 向 [`zyfzsi/NinebotDash-Themes`](https://github.com/zyfzsi/NinebotDash-Themes) 的 `repos/` 提交一个 5–10 行 JSON 注册 PR（无需提交代码或贴图到官方仓）；合并后 CI 自动校验发布，车友在 App「主题库 → 主题市场」一键安装，且每次启动 App 自动提示更新 | 👉 [**热加载主题仓库与主题市场规范（`HOT_THEME_REPO_SPEC.md`）**](HOT_THEME_REPO_SPEC.md) |
| **路线 B：合入主仓库随安装包内置** | 希望随 NinebotDash 安装包（iOS IPA / Android APK）离线开箱内置分发 | 提交到本仓库 `Sources/NinebotDashCore/Themes/Community/` | 按下文 5 步向 `zyfzsi/NinebotDash` 提交 PR，审核合并后随下一个正式版内置发布 | 本文下方「一～四」完整说明 |

> 无论选择路线 A（热加载主题市场）还是路线 B（主仓内置），**Swift 主题代码语法与 `DashCanvas` / `ReactiveLayout` / `NavViewportWidget` / `NitroEffectCore` API 均 100% 一致**；建议先通读核心设计规范：[仪表盘设计规范 v3.5](DASHBOARD_DESIGN_SPEC.md)（包含 5 寸实车人因字高建议、车机无框设计原则、原生遮挡避让与动态主题全屏扩散动效规范、胎压省略 `bar` 适度放大优显、实车档位与切档动效总线、可插拔专属氮气特效 `nitroEntry`，以及功率 ↔ 纵向 G 同组件复用建议）。

---

## 一、内置主题（路线 B）收录机制与基本红线

> 如选择 **路线 A（官方热加载主题市场）**，可直接跳转阅读 [**HOT_THEME_REPO_SPEC.md**](HOT_THEME_REPO_SPEC.md) 与官方索引仓 [**`zyfzsi/NinebotDash-Themes`**](https://github.com/zyfzsi/NinebotDash-Themes)（路线 A 代码留在作者独立仓库，允许 `UNLICENSED` 及同人/第三方 IP 题材；以下规范仅适用于合入本主仓库随安装包内置分发的路线 B）：

| 规则项 | 要求说明 |
| :--- | :--- |
| **收录与发布方式** | 通过 GitHub PR 提交源码与元数据，审核合并后随下一个 NinebotDash 正式版（iOS IPA / Android APK）内置发布 |
| **源码隔离路径** | 必须放置在 `Sources/NinebotDashCore/Themes/Community/<ThemeName>Theme.swift`（单文件，不得在主题 PR 中顺带修改蓝牙/推流/业务核心代码） |
| **渲染与贴图资源** | 推荐优先使用 `DashCanvas` 矢量绘图原语以兼顾清晰度与包体积；如需在主题内使用 `drawImage(...)` 加载位图立绘/部件，须将轻量 PNG 资源收纳至 `Sources/NinebotDashCore/Resources/<ThemeName>/` 子目录（单部件建议不超过 `~400×560`），经 `sync_themes.py` 自动双端同步 |
| **开源协议** | 遵循项目 **[GPL-3.0-only](../LICENSE)** 协议与 **[NOTICE](../NOTICE)** 附加条款；作品须为创作者原创，不含第三方车企商标 Logo、未经授权的动漫/游戏 IP 或商业水印（详见下方「版权归属与开源共享须知」） |
| **作者署名与链接** | App 主题画廊与 README 均自动展示创作者署名（`author`）；`authorUrl` 仅白名单允许 `https://github.com/<username>`，不得填写微信、QQ 群、二维码或商业/倒卖引流外链 |

### 版权归属与开源共享须知（投稿前请务必阅读）

为了让每一位社区创作者在投稿前都清楚自己的权益与开源边界，特此做如下透明说明：

1. **创作者保留著作权，转译自动保留署名**：
   - 你提交的社区主题源码仍由创作者本人享有著作权。请在主题文件最顶部写上**你自己的版权头**（例如 `// Copyright (c) 2026 <YourName>` + `SPDX-License-Identifier: GPL-3.0-only` + `NOTICE` 引用）；
   - `Tools/sync_themes.py` 在将 Swift 转译为 Android Kotlin 时，会**自动原样保留你的文件头版权声明**，不会覆盖为仓库维护者名字。
2. **坦诚告知 GPL-3.0 开源共享现实（重要）**：
   - NinebotDash 主仓库遵循 **GNU GPL-3.0-only** 开源协议，合入主仓并发布的代码授权**不可撤销**。
   - 任何第三方只要严格遵守 GPL-3.0 与本仓库 [NOTICE](../NOTICE)（保留你的文件头版权、`author` / `authorUrl` 署名、修改日期、以 GPL-3.0 或兼容开源协议公开衍生源码，且更换非混淆的应用名/图标/包名），在法律上都有权复制、适配或在其开源衍生项目中使用你的主题。
   - **如果你希望某款主题保持闭源、独占或禁止他人按 GPL-3.0 合规复用，请勿向本公共开源仓库投稿。**
3. **本仓库对社区创作者的保护机制（GPL-3.0 §7）**：
   - [NOTICE](../NOTICE) 依据 **GPL-3.0 第 7(b)(c)(d) 条**明确要求：所有下游 Fork 与衍生分发必须保留社区主题创作者的 `author`、`authorUrl` 与文件头版权声明，禁止冒充官方版本，也禁止未经书面许可借创作者名义宣传或背书。
   - 在 NinebotDash 官方 iOS / Android「主题画廊 → 社区主题」与 README 展示表中，都会长期展示创作者署名与 GitHub 主页链接（强烈建议填写 `authorUrl` 以便车友直达你的主页）。
4. **原创性与免责承诺**：
   - 投稿作品必须 100% 由你原创（或是你本人拥有完整著作权、且有权以 GPL-3.0 对外开源的作品），**不得包含未经授权的第三方角色/动漫/游戏 IP、车企注册商标图形、商用付费素材、或反编译/逆向自第三方闭源软件的代码与图层**，避免给创作者与社区带来版权纠纷。

---

## 二、开发环境准备

| 平台 | 本地能力 | 依赖工具 |
| :--- | :--- | :--- |
| **macOS（推荐）** | 完整体验：一键同步双端 + 本地浏览器实时预览 + Swift 单元测试 + 一键导出 3×3 标准评审拼图 | Xcode 16+ / Swift 6、Python 3、JDK 21（可选，用于本地跑 Android 测试） |
| **Windows / Linux** | 可编写 Swift 主题、运行 `sync_themes.py` 转译 Kotlin 并本地编译 Android APK 真机预览；**无需 Mac 也能提 PR**，提交后 GitHub Actions `macos-15` 会自动跑完 Swift 测试并生成 3×3 评审图集 Artifact 供你查看 | Python 3、JDK 21 + Android SDK（可选） |

---

## 三、开发与投稿 5 步全流程

### 第 1 步：创建单文件主题并声明 `@ninebot-theme` 元数据

在 `Sources/NinebotDashCore/Themes/Community/` 下新建文件，例如 `NeonPulseTheme.swift`，顶部必须声明完整的 `// @ninebot-theme` 注释块：

```swift
// Copyright (c) 2026 <YourName>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

// @ninebot-theme
// id: neonpulse
// swiftCase: neonPulse
// kotlinCase: NEON_PULSE
// tier: community
// order: 1010
// name: 霓虹脉冲
// shortTag: 极简脉冲环
// subtitle: 居中脉冲车速 · 响应式导航 · 功率G值一体
// description: 极简赛博脉冲风格：居中高反差数字车速搭配动态速度脉冲条，下方集成整瓦功率/纵向 G 共用推进带，发起导航时自动平移让位，兼顾夜间辨识度与多尺寸屏幕适配。
// author: @yourname
// authorUrl: https://github.com/yourname
// appearance: dark
// brands: all
// screens: all
// tags: scifi, minimal
// entry: drawNeonPulseTheme
// reactive: true
// navigation: true
// mapBackdrop: true
// continuousDynamic: false
```

#### 元数据字段说明（由 `Tools/sync_themes.py` 强制校验）

| 字段 | 必填 | 格式与校验规则 |
| :--- | :---: | :--- |
| `id` | 是 | 唯一小写标识，正则 `^[a-z][a-z0-9_]{1,23}$`（如 `neonpulse`） |
| `swiftCase` / `kotlinCase` | 否 | 可省略，自动按文件名推导（如 `neonPulse` / `NEON_PULSE`） |
| `tier` | 是 | `Themes/Community/` 下强制为 `community` |
| `order` | 是 | 社区主题必须 `>= 1000`（官方主题占用 `10..999`）；请勿修改其他已收录主题的 `order`，App 内最终展示顺序由维护者在合入时统一编排 |
| `name` | 是 | App 与画廊显示名称，`<= 20` 字符 |
| `shortTag` | 是 | 首页主题条紧凑副标签，`<= 14` 字符 |
| `subtitle` | 是 | 一句话卖点摘要，`<= 64` 字符 |
| `description` | 是 | **主题画廊完整描述**，`10..220` 字符，说明视觉风格、信息布局与适用场景 |
| `author` | 是 | 创作者署名（如 `@alice`），`<= 24` 字符 |
| `authorUrl` | 否 | 仅允许 `https://github.com/<username>` 格式链接，留空则不显示跳转按钮 |
| `appearance` | 是 | `dark`（深色座舱；静态主题遮挡区纯黑 `R+G+B == 0`，动态主题允许背景动效扩散全屏）或 `light`（浅色强光底，如日间白底主题） |
| `brands` | 是 | 显式声明适配品牌：`all`（全品牌自适应，随项目扩展自动覆盖九号、极核等），或显式逗号分隔如 `ninebot` / `ninebot, zeeho` |
| `screens` | 是 | 显式声明适配尺寸：`all`（全尺寸自适应），或显式逗号分隔如 `5inch` / `4.3inch, 5inch, 7inch` |
| `tags` | 否 | 风格与用途标签（逗号分隔，最多 3 个，第 1 个作为缩略图卡片主风格显示）：可选 `racing`（竞速）、`mechanical`（机械）、`scifi`（科幻）、`minimal`（极简）、`pixel`（像素）、`navigation`（导航） |
| `entry` | 是 | 顶层公开绘制函数名（必须匹配 `public func <entry>(canvas:powerFX:reactiveFX:s:)`） |
| `reactive` | 是 | 声明 `brands: all`、`screens: all`、多尺寸或跨品牌时**强制为 `true`** |
| `navigation` / `mapBackdrop` | 是 | 社区主题强制 `true`，支持高德无框导航热插拔 |
| `continuousDynamic` | 否 | 默认 `false`（停车降频 2 FPS 省电，遮挡区保持纯净底色）；有连续/扩散动效时设为 `true`，且**背景动态效果应无视原生遮挡区做到扩散全屏**（在 `clipOutKeepouts()` 之前绘制动效层，之后再裁剪绘制读数） |
| `requiresNinebotBLE` | 否 | 默认 `false`；当主题强依赖九号原厂蓝牙凭证（例如实时实车档位驱动的核心特效）时设为 `true`，此时 `brands:` 必须仅为 `ninebot`（由 `sync_themes.py` 强制校验，明确排除极核并在双端画廊标注提示） |
| `usesGear` | 否 | 默认 `false`（非档位主题下九号 BLE **零查档发包**，避免占用车速/多蓝牙空口）；若主题渲染 `s.vehicleGear` / `ctx.effectiveGear` 须声明 `usesGear: true` 以按需开启九号 `DIS 0x01:0x09` 轮询 |
| `nitroEntry` | 否 | 省略则触发氮气时自动使用**官方内置默认氮气特效**；若需制作主题专属氮气特效，可在此声明同文件内的公开函数名（签名须为 `public func <nitroEntry>(canvas: DashCanvas, ctx: NitroEffectContext)`），触发氮气后自动只运行主题自己的特效 |
| `nitroOpaqueTakeover` | 否 | 仅可与 `nitroEntry` 同时声明，默认 `false`（底层主题持续绘制，适合火焰/光翼/速度线叠加或渐进融合）；若自定义氮气在 `ctx.fx.takeoverMix >= 0.645` 时已 100% 不透明铺满全屏，可设为 `true` 以在稳态阶段跳过底层绘制节省 CPU |

---

### 第 2 步：实现跨尺寸（X 寸）与跨品牌（九号 / 极核等）响应式绘制

NinebotDash 的主题层与数据源完全解耦：你只需从 `TelemetrySnapshot` 和 `DashThemeContext` 读取标准数据，并通过 `ReactiveThemeCore` + `ReactiveLayout` 求解安全区，即可做到 **写一次，自动适配九号 4.3"/5"/7" 及未来极核等异形遮挡屏幕**。

#### 关键适配要点

1. **尽量不要写死 `848×480` 绝对坐标**：推荐基于 `ctx.screen`、`stage.*Slot`（`workRect` / `upperHeroSlot` / `navSlot` / `midLoadSlot` / `lowerLeftSlot` / `lowerRightSlot`）以及缩放函数 `mPx`、`mWx`、`mHy`、`mSp`、`mLine` 做自适应排版（若仅面向单一尺寸，可在元数据中显式声明对应 `screens`）。
2. **原生遮挡分层裁剪（静态 0 越界 vs 动态主题动效扩散全屏）**：
   - **常规静态主题（`continuousDynamic: false`）**：先用纯黑（浅色主题用浅底色）铺满 `ctx.screen`，再执行 `canvas.save()` + `canvas.clipOutKeepouts()` 后开始绘制全部内容，最后 `canvas.restore()`，保证遮挡区 0 像素越界。
   - **动态主题（`continuousDynamic: true`）**：动态效果**无视原生遮挡区，应扩散至完整全屏（`0..sp.width × 0..sp.height`）**——先铺满底色并在 `clipOutKeepouts()` **之前**绘制全屏扩散冲击波、曲速隧道星流或粒子光晕（尽量不要在顶部状态栏或右悬浮框处挖出黑块或提前截断），随后再开启 `canvas.save()` + `canvas.clipOutKeepouts()` 绘制所有数字、文字、刻度与导航组件。
3. **跨车型遮挡自动镜像**：当未来车型（如极核或其他品牌）把原生悬浮框放在左上角时，`resolveResponsiveStage` 会自动将 `stage.navSlot` 镜像到右上角（`stage.navDockedLeft == false`），直接按 `stage` 槽位画即可零改动兼容。
4. **4 类遥测状态优雅降级**（均会被单元测试自动校验）：
   - **实车满血态（九号 BLE + TPMS）**：大车速 + 整瓦功率（尽量直显整数 `W`，避免缩成 `kW`）+ 电量/续航 + 无框胎压（**省略 `bar` 单位**，推荐字号 `16.5–18.5 pt`，CI 审计区间 `16–19 pt`）+ 可选实车档位（`s.vehicleGear`）。
   - **仅手机测速态（GPS+IMU，无蓝牙）**：功率组件自动切纵向 `±G`；**不要把手机电量（`99%`）误标为车辆电量**；无胎压与无档位数据时建议 0 像素隐藏（尽量不要常驻 `--` 占位，且胎压数值省略 `bar` 单位）。
   - **跨品牌 / 改装车混合态（电压估算 / 蓝牙 BMS / 小哈锂电）**：只要存在有效电压（`ctx.battery.voltageText != nil`），**推荐展示实时电压（如 `73.9V`）**；里程统一读取 `s.displayedTripDistanceKm`（或 `MetricKind.tripDistance`）。
   - **推荐显示与精简建议**：推荐显示当前时间（`snapshotClockText(s)` / `MetricKind.clock`）；尽量不要在仪表画面中堆砌「骑行时长」「海拔」以及无真实数据源的硬编码静态假档位占位，并尽量避免网页式卡片容器（`drawSolidCard` / `drawGlassCard` / 带描边 `drawPill` 目前由自动化门禁默认拦截）。
   - **实车档位与切档动效（已适配，按需开启）**：凡是准备读取/展示实车档位的主题，请在头部声明 `// usesGear: true`（未声明的主题默认关闭九号 `0x01:0x09` 轮询以节省蓝牙空口；实车档位仅读取九号原厂 BLE `DIS 0x01:0x09`，不从外接控制器读取）。当 `s.vehicleGear.hasData == true`（`ctx.signals.hasVehicleGear`）时，可直接读取实车档位（`s.vehicleGear.label` 如九号原厂 `A / E / D / S / 4 / X1 / X2`、`s.vehicleGear.rawValue`、`s.vehicleGear.source`）；`ctx.fx`（`ReactiveThemeState`）已内置跨端 dt 解耦的切档动效总线：
     - `ctx.fx.gearMix`（`0.0...1.0` 出现/消失淡入淡出）与 `ctx.effectiveGear`（淡出期间保底显示上一有效档位）
     - `ctx.fx.previousGearLabel` → `ctx.fx.activeGearLabel`（旧档位滑出 / 新档位滑入）
     - `ctx.fx.gearShiftDirection`（`+1` 升档 / `-1` 降档 / `0` 静止）
     - `ctx.fx.gearShiftProgress`（切档后 `0.55s` 线性推进 `0.0 → 1.0`）、`ctx.fx.gearShiftPulse`（`1.0 → 0.0` 指数爆发高光脉冲）与 `ctx.fx.gearShiftElapsedSec`（切档后精确经过秒数）
     - **重要：默认拿不到全车可用档位清单，渲染未选中档位时须全部渲染**：九号 `DIS 0x01:0x09` 仅上报**当前激活档位**，无法预先读出车主在九号 App 中自定义开启/关闭了哪些档位。若主题只显示当前档位可直接展示 `ctx.effectiveGear.label`；**若主题需要同时渲染「未选中档位」列表/档位条，必须完整渲染全部九号标准档位（`A / E / D / S / X1 / X2`，兼容保留位 `4`）**，避免某车型缺失或自定义了特定档位导致高亮错位或跳动，未启用的档位保持未选中暗态即可。
     - 驻车 `0 km/h` 切档时，`DashboardFrameGate` 会自动维持 `0.90s` 全帧率（无需将主题设为 `continuousDynamic: true`），确保切档动效在等红灯/静止状态下同样丝滑；无实车档位数据时（`ctx.fx.gearMix < 0.01`）建议 0 像素平滑收起隐藏（若主题基于实时功率设计虚拟挡位玩法，如 `ctx.fx.virtualPowerGear`，建议在视觉上区分于原车物理档位）。
5. **专属氮气加速特效（可选声明，默认自动继承官方氮气特效）**：
   - 不需要自定义氮气时**什么都不用写**：主题触发氮气后会自动展示官方三段式默认氮气特效（支持 8 套配色与 `0.0–3.0 s` 爆闪延迟）。
   - 想打造贴合主题画风的专属氮气特效（如二次元觉醒光翼、赛博过载、街机 Turbo 模式、自定义全屏接管）时，在 `// @ninebot-theme` 文件头增加 `// nitroEntry: draw<Theme>Nitro`，并在同一文件内实现 `public func draw<Theme>Nitro(canvas: DashCanvas, ctx: NitroEffectContext)`：
     - **触发即切换为你的特效**：声明后官方默认氮气不再叠加，未触发时分发器自动跳过调用（零开销）。
     - **两套状态通道随心选**：一段式即时爆发直接读 `ctx.fx.activeMix`（`0→1`）、`ctx.fx.ignitionFlash`、`ctx.fx.effectTime`、`ctx.fx.shuttlePhase`；三段式（跟随用户 `strobeDelaySec` 爆闪延迟）读 `ctx.fx.strobeMix` / `edgeSteadyMix` / `shuttleMix` / `takeoverMix` / `entryElapsed`（还可一行调用 `drawDefaultNitroEdgeStrobes(canvas: canvas, ctx: ctx)` 复用官方左右边灯）。
     - **配色自由**：既可使用主题专属配色，也可直接读取 `ctx.scheme`（自动同步用户在设置页选的 8 套氮气配色，含 `ctx.scheme.isPrism` 幻彩光）。
     - **全屏铺展 & 静态截图兼容**：入口画布为完整物理屏（`0..ctx.screen.width × 0..ctx.screen.height`），动效可无视遮挡全屏铺展，可读数字须避开遮挡区并用 `ctx.metrics` 缩放；确保静态单帧（`ctx.fx.didSnap == true`，此时 `activeMix = 1.0`, `takeoverMix = 1.0`, `strobeMix = 0.0`）下能正常呈现稳态氮气画面。
     - **底层联动与优化**：底层主主题可通过 `ctx.signals.isNitroActive` / `ctx.fx.nitroMix` 同步淡出或变色；若专属氮气在 `ctx.fx.takeoverMix >= 0.645` 时已 100% 不透明覆盖全屏，可额外声明 `// nitroOpaqueTakeover: true` 跳过底层绘制以省电。
     - **本地预览**：启动 `swift run NinebotDashPreview --theme <id> --fps 30` 后在浏览器点击「氮气预览 / 演练完整氮气三段式」，或执行 `swift run NinebotDashPreview --dump-screens ./nitro_check --theme <id> --nitro --keepout-overlay` 核验多尺寸效果（详见 [设计规范 §3.5](DASHBOARD_DESIGN_SPEC.md#35-可插拔氮气加速特效规范默认特效抽离--主题自定义-nitroentry)）。

#### 最小可编译响应式骨架参考

```swift
public func drawNeonPulseTheme(
    canvas: DashCanvas,
    powerFX: PowerFXState,
    reactiveFX: ReactiveThemeState,
    s: TelemetrySnapshot
) {
    let ctx = beginReactiveThemeFrame(
        themeKey: "neonpulse",
        canvas: canvas,
        state: reactiveFX,
        powerFX: powerFX,
        s: s
    )
    let pal = DashThemePalette(
        isDark: true,
        bgPrimary: rgba(0.0, 0.0, 0.0),
        surfaceFill: rgba(16.0, 22.0, 32.0),
        surfaceStroke: rgba(34.0, 211.0, 238.0, 0.35),
        trackFill: rgba(148.0, 163.0, 184.0, 0.22),
        textPrimary: rgba(244.0, 248.0, 255.0),
        textSecondary: rgba(186.0, 200.0, 220.0),
        textMuted: rgba(128.0, 144.0, 168.0),
        accentPrimary: rgba(34.0, 211.0, 238.0),
        accentSecondary: rgba(167.0, 139.0, 250.0),
        accentWarn: rgba(251.0, 191.0, 36.0),
        accentDanger: rgba(239.0, 68.0, 68.0),
        accentRegen: rgba(52.0, 211.0, 153.0)
    )
    let stage = resolveResponsiveStage(ctx: ctx, policy: UpperLayoutPolicy.expandHeroWhenNoNav)
    let m = ctx.metrics
    let sp = ctx.screen

    // 1. 铺满底色（若为 continuousDynamic: true 动态主题，紧接着在 clipOutKeepouts 之前绘制扩散全屏的动效层）
    canvas.fillRect(rect: DashRect(x: 0.0, y: 0.0, width: sp.width, height: sp.height), color: pal.bgPrimary)

    canvas.save()
    canvas.clipOutKeepouts()

    // 2. 可插拔无框高德导航视口（无导航时自动 0 像素折叠，左上遮挡自动右置镜像）
    drawNavViewportWidget(
        canvas: canvas,
        slot: stage.navSlot,
        slideOffsetX: stage.navSlideOffsetX,
        ctx: ctx,
        pal: pal,
        frameStyle: NavFrameStyle.seamlessVignette
    )

    // 3. 主车速（L1，等宽数字，根据 2/3 位数与可用宽度自适应字号）
    let hero = stage.upperHeroSlot.rect
    let speedText = "\(iMax(0, roundInt(s.speedKmh)))"
    let basePt = strLen(speedText) >= 3 ? 104.0 : 128.0
    let speedPt = dMin(mSp(m, basePt), hero.width * 0.42)
    canvas.drawText(
        text: speedText,
        x: hero.midX,
        y: hero.midY - mHy(m, 6.0),
        size: speedPt,
        weight: DashFontWeight.heavy,
        color: pal.textPrimary,
        align: DashTextAlign.center,
        monoDigits: true
    )
    canvas.drawText(
        text: "km/h",
        x: hero.midX,
        y: hero.midY + speedPt * 0.46,
        size: mSp(m, 14.0),
        weight: DashFontWeight.bold,
        color: pal.accentPrimary,
        align: DashTextAlign.center
    )

    // 4. 中部功率 (W) <-> 纵向 G 值共用组件
    drawSharedLoadReadoutWidget(
        canvas: canvas,
        slot: stage.midLoadSlot,
        ctx: ctx,
        pal: pal,
        skew: 0.0,
        showSubtitle: true
    )

    // 5. 下部无框遥测 + 必显时间 + 必显实时电压 + 优先紧凑胎压
    let leftR = stage.lowerLeftSlot.rect
    let rightR = stage.lowerRightSlot.rect
    let clockSlot = formatSingleMetric(kind: MetricKind.clock, ctx: ctx, pal: pal)
    let batSlot = resolveMetricSlot(blePrimary: MetricKind.vehicleBattery, gpsFallback: MetricKind.avgSpeed, ctx: ctx, pal: pal)
    let tripSlot = formatSingleMetric(kind: MetricKind.tripDistance, ctx: ctx, pal: pal)

    canvas.drawText(
        text: "\(clockSlot.value)  ·  \(tripSlot.value) \(tripSlot.unit)",
        x: leftR.minX,
        y: leftR.minY + mHy(m, 16.0),
        size: mSp(m, 18.0),
        weight: DashFontWeight.bold,
        color: pal.textPrimary,
        align: DashTextAlign.left,
        monoDigits: true
    )
    let batSummary: String
    if let vt = ctx.battery.voltageText {
        batSummary = "\(batSlot.label) \(batSlot.value)\(batSlot.unit) · \(vt)"
    } else {
        batSummary = "\(batSlot.label) \(batSlot.value)\(batSlot.unit)"
    }
    canvas.drawText(
        text: batSummary,
        x: rightR.maxX,
        y: rightR.minY + mHy(m, 16.0),
        size: mSp(m, 18.0),
        weight: DashFontWeight.bold,
        color: batSlot.color,
        align: DashTextAlign.right,
        monoDigits: true
    )

    if hasPriorityTirePressure(ctx) {
        let tpRect = DashRect(
            x: leftR.minX,
            y: leftR.maxY - mHy(m, 25.0),
            width: leftR.width,
            height: mHy(m, 24.0)
        )
        drawTirePressureWidget(canvas: canvas, rect: tpRect, ctx: ctx, pal: pal, showFrame: false)
    }

    canvas.restore()
}

// （可选）若在文件头声明了 `// nitroEntry: drawNeonPulseNitro`，触发氮气后自动执行此函数替代官方默认氮气特效
public func drawNeonPulseNitro(
    canvas: DashCanvas,
    ctx: NitroEffectContext
) {
    let mix = dClamp(ctx.fx.activeMix, 0.0, 1.0)
    if mix <= 0.01 { return }
    let sp = ctx.screen
    let m = ctx.metrics
    // 1. 全屏边缘能量脉冲（不裁剪，铺满 0..sp.width × 0..sp.height）
    let edgeW = mWx(m, 52.0)
    let glow = ctx.scheme.speedGlow
    canvas.fillLinearGradient(
        rect: DashRect(x: 0.0, y: 0.0, width: edgeW, height: sp.height),
        x1: 0.0, y1: sp.height * 0.5, x2: edgeW, y2: sp.height * 0.5,
        colors: [withAlpha(glow, 0.55 * mix), withAlpha(glow, 0.0)],
        locations: [0.0, 1.0]
    )
    canvas.fillLinearGradient(
        rect: DashRect(x: sp.width - edgeW, y: 0.0, width: edgeW, height: sp.height),
        x1: sp.width, y1: sp.height * 0.5, x2: sp.width - edgeW, y2: sp.height * 0.5,
        colors: [withAlpha(glow, 0.55 * mix), withAlpha(glow, 0.0)],
        locations: [0.0, 1.0]
    )
}
```

> 更多高阶画法可直接参考内置主题源码，如 [CyberSportTheme.swift](../Sources/NinebotDashCore/Themes/CyberSportTheme.swift)、[MotoSportTheme.swift](../Sources/NinebotDashCore/Themes/MotoSportTheme.swift) 与 [WarpTunnelTheme.swift](../Sources/NinebotDashCore/Themes/WarpTunnelTheme.swift)。

---

### 第 3 步：Swift → Kotlin 自动转译语法速查（避坑必读）

`Tools/sync_themes.py` 会将你的 Swift 主题确定性转译为 Android Kotlin。为保证双端编译零报错，请严格遵守以下跨平台 Swift 子集：

| 场景 | 正确写法（双端兼容） | 不兼容写法（会破坏转译或 Android 编译） |
| :--- | :--- | :--- |
| **模块导入** | 仅 `import Foundation` | `import UIKit` / `SwiftUI` / `CoreGraphics` / `Darwin` |
| **数学函数** | `dMin`、`dMax`、`dClamp`、`dAbs`、`dSin`、`dCos`、`dExp`、`dRem`、`dLerp`、`smoothstep`、`iMin`、`iMax`、`iClamp` | 原生 `min()`、`max()`、`abs()`、`sin()`、`cos()`、`pow()` |
| **类型转换** | `toDouble(n)`、`toInt(x)`、`roundInt(x)`、`floorInt(x)`、`ceilInt(x)` | `Double(n)`、`Int(x)`、`CGFloat(x)` |
| **字符串与格式化** | `fmt0(v)`、`fmt1(v)`、`fmt2(v)`、`fmtSigned2(v)`、`strLen(s)`、`truncateLabel(s, max)` | `String(format: ...)`、`s.count`（字符串长度请用 `strLen(s)`） |
| **枚举引用** | 写全枚举类型名：`DashFontWeight.heavy`、`DashTextAlign.center`、`UpperLayoutPolicy.expandHeroWhenNoNav` | 简写点语法 `.heavy`、`.center` |
| **数据结构与控制流** | 顶层 `private struct` / `private func`、`for i in 0..<n`、`if / else if / else`、`guard let x = opt else { return }`、三元 `cond ? a : b` | 元组 `(Double, Double)`、高阶闭包 `.map { }` / `.filter { }`、多条件 `guard let a = x, let b = y`、带关联值的 `enum` |
| **变量命名** | 常规驼峰命名 | Kotlin 保留字：`val`、`var`、`fun`、`object`、`when`、`in`、`is`、`as` |
| **可选值解包** | `if let v = opt { ... }`、`guard let v = opt else { return }`、`opt ?? fallback` | Swift 强制解包 `opt!`（Kotlin 语法为 `!!`，请改用 `if let`） |
| **空数组声明** | `var pts: [DashPoint] = []` + `pts.append(...)` | 未标注类型的 `var pts = []` |

---

### 第 4 步：一键同步、本地预览与自动化验收

编写完成后，在仓库根目录依次执行：

```bash
# 1. 自动生成双端注册表、转译 Android Kotlin 并同步 Xcode 工程，随后校验零漂移
python3 Tools/sync_themes.py && python3 Tools/sync_themes.py --check

# 2. （macOS）启动实时网页预览台，在浏览器里边改边看（http://127.0.0.1:9888）
swift run NinebotDashPreview --theme neonpulse --fps 30

#    提示：若以热加载主题目录开发（路线 A），用 --hot-theme 可在保存 .swift 后 0.5 秒自动热重载，无需重新编译！
swift run NinebotDashPreview --hot-theme /path/to/my-theme-dir --port 9888
python3 Tools/theme_pkg.py validate /path/to/my-theme-dir
python3 Tools/theme_pkg.py pack /path/to/my-theme-dir -o ./my_theme.ndtheme

# 3. （macOS）导出 9 张标准多尺寸/多态单图 + 3×3 评审总览拼图
swift run NinebotDashPreview --dump-review ./review_out --theme neonpulse

# 4. （macOS）运行离线自测与 Swift 全量单元测试（含静态遮挡避让 / 动态主题全屏动效 + Spec v3.5 审计）
swift run NinebotDashPreview --self-test && swift test

# 5. （Android / 全平台）运行 Android 双模块单元测试与 Debug APK 构建
cd AndroidApp && ./gradlew :core:test :app:testDebugUnitTest :app:assembleDebug
```

> **提示**：执行 `swift run NinebotDashPreview --dump-review ./review_out --theme <你的id>` 后，请重点打开 `review_out/<id>_review_sheet.jpg` 逐格核验以下 9 个视角：
> 1. 九号 5 寸 · 实车功率 + 胎压  
> 2. 九号 5 寸 · 仅手机测速（`±G` 切换、无车电、胎压折叠）  
> 3. 跨品牌 / 改装车 · 电压估算 `73.9V`  
> 4. 边界极值 · `108 km/h`（3 位数车速不裁切）+ 高功率红线  
> 5. 九号 5 寸 · 高德导航热插拔 + 红框避让  
> 6. 九号 4.3 寸（`480×272`）· 紧凑小屏可读性  
> 7. 九号 7 寸（`1024×600`）· 宽屏比例  
> 8. 极核预适配 · 全宽无悬浮框  
> 9. 跨车型异形 · 左上遮挡自动右置镜像 + 底部状态栏

---

### 第 5 步：提交预览图与发起 GitHub PR

1. **README 展示主图（仅 1 张）**：
   - 从 `--dump-review` 产出的 `01_5inch_ble_tpms.jpg` 中取 1 张（压缩后 **`<= 150 KB`**），放到 `assets/community/<theme-id>/preview.jpg`。
   - 其余 8 张多态图与 3×3 拼图**不要提交进 Git 仓库**（直接拖到 PR 描述正文里贴图展示即可，避免仓库体积膨胀；没有 Mac 的创作者提交 PR 后等待 CI 自动生成并下载 Artifact 即可）。
2. **检查 PR 改动范围**：
   - 仅应包含：`Sources/NinebotDashCore/Themes/Community/<ThemeName>Theme.swift`、`python3 Tools/sync_themes.py` 自动同步的生成文件，以及 `assets/community/<theme-id>/preview.jpg`（可选附 `README.md` 社区主题表更新：统一按合入顺序追加至表尾，请勿调整已有主题顺序）。
3. **PR 标题与说明建议**：
   - 标题格式：`feat(theme): add community theme <主题名> (<id>)`
   - 正文按 PR 模板如实填写：设计灵感、适配品牌与尺寸说明、3×3 评审总览图（或备注待 CI 自动出图），并勾选确认：**本人原创，不含第三方版权 IP / 商标 Logo / 商业水印，已知悉并同意以 `GPL-3.0-only` 及 `NOTICE` 附加条款合入 NinebotDash 并随版本开源分发**。
4. **自动 CI 校验与首次贡献审批**：
   - PR 提交后，[.github/workflows/theme-pr-check.yml](../.github/workflows/theme-pr-check.yml) 与 [.github/workflows/build-ios-ipa.yml](../.github/workflows/build-ios-ipa.yml) 会自动完成双端同步检验、图片体积预算检验、Swift/Android 全量单测、双端编译，并自动上传 `Theme-PR-Review-Gallery` 3×3 评审图集 Artifact。
   - **首次贡献者提示**：GitHub 对首次提交 PR 的外部 Fork 默认不会自动运行 GitHub Actions，需等待维护者在 PR 页面点击 **Approve and run** 后才会触发自动编译与 3×3 评审图集生成；如遇多个主题 PR 并行导致注册表/工程文件冲突，只需保留干净的单文件 `Themes/Community/<Theme>Theme.swift`，同步最新 `main` 后重跑 `python3 Tools/sync_themes.py` 即可一键解决。

---

## 四、审稿标准与维护约定

1. **视觉与实车体验**：
   - 需与现有内置主题具备明显风格差异（暂不收录仅做配色替换的克隆主题）；
   - 户外 5 寸小屏 `0.5 s` 余光即可辨认核心车速与功率/G 值，画面无明显元素重叠、裁切或高频闪烁；
   - 单帧绘制逻辑轻量流畅（避免每帧数千次重阴影/冗余路径循环拖慢 15–30 FPS 投屏）。
2. **排序与展示约定**：
   - `README.md` 社区主题表固定按 PR 合入先后顺序收录，新投稿统一追加至表尾；
   - App 内「主题画廊 → 社区主题」的展示顺序由维护者按视觉品质与骑行体验统一编排，PR 中请勿修改其他已收录主题的 `order` 或 `README.md` 表格位置。
3. **长期演进与维护边界**：
   - 合入 `main` 后，主题将随下一个正式版 iOS IPA 与 Android APK 同步面向车友发布，并在 App 独立「主题画廊 → 社区主题」中署名展示；
   - 当 FluxCluster 引擎升级 API 或新增车型屏幕画像（如极核实机画像）时，维护者会优先协助做兼容性微调或联系原作者协同更新；若某社区主题因长期无法通过新版自动化门禁且联系不上原作者，维护者保留在后续版本中暂时下架或归档的权利。
