## 变更说明 / Summary

<!-- 请简述本次 PR 的设计灵感、功能改动或修复内容 -->
<!-- 💡 主题创作者提示：如果你想独立维护自己的主题仓库、免等待主 App 发版即可让双端车友一键热加载安装与自动接收更新，推荐直接向官方主题索引仓 https://github.com/zyfzsi/NinebotDash-Themes 提交仓库注册 PR（只需 5 行 JSON，无需提交代码到官方仓，详见 docs/HOT_THEME_REPO_SPEC.md）！ -->

- **变更类型**：[ ] 内置社区仪表主题（`Community/*Theme.swift`） / [ ] 功能增强 / [ ] Bug 修复 / [ ] 文档改进
- **适配范围**（主题 PR 必填）：品牌（`all` / `ninebot` / `zeeho`）与屏幕尺寸（`all` / `4.3inch` / `5inch` / `6.2inch` / `7inch`）

## 效果预览与测试验证 / Preview & Verification

<!-- 主题 PR 请在此贴出 3×3 评审总览图（不要把 3×3 拼图提交进 Git，仅提交 <= 150 KB 的单张 preview.jpg；无 Mac 环境可注明“等待 CI 生成 Artifact 后补图”） -->

- [ ] 已运行 `python3 Tools/sync_themes.py --check` 通过
- [ ] 已运行 Swift 测试（`swift run NinebotDashPreview --self-test && swift test`）或等待 macOS CI 验证
- [ ] 已运行 Android 单元测试 / 构建（`./gradlew :core:test :app:testDebugUnitTest :app:assembleDebug`）或等待 CI 验证
- [ ] （仅主题 PR）`assets/community/<id>/preview.jpg` 已压缩至 `<= 150 KB`（且仅提交 1 张主图）
- [ ] （仅主题 PR）已填写 `author` 与 GitHub 主页 `authorUrl`（推荐填写，方便车友在画廊直达你的主页）

## 版权归属与开源协议知情确认（合入前必选）

- [ ] **原创与无侵权声明**：本 PR 提交的代码与视觉设计为本人原创（或本人拥有完整著作权并有权以 GPL-3.0 对外开源），不包含未经授权的第三方动漫/游戏 IP、车企注册商标 Logo、商业水印或第三方闭源软件逆向代码/资源。
- [ ] **GPL-3.0-only 与 NOTICE 知情同意**：本人已知悉并同意本 PR 以项目 **[GPL-3.0-only](LICENSE)** 协议及 **[NOTICE](NOTICE)**（GPL-3.0 第 7 条署名保留与品牌防混淆条款）合入 NinebotDash 并随版本公开分发。本人理解：合入后代码将不可撤销地按 GPL-3.0 开源授权，任何遵守 GPL-3.0 与 `NOTICE` 保留署名及非混淆要求的第三方均可合规复用或适配本代码。
- [ ] **创作者版权头**：新增的社区主题/独立源文件顶部已保留本人版权头与 `SPDX-License-Identifier: GPL-3.0-only`（`Tools/sync_themes.py` 转译 Kotlin 时会自动保留你的版权署名）。
