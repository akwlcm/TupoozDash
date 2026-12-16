## NinebotDash v1.7.1 (Build 34) 更新说明

### 特别感谢 · 主题市场上新与社区贡献

打开双端 App 内 **「主题库 → 主题市场」** 即可免发版一键热加载安装以下全部新增官方与社区主题（内置国内镜像加速与启动自动更新提醒）：

- **[@Emilitiy](https://github.com/Emilitiy)（Duang · [`NinebotDash-Themes#4`](https://github.com/zyfzsi/NinebotDash-Themes/pull/4)）—— 热加载主题「EVA 终端」（`hot.emilitiy.eva_nerv_console`）**：
  - NERV 座舱语言无框仪表：全屏蜂窝底纹、45° 危险斜纹、琥珀单线描边与切角面板，电量走分段色块，六边形档位徽章随档位切换立绘，中段展示机体 G 值曲线、同步率与蓝绿负载条，驻车触发全屏危险带。
- **[@wsxlma](https://github.com/wsxlma)（小刘不柒糖 · [`NinebotDash-Themes#3`](https://github.com/zyfzsi/NinebotDash-Themes/pull/3)）—— 热加载主题「RIDE DASH」（`hot.wsxlma.ride_dash_eva`）**：
  - 1:1 复刻 RIDE DASH OS v0.5-EVA 机甲仪表：尖顶蜂巢网格、上下斜纹警示带、自绘切角斜体数字（幽灵零补位）、档位双线六边形、输出与量程条、胎压与同步曲线底栏；警告/超载/驻车三种全屏状态联动，蜂巢底色随档位切换并带专属氮气特效。
- **[@SilenceXSJ](https://github.com/SilenceXSJ)（[`NinebotDash-Themes#2`](https://github.com/zyfzsi/NinebotDash-Themes/pull/2)）—— 两款热加载独立常驻主题**：
  - **「EVA X1 · 初号机」（`hot.silencexsj.eva_x1`）**：选中即开启八角传送门唤醒初号机踏裂地面，不挑档位或无档位信号也可常驻，车速、功率与氮气持续驱动机体灯光。
  - **「EVA X2 · 贰号机」（`hot.silencexsj.eva_x2`）**：选中即触发交叉斩击与碎片过场，红甲、四眼与刀锋随出力与氮气点亮，同样支持任意档位常驻。
- **官方热加载主题新增与升级（[@Fancy](https://github.com/zyfzsi)）**：
  - **「库洛米 · 甜酷日记」（`hot.zyfzsi.kuromi`）**：全新粉黑甜酷 Live2D 动态壁纸主题，每个档位拥有专属探头分镜与萌系表情，切档触发跳跃轨迹、缎带扫光与星屑特效，开启氮气秒变 3D 射线暴走冲刺形态。
  - **「MiSport」（`hot.zyfzsi.misport` v1.1.1）**：升级支持全屏通透自定义静态壁纸并优化底栏高度。
- **社区功能 PR 贡献**：
  - 感谢 **[@dowevip](https://github.com/dowevip)**（#128、#130）贡献 **25 km/h 速度表满刻度模式**并修复 `SIX STARS` / `OUT & PROUD` 的续航显示与 BLE 轮询。
  - 感谢 **[@Nice-Ljn](https://github.com/Nice-Ljn)**（#135）贡献 **极核（ZEEHO）已记忆仪表自动重连**。
  - 感谢 **[@Owen-SuQ](https://github.com/Owen-SuQ)**（#133）与 **[@LeavesYZ](https://github.com/LeavesYZ)**（#129）协助定位 Android 11+ TTS 引擎可见性与续航模式切换需求。

### 新增功能与体验升级

- **外置控制器新增支持「雁鑫（VIT MCU）」只读蓝牙接入（iOS / Android 双端）**：
  - 支持通过设备名与 `"VIT"` 厂商广播签名自动发现（改名控制器亦可识别）、自动探测新旧握手协议与可选 **4 位蓝牙密码**；全程严格只读，实时解析母线电压、母线/相电流（含静止功率级归零消漂）、功率、机械转速换算车速、MOS/电机温度、档位、刹车与故障码，并自动读取极对数、轮周长、传动比、额定电压、最大母线电流与固件版本。
- **新增 25 km/h 速度表满刻度选项**：
  - 适配国标低速场景，支持将速度表满刻度切至 `25 km/h`（同步适配实时显示上限与流光速域频谱比例）。
- **极核（ZEEHO）已记忆仪表自动重连**：
  - 双端支持在发现已保存的极核仪表后自动重连，减少每次手动操作。
- **九号 4.3 寸仪表字体颜色调节 + 自定义壁纸 0% 压暗自由度**：
  - 4.3 寸屏现与 5 寸 / 7 寸屏一样支持调节字体颜色；自定义静态壁纸压暗遮罩下限由 `38%` 放宽至 `0%`（附可读性提示）。
- **九号剩余续航模式切换与新手引导精简**：
  - 双端蓝牙设置新增 **「标准预估 (`0x25`) / 动态精准 (`0xAF`)」** 剩余续航切换；精简首次引导流程，移除打开官方「九号出行」步骤并补充投屏前 Wi-Fi 检查提示。

### 稳定性与问题修复

- 修复九号蓝牙 VCU `0x03` 误判开机以及投屏中途车辆通电未重新拉起 TFT 屏幕的问题；修复 Android 11+ 未声明 `TTS_SERVICE` 导致部分机型导航语音不播报的问题；修复 Dz110P Mk2 档位标签显示、`SIX STARS` / `OUT & PROUD` 续航与 BLE 轮询、极核自动重连状态复位等若干 bug（笑），整体更稳更顺。

## 安装与使用指引

1. **iOS（`iOS 16.0+` arm64）**：下载 **`NinebotDash-1.7.1-build34-unsigned.ipa`**（Bundle ID：`com.zyfzsi.ninebotdash`），通过 **TrollStore** 直接安装，或使用 **Sideloadly / AltStore / SideStore / 爱思助手** 签名安装。
2. **Android / 鸿蒙（`Android 8.0+`）**：下载 **`NinebotDash-Android-1.7.1-build34-release.apk`** 直接安装（同签名支持无缝覆盖升级），授予位置（建议「始终允许」）、附近设备/蓝牙及通知权限即可。
3. **九号一键配对免开官方 App**：彻底关闭官方「九号出行」后台，车辆通电靠近车头，在首页进入「九号车辆蓝牙 → 扫描并一键配对」，待提示车机就绪后短按车上 P 键即可完成配对并自动开启投屏开屏联动；如已备好离线凭证也可手动导入（优先读取）。不配对蓝牙时同样支持手机 GPS + 惯导测速。
4. **极核仪表、主题市场与投屏提示**：九号连上仪表 Wi-Fi（Android 支持 Wi-Fi Direct 直连）后点击「开始投屏」即可；极核 6.2 寸与 AE3 5 寸用户在「设置 → 仪表尺寸」选择对应型号、连上仪表 Wi-Fi 即可投屏（支持已记忆仪表自动重连，极核 6.2 寸支持 `60 FPS`）。打开「主题库 → 主题市场 / 导入」可随时热加载新主题，不投屏时也可直接切换为 **手机全屏横屏仪表模式** 使用。
