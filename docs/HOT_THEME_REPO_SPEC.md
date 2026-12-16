# NinebotDash 热加载主题仓库与主题市场规范（Theme Package Spec v1）

NinebotDash 双端（iOS / Android）内置纯原生矢量沙盒引擎 **FluxVM**，可直接编译并热加载社区主题源码（`*Theme.swift` + 可选贴图资源），**无需重新打包发版 App、零第三方依赖、零 Android NDK `.so` 体积膨胀**，且与现有 [CONTRIBUTING_THEMES.md](CONTRIBUTING_THEMES.md) 中的 `DashCanvas` / `ReactiveThemeCore` / `ReactiveLayout` / `NavViewportWidget` / `NitroEffectCore` 100% 兼容。

---

## 一、分发与导入渠道

用户可通过以下 3 种方式在 iOS / Android 应用内「主题画廊 → 主题市场 / 导入」加载主题：

1. **官方主题市场（默认去中心化索引）**：
   - 官方维护索引仓库 `https://github.com/zyfzsi/NinebotDash-Themes`（默认拉取 `registry-dist` 分支 `dist/index.v1.json`，自动回落 `main` 分支）。
   - 社区作者只需在自己的独立 Git 仓库维护主题，向 `NinebotDash-Themes` 的 `repos/` 提交一个 5–10 行 JSON PR 注册仓库链接，CI 会自动校验、锁定 40 位 `commitSha`、计算每个文件的 `SHA-256` 校验和并发布索引。
2. **Git 仓库 / 直链直接导入**：
   - 支持 **GitHub、Gitee、GitCode、AtomGit** 仓库 URL（含分支/Tag/子目录）、`owner/repo[@ref][#subpath]` 简写，以及远程 `.zip` / `.ndtheme` / `theme.json` HTTPS 直链。
   - 支持多主题合集仓库（根目录提供 `ninebot-themes.json`），App 会自动弹出子主题选择器。
3. **本地 ZIP / `.ndtheme` 离线导入**：
   - 支持在 App 内通过系统文件选择器导入，或在 iOS「文件」/微信/隔空投送中直接选择 NinebotDash 打开 `.ndtheme` / `.zip` 离线包。

---

## 二、主题仓库标准目录结构

```text
my-ninebot-theme/
├── theme.json              # 推荐：Schema v1 清单文件（省略时自动降级解析 // @ninebot-theme 注释头）
├── NeonPulseTheme.swift    # 主题源码（与主仓 *Theme.swift 语法与宿主 API 完全一致）
├── preview.jpg             # 可选：市场卡片预览图（推荐 848×480 JPEG，<= 200 KB）
├── assets/                 # 可选：贴图资源目录（支持 .png / .jpg / .jpeg / .webp）
│   └── badge.png           # 源码中直接写 canvas.drawImage(name: "badge", ...)
└── LICENSE                 # 可选：协议文件（支持 UNLICENSED / MIT / GPL-3.0-only 等，也可不附）
```

### 1. `theme.json`（Schema v1）

```json
{
  "schemaVersion": 1,
  "id": "neon_pulse",
  "version": "1.0.0",
  "minAppVersion": "1.6.8",
  "name": "霓虹脉冲",
  "shortTag": "NEON",
  "subtitle": "响应式赛博霓虹热加载示例主题",
  "description": "支持全尺寸响应式布局、实时功率条与高德导航热插拔。",
  "author": "yourname",
  "authorUrl": "https://github.com/yourname",
  "license": "GPL-3.0-only",
  "appearance": "dark",
  "brands": ["all"],
  "screens": ["all"],
  "tags": ["scifi", "navigation"],
  "entryFile": "NeonPulseTheme.swift",
  "entry": "drawNeonPulseTheme",
  "nitroEntry": null,
  "preview": "preview.jpg",
  "assets": ["assets/badge.png"],
  "capabilities": {
    "reactive": true,
    "navigation": true,
    "mapBackdrop": true,
    "continuousDynamic": false,
    "fullScreenMap": false,
    "requiresNinebotBLE": false,
    "usesGear": false,
    "nitroOpaqueTakeover": false,
    "customWallpaper": false
  },
  "mirrors": [
    "https://gitee.com/yourname/my-ninebot-theme"
  ]
}
```

> `tags` 可选值（最多 3 个）：`racing`（竞速）、`mechanical`（机械）、`scifi`（科幻）、`minimal`（极简）、`pixel`（像素）、`navigation`（导航）。  
> `license` 为可选字段，协议由作者自由决定（如 `"UNLICENSED"`、`"MIT"`、`"GPL-3.0-only"` 等，省略时在官方索引中默认记为 `"UNLICENSED"`）。

### 2. 零配置单文件模式（无 `theme.json`）

