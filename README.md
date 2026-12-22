<p align="center">
  <img src="assets/logo/clikey-logo.png" alt="Clikey Logo" width="112" />
</p>

<h1 align="center">Clikey</h1>

<p align="center">
  <strong>轻量、注重隐私的跨平台原生键鼠使用统计与实体键盘热力图工具</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Version-v1.2.0-FF732E?style=flat-square" alt="Version v1.2.0" />
  <img src="https://img.shields.io/badge/macOS-14.0%2B%20(Swift%206)-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20(.NET%208%20WPF)-0078D4?style=flat-square&logo=windows&logoColor=white" alt="Windows 10/11" />
  <img src="https://img.shields.io/badge/Storage-Local%20SQLite3-0F80CC?style=flat-square&logo=sqlite&logoColor=white" alt="Local SQLite3" />
  <img src="https://img.shields.io/badge/Network-Zero%20Telemetry-2EA043?style=flat-square" alt="Zero Telemetry" />
  <img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" />
</p>

---

**Clikey** 是一款面向桌面用户与开发者的本地原生键鼠统计工具，坚持**零后台联网、只读事件监听、高性能低功耗**的设计原则，现已同时提供 **macOS 原生版**与 **Windows 原生版**。双端共享一致的 SQLite v2 幂等数据结构与物理键码标准，支持**零服务器多设备自动整合**（Mac + Windows 无缝融合，重复同步绝不翻倍）。

<p align="center">
  <img src="assets/promo/clikey-promo-01-features.png" alt="Clikey Features" width="49%" />
  <img src="assets/promo/clikey-promo-02-privacy.png" alt="Clikey Privacy" width="49%" />
</p>

---

## 目录

