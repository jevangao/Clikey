<p align="center">
  <img src="assets/logo/clikey-logo.png" alt="Clikey Logo" width="112" />
</p>

<h1 align="center">Clikey</h1>

<p align="center">
  <strong>轻量、注重隐私的跨平台原生键鼠使用统计与实体键盘热力图工具</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.0%2B%20(Swift%206)-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Windows-10%20%2F%2011%20(.NET%208%20WPF)-0078D4?style=flat-square&logo=windows&logoColor=white" alt="Windows 10/11" />
  <img src="https://img.shields.io/badge/Storage-Local%20SQLite3-0F80CC?style=flat-square&logo=sqlite&logoColor=white" alt="Local SQLite3" />
  <img src="https://img.shields.io/badge/Network-Zero%20Telemetry-2EA043?style=flat-square" alt="Zero Telemetry" />
</p>

---

**Clikey** 是一款面向桌面用户与开发者的本地原生键鼠统计工具，坚持**零后台联网、只读事件监听、高性能低功耗**的设计原则，现已同时提供 **macOS 原生版**与 **Windows 原生版**。双端采用完全一致的 SQLite 数据表结构与物理键码标准，支持跨设备数据导出与数据库合并。

---

## 目录

- [核心特性](#核心特性)
- [平台支持与技术栈](#平台支持与技术栈)
- [安装指南](#安装指南)
  - [macOS 安装与构建](#macos-安装与构建)
  - [Windows 安装与构建](#windows-安装与构建)
- [AI Agent 辅助一键安装](#ai-agent-辅助一键安装)
- [仓库结构](#仓库结构)
- [数据存储、导出与跨设备合并](#数据存储导出与跨设备合并)
- [隐私与安全架构](#隐私与安全架构)
- [测试与开发指南](#测试与开发指南)
- [常见问题（FAQ）](#常见问题faq)

---

## 核心特性

- **实体键盘热力图与多配列支持**：
  - **macOS**：MacBook 78 键 ANSI 真实键帽比例，底层采用双层隔离的硬件加速 `Canvas` 绘制，悬停单键高亮与窗口滚动零重排、高帧率顺滑响应。
  - **Windows**：内置 **6 套主流物理键盘配列**（65% 68 键、75% 84 键、80% TKL 87 键、98% 紧凑全尺寸、100% 104 键、MacBook 78 键），支持自动读取 BIOS 型号与机身形态智能匹配配列，检测到外接 USB / 蓝牙键盘时提示并支持随时切换。
  - 支持**对数（均衡）/ 线性**热力色阶、三套主题配色（熔岩琥珀 / 极光液态 / 冰晶晴空），悬停查看精确次数与占比，点击任意键帽联动筛选其 24 小时敲击节奏。
- **分时段活跃分布**：支持按小时（24 柱）与按半小时（48 柱）查看键盘与鼠标的交互曲线，快速定位每日峰值工作时段。
- **鼠标统计与省电设计**：统计左键、右键、中键/侧键及滚轮滚动次数（自动过滤触控板惯性滚动噪声）；**鼠标移动距离统计默认关闭**，关闭时不订阅移动事件以保持极低 CPU 与电量开销。
- **内存聚合 + 定时安全刷盘**：高频按键仅在内存中累加，默认每 30 秒批量 UPSERT 写入本地 SQLite，应用退出或系统休眠/关机前自动同步刷盘；关闭主窗口后自动驻留顶部菜单栏（macOS）或系统托盘（Windows）静默运行。
- **严格隐私保护**：仅按「本地日期 + 半小时时段 + 物理键位」累计次数，**绝不记录按键顺序、输入字符、密码或窗口内容**，全程无任何网络请求。

---

## 平台支持与技术栈

| 平台 | 最低系统要求 | 技术栈 | 热力图渲染与配列 | 原生监听机制 |
| :--- | :--- | :--- | :--- | :--- |
| **macOS** | macOS 14.0 (Sonoma)+，Apple Silicon / Intel | Swift 6、SwiftUI、CoreGraphics Canvas、系统 `libsqlite3`（零第三方依赖） | 双层隔离硬件加速 `Canvas`（MacBook 78 键 ANSI） | `CGEventTap (.listenOnly)` + Secure Input 自动屏蔽 |
| **Windows** | Windows 10 / 11 (x64) | .NET 8 SDK / Desktop Runtime、WPF、Win32 Raw Input、`Microsoft.Data.Sqlite` | 原生 WPF 矢量控件（6 套主流配列 + 硬件自动识别） | Win32 `WM_INPUT` + `RIDEV_INPUTSINK` 只读监听 |
| **Linux** | — | 暂未提供原生客户端 | — | — |

---

## 安装指南

目前项目提供源码一键打包脚本与本地构建方式，以下分别说明 **macOS** 与 **Windows** 的完整安装步骤。

### macOS 安装与构建

#### 1. 准备编译环境

macOS 端无任何第三方包依赖，只需安装 Apple Command Line Tools（或完整版 Xcode 16+，自带 Swift 6 工具链）：

```bash
xcode-select --install
```

可通过以下命令确认 Swift 版本（需 Swift 6.0 及以上）：

```bash
swift --version
```

#### 2. 克隆仓库并打包 `.app`（推荐）

使用 Release 模式打包为标准应用程序 `Clikey.app` 性能最佳（请勿长期使用 Debug 模式日常运行）：

```bash
git clone https://github.com/jevangao/Clikey.git
cd Clikey/macOS
chmod +x Scripts/bundle_app.sh
./Scripts/bundle_app.sh
```

打包完成后，将生成的应用移入系统「应用程序」目录并启动：

```bash
rm -rf /Applications/Clikey.app
cp -R build/Clikey.app /Applications/Clikey.app
open /Applications/Clikey.app
```

#### 3. 首次授权「输入监控」权限

1. 首次打开 Clikey 后，点击主窗口或菜单栏提示中的 **「前往授权」**。
2. 在 **「系统设置 → 隐私与安全性 → 输入监控」** 中勾选 **Clikey**，如应用提示需重启则重启一次即可开始实时统计。

> **关于跨构建保留权限（推荐开发者配置）**：  
> 若未配置固定代码签名证书，`bundle_app.sh` 会使用本地 ad-hoc 签名，每次重新打包都会变更二进制哈希，可能导致系统设置里原有的「输入监控」授权失效。  
> - **临时处理**：打开「系统设置 → 隐私与安全性 → 输入监控」，选中旧的 `Clikey` 点击左下角 **`-`** 移除后，重新打开 `/Applications/Clikey.app` 并授权。  
> - **永久方案**：在 macOS「钥匙串访问 → 证书助理 → 创建证书」中创建一个名为 `Clikey Local Sign` 的自签名「代码签名」证书（或通过环境变量 `CLIKEY_CODESIGN_IDENTITY` 指定已有证书），`bundle_app.sh` 会自动使用该证书签名，后续重新编译覆盖安装即可保留权限。

#### 4. 开发模式直接运行（可选）

```bash
cd macOS
swift run -c release Clikey
```

---

### Windows 安装与构建

#### 1. 准备编译环境

需要安装 **Git** 与 **.NET 8 SDK**（Windows 10 / 11 x64）：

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

打包产物位于 `Windows\publish\Clikey.exe`，可复制到任意固定目录双击运行（建议在设置或右键托盘菜单中按需创建开机自启快捷方式）。

#### 3. 开发模式直接运行（可选）

```powershell
dotnet run --project Windows\src\Clikey.App\Clikey.App.csproj -c Release
```

> **Windows 监听提示**：Windows 端基于只读 Raw Input API，无需内核驱动。若日常频繁使用以「管理员权限」运行的应用（如管理员终端、系统工具或部分游戏），建议也以管理员身份启动 Clikey，以接收高权限焦点窗口的输入事件。

---

## AI Agent 辅助一键安装

如果你正在使用 **Antigravity、Claude Code、Cursor、Codex CLI、GitHub Copilot CLI** 等具备终端能力的 AI Coding Agent，可以直接将以下提示词发送给 Agent，让它自动完成环境检查、拉取源码、编译打包与安装验证。

### 给用户的复制即用提示词

```text
请帮我在当前电脑上从 GitHub 安装并构建 Clikey（https://github.com/jevangao/Clikey）：
1. 根据当前操作系统（macOS 或 Windows）阅读仓库 README.md 中的对应安装步骤；
2. 检查所需编译器与运行环境（macOS 检查 xcode-select / Swift 6，Windows 检查 .NET 8 SDK），如有缺失先提示或协助安装；
3. 克隆仓库并运行对应平台的单元测试与 Release 打包脚本（macOS 使用 macOS/Scripts/bundle_app.sh 并安装到 /Applications/Clikey.app，Windows 使用 Windows\Scripts\publish_windows.ps1 -SelfContained）；
4. 启动应用并告诉我首次权限或运行所需的最后一步操作。
```

### 给 AI Agent 的自动化安装规范

若你是负责执行安装任务的 AI Agent，请严格遵循以下流程：

1. **识别目标平台与本地环境**
   - **macOS**（`uname -s == Darwin`）：确认系统版本 `>= 14.0`（`sw_vers`），检查 `swift --version` 是否包含 Swift 6.0+；若未安装工具链，先引导用户执行 `xcode-select --install`。
   - **Windows**（PowerShell）：检查 `dotnet --list-sdks` 是否存在 `8.x`；若缺失，运行 `winget install --id Microsoft.DotNet.SDK.8 -e`。
2. **获取代码**
   - 若当前目录尚非 Clikey 仓库，询问或使用用户常用项目目录克隆：`git clone https://github.com/jevangao/Clikey.git`。
   - 若已在仓库中，执行 `git pull --ff-only origin main` 同步最新代码。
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
   - **macOS**：执行 `open /Applications/Clikey.app`，并明确提示用户在 **「系统设置 → 隐私与安全性 → 输入监控」** 勾选 **Clikey**（若覆盖旧版本，提醒先移除旧条目再重新授权）。
   - **Windows**：启动 `Windows\publish\Clikey.exe`，说明系统托盘图标操作方式及高权限窗口的兼容说明。

---

## 仓库结构

```text
Clikey/
├── macOS/                          # macOS 原生应用（macOS 14+, Swift 6, 零第三方依赖）
│   ├── Package.swift               # Swift Package Manager 清单
│   ├── Sources/Clikey/
│   │   ├── App/                    # 应用入口、AppState 状态协调与定时刷新管线
│   │   ├── Models/                 # 物理键码映射、MacBook 78 键布局、聚合模型
│   │   ├── Services/               # CGEventTap 只读监听、权限检测、SQLite3 存储
│   │   └── Views/                  # 双层 Canvas 热力图与图表、仪表盘、菜单栏弹窗、设置
│   ├── Tests/ClikeyTests/          # 核心模型、布局与 SQLite 单元测试
│   └── Scripts/bundle_app.sh       # Release 编译、图标生成、代码签名与 .app 打包脚本
├── Windows/                        # Windows 原生应用（.NET 8 + WPF）
│   ├── Clikey.sln                  # Visual Studio / dotnet 解决方案
│   ├── src/Clikey.Core/            # 跨平台键码、6 套键盘配列、机型匹配、SQLite 存储与合并
│   ├── src/Clikey.App/             # WPF 主仪表盘、托盘快捷卡、Raw Input 后台监听
│   ├── tests/Clikey.Core.Tests/    # 核心逻辑单元测试
│   └── Scripts/publish_windows.ps1 # 单文件发布脚本（支持便携版与自包含版）
├── assets/
│   ├── logo/                       # 共享品牌 SVG / PNG 图标
│   └── promo/                      # 宣传与展示素材
├── .gitignore
└── README.md
```

---

## 数据存储、导出与跨设备合并

双端使用完全一致的本地 SQLite 数据库文件名 `clikey.sqlite`，仅包含两张聚合表：

- `key_stats(date, slot, key_code, count)`：按「本地日期 + 半小时槽位（`0..47`）+ 标准物理键码」累计敲击/点击次数；
- `mouse_distance(date, slot, pixels)`：可选的半小时鼠标移动像素累计。

默认数据库位置：

- **macOS**：`~/Library/Application Support/Clikey/clikey.sqlite`
- **Windows**：`%LocalAppData%\Clikey\clikey.sqlite`

功能支持：
- 在「偏好设置」中一键打开数据库所在目录；
- 按当前筛选范围（单日 / 近 7 天 / 近 30 天 / 全部历史）导出为 **JSON** 或 **CSV**；
- 在 Windows 版「偏好设置」中可直接选择来自 macOS 或其他 Windows 设备的 `clikey.sqlite` 进行**无冲突累加合并导入**。

---

## 隐私与安全架构

1. **只读事件监听，不拦截输入**：
   - macOS 使用 `CGEvent.tapCreate(..., options: .listenOnly, ...)`；
   - Windows 使用 Win32 Raw Input `WM_INPUT` + `RIDEV_INPUTSINK`（不使用可拦截按键的 `WH_KEYBOARD_LL` 钩子）。
2. **仅存储无序计数**：事件到达瞬间仅更新对应 `(date, slot, key_code)` 的计数整数，**不记录任何时间戳流、敲击序列、组合顺序或输入字符**，无法反推任何文本内容。
3. **系统安全输入自动屏蔽**：在 macOS 密码框或系统安全输入框激活（`IsSecureEventInputEnabled() == true`）时，底层监听自动屏蔽。
4. **完全离线**：应用不包含任何网络库或远程上报逻辑，所有统计数据 100% 留存在本机。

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

## 常见问题（FAQ）

**Q1：macOS 打包新版本后，已经勾选了「输入监控」但仍然提示未授权或键盘不计数怎么办？**  
由于未配置固定证书时 `bundle_app.sh` 使用 ad-hoc 签名，新构建会改变程序哈希。请前往「系统设置 → 隐私与安全性 → 输入监控」，选中旧的 `Clikey` 点击 **`-`** 彻底移除，然后重新启动 `/Applications/Clikey.app` 并在弹出的设置中重新勾选即可。若希望一劳永逸，可在钥匙串创建名为 `Clikey Local Sign` 的自签名代码签名证书。

**Q2：为什么默认关闭「鼠标移动距离」统计？**  
高频鼠标移动事件每秒可触发上百次唤醒。默认关闭时底层不会向系统订阅 `mouseMoved` / 拖拽事件，可最大程度降低笔记本功耗与 CPU 占用；如有需要，可在界面「鼠标使用统计」卡片或「偏好设置」中随时开启。

**Q3：如何彻底卸载或重置本地统计数据？**  
- **仅清空统计数据**：在应用「偏好设置」中点击「清空所有统计数据」，或删除对应平台的 `clikey.sqlite`（以及同目录下的 `-wal`、`-shm` 文件）。
- **macOS 卸载**：退出应用后删除 `/Applications/Clikey.app` 与 `~/Library/Application Support/Clikey/`。
- **Windows 卸载**：退出托盘程序后删除 `Clikey.exe` 与 `%LocalAppData%\Clikey\`。