如果仓库根目录下只有 1 个 `*Theme.swift` 且包含标准多行 `// @ninebot-theme` 注释头（至少含 `id:` 和 `entry:`），App 会自动兼容并发现根目录的 `preview.*` 与 `assets/*` 贴图：

```swift
// @ninebot-theme
// id: neon_pulse
// name: 霓虹脉冲
// shortTag: NEON
// subtitle: 响应式赛博霓虹
// author: yourname
// entry: drawNeonPulseTheme
// reactive: true
// navigation: true
// mapBackdrop: true
```

### 3. 多主题合集仓库（Monorepo）

在仓库根目录放置 `ninebot-themes.json`：

```json
{
  "themes": [
    "themes/neon_pulse",
    "themes/retro_lcd"
  ]
}
```

### 4. 命名空间与保留 ID 保护

- `id` 必须匹配 `^[a-z][a-z0-9_]{1,31}$`。
- **严禁占用内置官方/社区主题保留 ID**（包括全部 30 个内置主题 ID 及历史兼容别名 `bmw`）。
- App 安装时会自动分配隔离的 `installId`：
  - 来自官方市场或 Git 仓库：`hot.<owner>.<id>`
  - 来自本地 ZIP/目录导入：`hot.local.<id>`
- 贴图加载自动重写为隔离命名空间 `__hot__/<installId>/<spriteName>`，不同作者主题之间绝不串图，卸载时自动释放 LRU 显存缓存。

---

## 三、安全沙盒与资源配额（双端强制校验）

| 维度 | 硬上限 / 规则 |
| :--- | :--- |
| 压缩包体积（`.zip` / `.ndtheme`） | `<= 12 MB` |
| 解压后总大小 | `<= 25 MB`（流式解压校验，防御 Zip-Bomb） |
| 单包文件数量 | `<= 64` 个 |
| `.swift` 源码体积 | `<= 1.5 MB`（严格 UTF-8） |
| 单张贴图体积与尺寸 | `<= 2 MB`，宽高均 `<= 2048 × 2048`（校验阶段仅读 PNG/JPEG/WebP 文件头，不触发全图解码） |
| 单主题贴图总解码内存（RGBA） | `<= 24 MB` |
| 路径与文件类型安全 | 严禁 `..` 路径穿越、绝对路径、符号链接及外部字体文件（`.ttf` / `.otf` / `.ttc` / `.woff` / `.woff2`） |
| FluxVM 运行时保护 | 每帧最多 `250,000` 步指令、最大调用深度 `32`、最多 `8,192` 次绘图指令；死循环/越界/异常自动回滚画布栈并降级显示安全数字车速 HUD，绝不导致 App 闪退或黑屏 |
| 权限隔离 | 零网络、零文件读写、零系统调用、零硬件/BLE 控制权限 |

---

## 四、创作者本地开发、实时热重载与打包

NinebotDash 主仓库提供零依赖脚本与 macOS 实时热重载预览器：

```bash
# 1. 初始化标准热加载主题脚手架
python3 Tools/theme_pkg.py init ./my_neon_theme --id neon_pulse --name "霓虹脉冲" --author "yourname"

# 2. 启动 macOS 浏览器实时预览（自动每 0.5 秒监听目录修改并热重载！）
swift run NinebotDashPreview --hot-theme ./my_neon_theme --port 9888

# 3. 导出多工况静态渲染图检查效果（待机 / 巡航 / 红线 / 动能回收 / GPS / 导航 / 氮气）
swift run NinebotDashPreview --hot-theme ./my_neon_theme --dump-states ./preview_out

# 4. 本地预检配额与清单规范
python3 Tools/theme_pkg.py validate ./my_neon_theme

# 5. 打包为可转发分享的离线安装包（.ndtheme）
python3 Tools/theme_pkg.py pack ./my_neon_theme -o ./neon_pulse-v1.0.0.ndtheme
```

---

## 五、上架官方主题市场（`NinebotDash-Themes`）与自动更新策略

### 1. 去中心化投稿注册（代码留在你自己的仓库）

