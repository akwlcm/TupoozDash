# 二次开发声明 / Secondary Development Notice

## 来源

- **原项目**：NinebotDash — 九号全彩仪表跨平台开源自定义投屏工具
- **原作者**：Fancy（`zyfzsi`）
- **原仓库**：https://github.com/zyfzsi/NinebotDash
- **本仓库**：https://github.com/akwlcm/TupoozDash
- **衍生应用名**：TupoozDash
- **Android 包名**：`com.akwlcm.tupoozdash`
- **iOS Bundle ID**：`com.akwlcm.tupoozdash`
- **基于版本**：`v1.7.1`（Build 34）
- **许可**：GNU General Public License v3.0 only（GPL-3.0-only），并适用原仓库 `NOTICE` 中的 GPL-3.0 第 7 条附加条款

## 本仓库性质

本仓库为个人自用的**非官方二次开发版本**，不是 NinebotDash 官方发布，也不代表原作者或任何贡献者的观点。原作者未对本衍生版本提供授权、背书或技术支持。

## 修改内容（2026-12-16）

1. 新增突破者（Tupooz）M12 Pro 车机投屏支持：
   - 新增 `TupoozProtocol.kt`（协议常量与线格式）
   - 新增 `AndroidTupoozStreamer.kt`（TCP 4334 推流）
   - 在仪表模型与画布中加入突破者 M12 Pro（1024×512）
   - 对齐官方 H.264 参数：1024×512、High profile、level 3.1，按车机 `(2,1)` 能力上报及 150ms 超时复送 SPS/PPS config（最多两次）
2. 新增车机 Wi-Fi Direct（P2P）直连：
   - 新增 `TupoozP2pConnector.kt`，通过 `WifiP2pManager` 发现并连接车机 P2P 设备，读取 `groupOwnerAddress` 后连接 4334 端口
   - 支持按已保存的 P2P 设备自动重连，首次可从设备列表手动选择（含「显示全部」开关）
   - 车机为 Group Owner，手机作为客户端；组网后等待 `p2p*` 网卡 IPv4 就绪再推流
   - 保留 `TupoozWifiConnector.kt` 作为 `CARLINK-*` 隐藏 5 GHz WPA2 SoftAP 的备用连接能力
3. 新增扫码配置：
   - 新增 `TupoozQrParser.kt`，支持标准 Wi-Fi 二维码、JSON、URL/键值及纯 SSID
   - 集成 `zxing-android-embedded` 扫码入口
4. 新增「靠近车辆自动投屏」：
   - 开启后自动按已保存的车机 P2P 设备发起 Wi-Fi Direct 重连，组网成功后自动开始投屏
   - 提供开关；手动停止/断开后不会反复重连，需重新点连接或重开开关
5. 其他：适配相关 Gradle 依赖、Android 权限、P2P 扫描界面与资源。

## 版权与许可

- 原项目版权归 **Fancy（`zyfzsi`）** 及原项目贡献者所有。
- 本衍生版本同样以 **GPL-3.0-only** 发布，完整保留原仓库 `LICENSE`、`NOTICE`、版权声明与源文件 `SPDX-License-Identifier` 头。
- 原项目 `NOTICE` 中的附加条款继续适用，包括但不限于：不得歪曲来源、不得冒充官方发布、不得未经许可使用原作者名义背书、不得将修改版与官方版本混淆。
- `Ninebot`、`Segway`、`九号`、`ZEEHO`、`极核`、`高德地图`、`远驱` 等商标归各自权利人所有；本项目仅出于互操作说明目的提及，与相关厂商无隶属或授权关系。

## 分发提醒

本仓库已按原仓库 `NOTICE` 的附加条款进行区分：应用显示名为 **TupoozDash**，仓库名为 **TupoozDash**，Android 包名与 iOS Bundle ID 为 `com.akwlcm.tupoozdash`，并替换了官方图标。公开分发时仍须保留原版权、`LICENSE`、`NOTICE` 及 SPDX 头，并明确标注非官方衍生版本。
