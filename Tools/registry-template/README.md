# NinebotDash 官方社区主题索引仓库（NinebotDash-Themes）

本仓库是 **NinebotDash** 双端（iOS / Android）应用内「主题市场」的去中心化索引源。  
**社区作者完全无需把源码和贴图提交到本仓库**——只需维护自己的独立 GitHub / Gitee / GitCode / AtomGit 仓库，向本仓库 `repos/` 目录提交一个 5–10 行的 JSON 注册文件 PR，CI 会自动校验、锁定 40 位 `commitSha`、计算每文件 `SHA-256` 指纹并发布到 `registry-dist` 分支的 `dist/index.v1.json`。

- 完整主题包规范与国内加速机制：👉 [**热加载主题仓库与主题市场规范（HOT_THEME_REPO_SPEC.md）**](https://github.com/zyfzsi/NinebotDash/blob/main/docs/HOT_THEME_REPO_SPEC.md)
- 仪表盘车机 UI 人因与避让规范：👉 [**仪表盘设计规范 v3.5**](https://github.com/zyfzsi/NinebotDash/blob/main/docs/DASHBOARD_DESIGN_SPEC.md)

---

## 3 步上架你的主题（免等主 App 发版）

1. **创建你自己的独立主题仓库**（可直接复制本仓库 `template/` 目录，或用主仓库 `python3 Tools/theme_pkg.py init` 一键生成）：
   - 包含 `theme.json`、`*Theme.swift`，以及可选 `preview.jpg`（推荐 848×480 JPEG）、`assets/*.png` 与可选 `LICENSE`（协议由作者自行决定，支持 `UNLICENSED` / `MIT` / `GPL-3.0-only` 等，也可不附）。
   - 强烈建议同时在 **Gitee / GitCode / AtomGit** 配置同步镜像，国内车友在 App 内下载将最优先秒开直连！
2. **在本地预检与实时热重载预览**：
   ```bash
   python3 Tools/theme_pkg.py validate /path/to/your-theme
   swift run NinebotDashPreview --hot-theme /path/to/your-theme --port 9888
   ```
3. **提交 PR 到本仓库 `repos/<your-github>-<theme_id>.json`**（仅提交这 1 个注册文件，不要把你的源码提交到这里）：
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
   PR 通过 `Verify Theme Submission` 自动检查并合并后，`Publish Registry Index` 会自动刷新 `registry-dist` 分支的 `dist/index.v1.json`，所有双端车友打开「主题市场」即可一键热加载安装！

---

## 后续如何推送主题更新？

- 作者只需直接向**你自己的主题仓库**推送新代码（建议同步升级 `theme.json` 中的 `"version"`，例如 `1.0.0` → `1.0.1`）。
- 本仓库 CI **每 6 小时自动巡检**所有已注册仓库并刷新 `commitSha` 与文件 `SHA-256` 指纹（若想立刻刷新，也可请维护者手动触发 `Publish Registry Index`）。
- 双端车友**每次启动 NinebotDash App 时**都会自动在后台统一检测已安装主题的新版本，一旦发现更新会在首页顶部弹出 **「发现 N 个主题有更新 · 一键更新」** 横幅，点一下即可原地热更新！

---

## 收录说明

- **协议与题材自由**：主题协议由作者自行决定（支持 `UNLICENSED` 不开源许可，或 `MIT`、`GPL-3.0-only` 等任意协议，不强制附带 `LICENSE` 文件），创作题材不限（允许同人及各类第三方 IP 二创）。本仓库仅作为去中心化仓库地址索引，代码与素材归各主题仓库作者所有。
- **主页链接规范**：`authorUrl` 仅允许填写代码托管主页（GitHub / Gitee / GitCode / AtomGit），不得填写微信、QQ 群、二维码或商业/倒卖引流外链。
- **体积与沙盒配额**：遵守 `HOT_THEME_REPO_SPEC.md` 中的体积与安全沙盒配额（单包 ≤ 12 MB / 解压 ≤ 25 MB / 最多 64 文件 / 禁外部字体 / 单图 ≤ 2048×2048 且总贴图 RGBA ≤ 24 MB / 禁止占用内置保留 ID）。

---

## 仓库目录结构

- `repos/`：社区主题注册清单（每个主题一个 `*.json`，仅填作者自己的仓库地址）
- `template/`：最小可运行主题仓库模板（含响应式 `NeonPulseTheme.swift`）
- `scripts/build_registry.py`：CI 校验、锁定 `commitSha` 与 `dist/index.v1.json` 聚合生成脚本
- `.github/workflows/`：PR 自动校验与 `registry-dist` 索引自动发布流水线
