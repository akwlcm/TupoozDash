# 二次开发声明 / Secondary Development Notice

## 来源

- **原项目**：NinebotDash — 九号全彩仪表跨平台开源自定义投屏工具
- **原作者**：Fancy（`zyfzsi`）
- **原仓库**：https://github.com/zyfzsi/NinebotDash
- **基于版本**：`v1.7.1`（Build 34）
- **许可**：GNU General Public License v3.0 only（GPL-3.0-only），并适用原仓库 `NOTICE` 中的 GPL-3.0 第 7 条附加条款

## 本仓库性质

本仓库为个人自用的**非官方二次开发版本**，不是 NinebotDash 官方发布，也不代表原作者或任何贡献者的观点。原作者未对本衍生版本提供授权、背书或技术支持。

## 修改内容（2026-12-16）

1. 新增突破者（Tupooz）M12 Pro 车机投屏支持：
   - 新增 `TupoozProtocol.kt`（协议常量与线格式）
   - 新增 `AndroidTupoozStreamer.kt`（TCP 4334 推流）
   - 在仪表模型中加入突破者 M12 Pro（1440×720）
2. 新增车机 Wi-Fi 热点直连：
   - 新增 `TupoozWifiConnector.kt`，支持 `CARLINK-*` 隐藏 5 GHz WPA2 SoftAP
   - 新增首页「一键连接车机热点并投屏」与热点设置（SSID、密码、隐藏网络、频段）
   - 支持已连接网段检测：手机已连上 `192.168.10.x` 时可直接开始投屏
3. 新增扫码配置 Wi-Fi：
   - 新增 `TupoozQrParser.kt`，支持标准 Wi-Fi 二维码、JSON、URL/键值及纯 SSID
   - 集成 `zxing-android-embedded` 扫码入口
4. 新增「靠近车辆自动投屏」：
   - 通过系统 `WifiNetworkSuggestion` 注册车机热点，靠近时自动连接
   - 运行时检测到已连上热点且 `192.168.10.x` 网段就绪后自动开始投屏
   - 提供开关；手动停止/断开后不会反复重连，需重新点「一键连接」或重开开关
5. 其他：适配相关 Gradle 依赖、Android 权限与资源。

## 版权与许可

- 原项目版权归 **Fancy（`zyfzsi`）** 及原项目贡献者所有。
- 本衍生版本同样以 **GPL-3.0-only** 发布，完整保留原仓库 `LICENSE`、`NOTICE`、版权声明与源文件 `SPDX-License-Identifier` 头。
- 原项目 `NOTICE` 中的附加条款继续适用，包括但不限于：不得歪曲来源、不得冒充官方发布、不得未经许可使用原作者名义背书、不得将修改版与官方版本混淆。
- `Ninebot`、`Segway`、`九号`、`ZEEHO`、`极核`、`高德地图`、`远驱` 等商标归各自权利人所有；本项目仅出于互操作说明目的提及，与相关厂商无隶属或授权关系。

## 分发提醒

若将本仓库中的代码或编译产物对外公开分发，请先阅读原仓库的 `NOTICE`，并按其要求使用区分度明确的应用名、图标与包名，避免与官方 NinebotDash 安装包混淆。