- [核心特性](#核心特性)
- [平台支持与技术栈](#平台支持与技术栈)
- [安装指南](#安装指南)
  - [macOS 安装与构建](#macos-安装与构建)
  - [Windows 安装与构建](#windows-安装与构建)
- [AI Agent 辅助一键安装](#ai-agent-辅助一键安装)
- [跨设备数据整合（macOS & Windows 多机同步）](#跨设备数据整合macos--windows-多机同步)
- [仓库结构](#仓库结构)
- [隐私与安全架构](#隐私与安全架构)
- [测试与开发指南](#测试与开发指南)
- [更新日志与开源协议](#更新日志与开源协议)
- [常见问题（FAQ）](#常见问题faq)

---

## 核心特性

- **双端 6 套实体键盘配列 & 120fps 丝滑热力图**：
  - **macOS & Windows 均完整内置 6 套主流物理配列**：**MacBook 78 键**、**65% 紧凑 68 键**、**75% 84 键**、**80% 标准 TKL 87 键**、**98% 紧凑全尺寸 99 键**、**100% 标准全尺寸 104 键**，支持 `Option ↔ Alt`、`Command ↔ Win` 跨平台键位别名自动联动。
  - macOS 端采用双层隔离的硬件加速 `Canvas` 渲染引擎（零实时毛玻璃/离屏阴影拖累），悬停单键高亮与窗口滚动零重排。
  - Windows 端额外支持读取本机 BIOS 型号与外接 USB / 蓝牙键盘自动匹配配列。
  - 支持**对数（均衡）/ 线性**热力色阶、三套配色主题（熔岩琥珀 / 极光液态 / 冰晶晴空），悬停查看精确次数与占比，点击任意键帽联动筛选其 24 小时敲击节奏。
- **长期洞察、人体工学与分享海报**：
  - **年度活跃热力日历（365 天）**：GitHub 风格全年贡献热力图，统计活跃总天数、当前/最长连续活跃天数（Streak）与单日峰值，点击任意日期直达该日热力图。
  - **时段分布 & 按日趋势双模图表**：单日支持 24 小时 / 48 半小时粒度；近 7 天 / 近 30 天 / 全部历史支持一键切换「按日趋势」，单日 KPI 卡片附带较昨日环比徽章。
  - **左右手与十指人体工学均衡**：基于物理键位自动分析左右手占比与九区手指负载，提示小指过载或单手偏重（无需多采集任何隐私数据）。
  - **一键生成高清分享海报 PNG**：支持复制 @2x 键鼠报告海报到剪贴板或保存为 PNG，轻松分享给朋友。
- **零服务器多设备幂等整合**：
  - 每台设备拥有独立 `device_id`，支持通过 iCloud Drive / OneDrive / Dropbox / Syncthing 共享文件夹自动双向同步，或手动合并导入另一台设备的 `clikey.sqlite`，采用 `MAX` 策略幂等合并，**反复同步 100 次也绝不翻倍**。
- **双端原生自动更新（SHA-256 校验 + 原地自重启）**：
  - macOS 与 Windows 均内置零第三方依赖的自动更新引擎，每 24 小时可自动（或在设置/托盘手动）向 GitHub Releases 查询新版本，仅发送只读版本号查询请求，绝不上传任何用户数据。
  - 自动按系统与架构匹配官方 Release 产物并校验 `.sha256` 完整性，更新前强制刷盘确保零数据丢失，随后安全原地替换并自动重启（可在设置中随时关闭自动检查以保持 100% 离线）。
- **低功耗与原生系统集成**：
  - 内存累加 + 定时批量写入（默认每 30 秒），退出或休眠前自动同步刷盘，休眠唤醒后自动自检恢复监听。
  - 双端支持**开机自动启动**、**静默驻留托盘 / 菜单栏**；macOS 支持关闭主窗口自动隐藏 Dock 图标（纯菜单栏模式）与自定义菜单栏显示样式。
  - **鼠标移动距离统计默认关闭**，关闭时不订阅移动事件以保持极低 CPU 与电量开销。

---

## 平台支持与技术栈

| 平台 | 最低系统要求 | 技术栈 | 热力图渲染与配列 | 原生监听机制 |
| :--- | :--- | :--- | :--- | :--- |
| **macOS** | macOS 14.0 (Sonoma)+，Apple Silicon / Intel | Swift 6、SwiftUI、CoreGraphics Canvas、系统 `libsqlite3`（零第三方依赖） | 双层隔离硬件加速 `Canvas`（6 套主流配列） | `CGEventTap (.listenOnly)` + Secure Input 自动屏蔽 + 唤醒自恢复 |
| **Windows** | Windows 10 / 11 (x64 / arm64) | .NET 8 SDK / Desktop Runtime、WPF、Win32 Raw Input、`Microsoft.Data.Sqlite` | 原生 WPF 矢量控件（6 套主流配列 + 硬件自动识别） | Win32 `WM_INPUT` + `RIDEV_INPUTSINK` 只读零分配监听 |
| **Linux** | — | 暂未提供原生客户端 | — | — |

---

## 安装指南

> **提示**：仓库已配置 GitHub Actions 自动构建发布工作流。推送版本 Tag 后，可直接前往 [GitHub Releases](https://github.com/jevangao/Clikey/releases) 下载对应平台的预编译安装包（macOS Universal `.zip` / Windows 单文件 `.exe`），也可按以下步骤从源码一键构建。

### macOS 安装与构建

#### 1. 准备编译环境

macOS 端无任何第三方包依赖，只需安装 Apple Command Line Tools（或 Xcode 16+，自带 Swift 6 工具链）：

```bash
xcode-select --install
swift --version
```

#### 2. 克隆仓库并打包 `.app`（推荐）

使用 Release 模式打包为标准应用程序 `Clikey.app` 性能最佳（请勿长期使用 Debug 模式日常运行）：

```bash
git clone https://github.com/jevangao/Clikey.git
cd Clikey/macOS
chmod +x Scripts/bundle_app.sh

# 本机架构快速构建（推荐个人安装）
./Scripts/bundle_app.sh

# 或构建 Apple Silicon + Intel 通用二进制（分发给他人）
./Scripts/bundle_app.sh --universal
```

将生成的应用安装到「应用程序」目录并启动：

```bash
rm -rf /Applications/Clikey.app
cp -R build/Clikey.app /Applications/Clikey.app
open /Applications/Clikey.app
```

#### 3. 首次授权「输入监控」权限与开机自启

1. 首次打开 Clikey 后，点击主窗口或菜单栏提示中的 **「前往授权」**。
2. 在 **「系统设置 → 隐私与安全性 → 输入监控」** 中勾选 **Clikey**，重启应用后即开始实时统计。
3. 推荐在应用「偏好设置」中开启 **「开机自动启动」**（基于原生 `SMAppService`），按需开启「启动时静默驻留菜单栏」或「关闭窗口时隐藏 Dock 图标」。

> **关于跨构建保留权限（推荐开发者配置）**：  
> 若未配置固定代码签名证书，`bundle_app.sh` 会使用本地 ad-hoc 签名，每次重新打包会变更二进制哈希，可能导致旧的「输入监控」授权失效。  
> - **临时处理**：打开「系统设置 → 隐私与安全性 → 输入监控」，选中旧的 `Clikey` 点击左下角 **`-`** 移除后，重新启动 `/Applications/Clikey.app` 并授权。  
> - **永久方案**：在 macOS「钥匙串访问 → 证书助理 → 创建证书」中创建名为 `Clikey Local Sign` 的自签名「代码签名」证书（或通过环境变量 `CLIKEY_CODESIGN_IDENTITY` 指定），脚本将自动复用该证书签名以跨构建保留权限。

#### 4. 开发模式直接运行（可选）

```bash
cd macOS
swift run -c release Clikey
```

---

### Windows 安装与构建

#### 1. 准备编译环境

需要安装 **Git** 与 **.NET 8 SDK**（Windows 10 / 11）：

```powershell
winget install --id Git.Git -e
winget install --id Microsoft.DotNet.SDK.8 -e
```

安装完成后重启终端，确认版本：

```powershell
dotnet --version
```

#### 2. 克隆仓库并打包单文件 `Clikey.exe`（推荐）

```powershell
git clone https://github.com/jevangao/Clikey.git
cd Clikey

# 方式 A：生成便携单文件（体积更小，要求目标机器已安装 .NET 8 Desktop Runtime）
.\Windows\Scripts\publish_windows.ps1

# 方式 B：生成完全独立自包含单文件（无需目标机器预装 .NET 运行时，开箱即用）
.\Windows\Scripts\publish_windows.ps1 -SelfContained
```

产物位于 `Windows\publish\Clikey.exe`，可放到任意固定目录双击运行，并在「偏好设置」中开启「开机自动启动（静默常驻托盘）」。

#### 3. 开发模式直接运行（可选）

```powershell
dotnet run --project Windows\src\Clikey.App\Clikey.App.csproj -c Release
```

> **Windows 监听提示**：Windows 端基于只读 Raw Input API，无需内核驱动。若日常频繁使用以「管理员权限」运行的窗口（如管理员终端或部分游戏），建议也以管理员身份启动 Clikey 以捕获高权限窗口的输入。

---

## AI Agent 辅助一键安装

如果你正在使用 **Antigravity、Claude Code、Cursor、Codex CLI、GitHub Copilot CLI** 等具备终端能力的 AI Coding Agent，可直接复制以下提示词发送给 Agent，自动完成环境检查、拉取源码、编译测试与安装启动。

### 给用户的复制即用提示词

```text
请帮我在当前电脑上从 GitHub 安装并构建 Clikey（https://github.com/jevangao/Clikey）：
1. 根据当前操作系统（macOS 或 Windows）阅读仓库 README.md 中的对应安装步骤；
2. 检查所需编译器与运行环境（macOS 检查 xcode-select / Swift 6，Windows 检查 .NET 8 SDK），如有缺失先提示或协助安装；
3. 克隆仓库并运行对应平台的单元测试与 Release 打包脚本（macOS 使用 macOS/Scripts/bundle_app.sh 并安装到 /Applications/Clikey.app，Windows 使用 Windows\Scripts\publish_windows.ps1 -SelfContained）；
4. 启动应用并告诉我首次权限或运行所需的最后一步操作。
```

### 给 AI Agent 的自动化安装规范

若你是负责执行安装任务的 AI Agent，请按以下标准步骤执行：

1. **识别目标平台与本地环境**
   - **macOS**（`uname -s == Darwin`）：检查 `sw_vers`（需 `>= 14.0`）与 `swift --version`（需 Swift 6.0+）；若未安装工具链，引导用户执行 `xcode-select --install`。
   - **Windows**（PowerShell）：检查 `dotnet --list-sdks` 是否存在 `8.x`；若缺失，执行 `winget install --id Microsoft.DotNet.SDK.8 -e`。
2. **获取最新代码**
   - 非 Clikey 仓库目录：`git clone https://github.com/jevangao/Clikey.git`。
   - 已在仓库目录：`git pull --ff-only origin main`。
3. **运行测试并生成 Release 产物**
   - **macOS**：
     ```bash
     cd macOS
     swift test
     chmod +x Scripts/bundle_app.sh
     ./Scripts/bundle_app.sh
     rm -rf /Applications/Clikey.app && cp -R build/Clikey.app /Applications/Clikey.app
     ```
   - **Windows**：
     ```powershell
     dotnet test Windows\Clikey.sln
     .\Windows\Scripts\publish_windows.ps1 -SelfContained
     ```
4. **启动与权限收尾**
   - **macOS**：执行 `open /Applications/Clikey.app`，并明确提示用户在 **「系统设置 → 隐私与安全性 → 输入监控」** 勾选 **Clikey**（覆盖旧版时提醒先点 `-` 移除旧条目再重新勾选）。
   - **Windows**：启动 `Windows\publish\Clikey.exe`，说明系统托盘操作及按需开启开机自启/跨设备同步目录。

---

## 跨设备数据整合（macOS & Windows 多机同步）

如果你同时使用多台电脑（例如一台 MacBook + 一台 Windows 台式机），Clikey 提供两种完全离线、**零服务器、幂等不翻倍**的数据整合方式：

### 方式一：共享云盘文件夹自动同步（强烈推荐）

1. 在你的 **iCloud Drive / OneDrive / Dropbox / 坚果云 / Syncthing** 中新建一个共享文件夹（例如 `ClikeySync`）。
2. 在每台设备的 Clikey **「偏好设置 → 跨设备数据整合」** 中：
   - 可自定义好记的「本机设备名称」（如 `MacBook Pro`、`公司 Windows`）；
   - 点击 **「选择目录」** 指向上述同一个共享文件夹；
   - 保持开启 **「每 5 分钟自动后台同步」**（也可随时点击工具栏或菜单栏的「同步」按钮手动立即同步）。
3. **工作原理（为什么绝不冲突、绝不翻倍）**：
   - 每台设备仅原子写入**自己专属**的文件 `clikey-device-<device_id>.json`，绝不直接读写共享 SQLite，彻底避免云盘文件锁与冲突副本；
   - 读取其他设备的快照时，按 `(device_id, date, slot, key_code)` 采用 `MAX(count)` 幂等合并，同一文件同步任意次都不会导致数字翻倍；
   - 快照中依然只含日期、半小时槽位、物理键码与计数，人类可读可审计，零文本/顺序隐私风险。

### 方式二：手动导入外部 `clikey.sqlite`

macOS 与 Windows 双端均可在 **「偏好设置」** 中点击 **「导入 / 合并 clikey.sqlite」**，直接选择另一台设备的数据库文件完成幂等合并。

本地默认数据库位置：
- **macOS**：`~/Library/Application Support/Clikey/clikey.sqlite`
- **Windows**：`%LocalAppData%\Clikey\clikey.sqlite`

---

## 仓库结构

```text
Clikey/
├── .github/workflows/
│   ├── ci.yml                      # macOS + Windows 双端自动测试与编译 CI
│   └── release.yml                 # Tag 触发自动构建通用二进制与单文件 Release
├── macOS/                          # macOS 原生应用（macOS 14+, Swift 6, 零第三方依赖）
│   ├── Package.swift               # Swift Package Manager 清单
│   ├── Sources/Clikey/
│   │   ├── App/                    # 应用入口、AppState 状态协调与定时刷新/同步管线
│   │   ├── Models/                 # 跨平台键码、6 套物理配列、人体工学与同步模型
│   │   ├── Services/               # CGEventTap 监听、SQLite v2 幂等存储、开机自启、海报渲染
│   │   └── Views/                  # Canvas 热力图/趋势图/年度热历、人体工学卡片、仪表盘、设置
│   ├── Tests/ClikeyTests/          # 核心模型、配列、幂等同步与海报生成单元测试
│   └── Scripts/bundle_app.sh       # Release / Universal 编译、图标生成、签名与 .app 打包脚本
├── Windows/                        # Windows 原生应用（.NET 8 + WPF）
│   ├── Clikey.sln                  # Visual Studio / dotnet 解决方案
│   ├── src/Clikey.Core/            # 跨平台键码、6 套配列、机型识别、SQLite v2 幂等存储与目录同步
│   ├── src/Clikey.App/             # WPF 仪表盘、零分配 Raw Input 监听、托盘快捷卡、同步设置
│   ├── tests/Clikey.Core.Tests/    # 核心逻辑、幂等合并与双向目录同步单元测试
│   └── Scripts/publish_windows.ps1 # 单文件发布脚本（便携版 / 自包含版 / arm64）
├── assets/
│   ├── logo/                       # 共享品牌 SVG / PNG 图标
│   └── promo/                      # 功能与隐私展示图
├── CHANGELOG.md                    # 版本更新日志
├── LICENSE                         # MIT 开源许可证
└── README.md
```

---

## 隐私与安全架构

1. **只读事件监听，不拦截输入**：
   - macOS 使用 `CGEvent.tapCreate(..., options: .listenOnly, ...)`；
   - Windows 使用 Win32 Raw Input `WM_INPUT` + `RIDEV_INPUTSINK`（不使用可拦截按键的 `WH_KEYBOARD_LL` 钩子）。
2. **仅存储无序计数**：事件到达瞬间仅更新对应 `(device_id, date, slot, key_code)` 的计数整数，**不记录任何时间戳流、敲击序列、组合顺序或输入字符**，无法反推任何文本内容。
3. **系统安全输入自动屏蔽**：在 macOS 密码框或系统安全输入框激活（`IsSecureEventInputEnabled() == true`）时，底层监听自动屏蔽。
4. **零遥测与可控网络边界**：应用不包含任何远程上报或遥测逻辑，所有键鼠统计数据 100% 留存在本机（及用户自主选择的本地/云盘同步目录）。自动更新功能仅向公开的 GitHub Releases API 发送只读 GET 请求并校验 `.sha256`，可在偏好设置中随时关闭以保持 100% 离线。

---

## 测试与开发指南

### 运行 macOS 单元测试

```bash
cd macOS
swift test
```

### 运行 Windows 单元测试

```powershell
dotnet test Windows\Clikey.sln
```

---

## 更新日志与开源协议

- 完整版本演进记录请参阅 [CHANGELOG.md](CHANGELOG.md)。
- 本项目基于 [MIT License](LICENSE) 开源。

---

## 常见问题（FAQ）

**Q1：macOS 打包新版本后，已经勾选了「输入监控」但仍然提示未授权或键盘不计数怎么办？**  
由于未配置固定证书时 `bundle_app.sh` 使用 ad-hoc 签名，新构建会改变程序哈希。请前往「系统设置 → 隐私与安全性 → 输入监控」，选中旧的 `Clikey` 点击 **`-`** 彻底移除，然后重新启动 `/Applications/Clikey.app` 并在弹出的设置中重新勾选即可。若希望一劳永逸，可在钥匙串创建名为 `Clikey Local Sign` 的自签名代码签名证书。

**Q2：同一份数据库或同步目录反复导入/同步多次，历史数字会翻倍吗？**  
**不会**。从 `v1.1.0` 起，双端均采用基于 `device_id` 的 SQLite Schema v2，跨设备合并对每台设备的每个半小时键位计数取 `MAX(count)`，无论重复同步多少次都严格幂等；对旧版 `v1.0.x` 数据库导入也会生成确定性设备 ID 保证不翻倍。

**Q3：为什么默认关闭「鼠标移动距离」统计？**  
高频鼠标移动事件每秒可触发上百次唤醒。默认关闭时底层不会订阅鼠标移动事件（Windows 端首字节快速跳过），可最大程度降低笔记本功耗与 CPU 占用；如有需要，可在「鼠标使用统计」卡片或「偏好设置」中随时开启。

**Q4：如何彻底卸载或重置本地统计数据？**  
- **仅清空统计数据**：在应用「偏好设置」中点击「清空所有统计数据」，或删除对应平台的 `clikey.sqlite`（以及 `-wal`、`-shm` 文件）。
- **macOS 卸载**：退出应用后删除 `/Applications/Clikey.app` 与 `~/Library/Application Support/Clikey/`。
- **Windows 卸载**：退出托盘程序后删除 `Clikey.exe` 与 `%LocalAppData%\Clikey\`。