官方主题索引仓库地址为 **[`https://github.com/zyfzsi/NinebotDash-Themes`](https://github.com/zyfzsi/NinebotDash-Themes)**（仓库模板也同步保留在主仓库 [`Tools/registry-template/`](../Tools/registry-template/)）。

**创作者无需向 `NinebotDash-Themes` 提交任何 `.swift` 源码或贴图文件！**  
你只需维护自己独立的 GitHub / Gitee / GitCode / AtomGit 主题仓库，向 `zyfzsi/NinebotDash-Themes` 提交 1 个几行的注册文件 PR：`repos/<your-github-id>-<theme_id>.json`：

```json
{
  "repo": "https://github.com/yourname/ninebot-theme-neon-pulse",
  "subpath": "",
  "ref": "main",
  "mirrors": [
    "https://gitee.com/yourname/ninebot-theme-neon-pulse"
  ]
}
```

> **收录说明**：索引仓仅收录作者仓库地址，协议与题材均由作者自行决定（允许 `UNLICENSED` 或任意开源协议，不强制附带 `LICENSE` 文件，也允许同人及第三方 IP 题材）；`authorUrl` 仅允许填写代码托管主页（GitHub / Gitee / GitCode / AtomGit），不得包含微信/QQ/商业引流外链。

PR 通过 `Verify Theme Submission` 自动检查并合并后，`Publish Registry Index` 会自动：
1. 拉取你指定的 `repo` 与 `ref`，校验清单、配额、图片尺寸与安全红线；
2. 锁定当前 40 位 `commitSha` 并为每个文件生成 `SHA-256` 摘要（防止第三方加速节点篡改）；
3. 将 `dist/index.v1.json` 与预览图发布到 `registry-dist` 分支，双端 App 刷新「官方市场」即可一键安装。

### 2. 自动更新检测与本地卸载管理

- **索引端自动同步**：作者后续更新自己仓库的代码或升级 `theme.json` 的 `version` 后，`NinebotDash-Themes` 的 GitHub Actions **每 6 小时自动巡检**所有已注册仓库，自动刷新 `commitSha` 与文件 `SHA-256`（若希望立即生效，也可以在 `NinebotDash-Themes` 发起 PR 或由维护者手动触发 `Publish Registry Index`）。
- **App 启动统一检测与提示**：双端（iOS / Android）**每次启动 App 时**会在后台统一静默检测所有已安装热加载主题（若未安装任何在线主题则零请求）：
  - **官方市场主题**：1 次请求拉取最新 `dist/index.v1.json`，比对版本号与 `commitSha` / 源码 `SHA-256`；
  - **Git 直接导入的独立仓库主题**：自动探测对应分支最新 `theme.json` 与入口源码 `SHA-256`；
  - 检测到任意更新后，首页顶部自动显示 **「发现 N 个主题有更新 · 一键更新」** 提示横幅，主题库右上角按钮高亮为 **`可更新(N)`**，支持一键批量原地热更新或单主题更新。
- **随时一键删除卸载**：用户可在 **主题库主预览区垃圾桶按钮**、**主题详情 `ⓘ` 弹窗**、**官方市场卡片「删除」按钮** 或 **Git / ZIP 页「本地已安装热加载主题」列表**随时删除已安装主题，App 会自动清理本地源码、贴图缓存与编译产物（若当前正在使用会自动切回默认主题）。

---

## 六、国内 Git 加速方案说明

为了保证中国大陆车友无需科学上网也能流畅浏览和下载热加载主题，双端客户端内建多级智能加速引擎（`GitAccelerator`）：

1. **作者侧最佳实践**：在 `theme.json` 与 `repos/<owner>-<id>.json` 的 `mirrors` 字段填写 **Gitee / GitCode / AtomGit** 同步镜像地址，客户端在「智能加速」模式下会**最优先直连国内镜像**。
2. **客户端自动多源回落链路（按优先级）**：
   - `mirrors`（Gitee / GitCode / AtomGit 国内直连）
   - 用户自定义代理前缀（支持 `https://proxy.example.com/` 或 `{url}` 模板）
   - `jsDelivr` 多域名 CDN 池（`cdn.jsdelivr.net` / `fastly.jsdelivr.net` / `testingcf.jsdelivr.net` + `data.jsdelivr.com/.../flat` 零配置仓库文件树发现）
   - 内置 `gh-proxy` 节点池（`gh-proxy.com` / `ghfast.top` / `gh-proxy.org`）
   - GitHub 官方直连（`raw.githubusercontent.com` / `github.com`）
3. **防劫持与熔断机制**：
   - 元数据超时 `3.5s`、文件下载超时 `8s`；
   - 自动识别并拒绝返回 HTML 劫持页/认证页/错误页的伪 200 响应；
   - 官方市场下载强制核验每文件 `SHA-256`，哈希不匹配自动熔断并切换下一节点；
   - 失败节点自动冷却 `10 分钟`，正常节点按 EWMA 延迟动态优选；
   - **防 CDN 分支缓存滞后**：拉取 `registry-dist` 索引或检测 `@main` 分支更新时，客户端自动优先走国内镜像 / 自定义代理 / `gh-proxy` / GitHub Raw（`jsDelivr` 兜底），确保作者推送更新后数分钟内即可被检测到；真正下载主题文件时由于锁定了 40 位不可变 `commitSha`，依然走极速 `jsDelivr` CDN。
   - 在 App 内「主题市场 / 导入 → 国内加速」支持**一键节点测速**与切换「智能加速 / 自定义代理优先 / 直连 GitHub」。
