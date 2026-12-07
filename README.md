<p align="center">
  <img src="assets/logo/clikey-logo.png" alt="Clikey Logo" width="112" />
</p>

# Clikey — 跨平台原生键鼠使用统计与键盘热力图（macOS & Windows）

**Clikey** 是一款轻量、注重隐私的原生键鼠使用统计工具，现已同时支持 **macOS（SwiftUI + Swift Charts + SQLite3）** 与 **Windows（.NET 8 + WPF + Win32 Raw Input + SQLite3）**。双端共享一致的 SQLite 表结构与标准键码规范，支持跨设备导出与数据库合并。

## 仓库结构

```text
Clikey/
├── macOS/                  # macOS 原生应用（SwiftUI + Swift Charts + 系统 SQLite3，零第三方依赖）
│   ├── Package.swift
│   ├── Sources/Clikey/
│   ├── Tests/ClikeyTests/
│   └── Scripts/bundle_app.sh
├── Windows/                # Windows 原生应用（.NET 8 + WPF + 只读 Raw Input + SQLite3）
│   ├── Clikey.sln
│   ├── src/Clikey.Core/    # 跨平台键码、6 套主流键盘配列、机型识别规则、SQLite 存储与聚合
│   ├── src/Clikey.App/     # WPF 清爽 Fluent 仪表盘、系统托盘快捷卡、Raw Input 后台监听
│   ├── tests/Clikey.Core.Tests/
│   └── Scripts/publish_windows.ps1
└── assets/promo/
```

## 核心特性

- **多配列实体键盘热力图 & 硬件智能识别**：
  - **macOS**：MacBook 78 键 ANSI 真实键帽比例。
  - **Windows**：内置 **6 套主流物理配列**——**65% 紧凑 68 键**、**75% 轻薄本 / 84 键**、**80% 标准 TKL 87 键**、**98% 紧凑全尺寸（15.6"–16" 大屏/游戏本 & 980）**、**100% 标准全尺寸 104 键**、**MacBook 78 键**；自动读取本机 BIOS 型号与机身形态匹配最贴合配列，检测到外接 USB / 蓝牙键盘时智能提示并支持随时手动切换。
  - 支持对数（均衡）/ 线性热力色阶、三套高质感配色（熔岩琥珀 / 极光液态 / 冰晶晴空）、悬停查看精确次数与占比，点击任意键帽联动查看该键的 24 小时敲击节奏。
- **分时段活跃分布**：支持按小时（24 柱）与按半小时（48 柱）查看键盘与鼠标的活跃曲线。
- **鼠标使用统计与低功耗设计**：记录左键、右键、中键/侧键及滚轮滚动次数（自动过滤触控板惯性滚动噪声）；**鼠标移动距离统计默认关闭**，保持极低 CPU 与电量消耗。
- **隐私安全**：
  - **macOS** 采用 `.listenOnly` 只读监听，系统密码框触发 Secure Input 时自动屏蔽。
  - **Windows** 采用 Win32 只读 **Raw Input API**（`WM_INPUT` + `RIDEV_INPUTSINK`，非 `WH_KEYBOARD_LL` 拦截钩子），绝不拦截或延迟输入。
  - **仅按「日期 + 半小时时段 + 物理键位」在本地 SQLite 累加次数**，绝不记录输入顺序、文本、密码或联网。
- **内存聚合 + 定时存盘 + 托盘/菜单栏常驻**：内存累加，默认每 30 秒批量写入本地数据库，退出或系统休眠/关机前自动同步刷盘；关闭主窗口后继续在顶部菜单栏（macOS）或系统托盘（Windows）静默统计。

---

## 构建与运行

### Windows（Windows 10 / 11，.NET 8 SDK）

#### 开发模式直接运行

```powershell
dotnet run --project Windows\src\Clikey.App\Clikey.App.csproj
```

#### 运行单元测试

```powershell
dotnet test Windows\Clikey.sln
```

#### 打包单文件 `Clikey.exe`

```powershell
# 生成便携单文件（需系统已装 .NET 8 Desktop Runtime）
.\Windows\Scripts\publish_windows.ps1

# 生成完全独立自包含单文件（无需目标机器安装 .NET）
.\Windows\Scripts\publish_windows.ps1 -SelfContained
```

产物位于 `Windows\publish\Clikey.exe`。

---

### macOS（macOS 14+，Swift 6）

#### 打包标准 macOS 应用（推荐）

```bash
cd macOS
chmod +x Scripts/bundle_app.sh
./Scripts/bundle_app.sh
open build/Clikey.app
```

> 建议将 `macOS/build/Clikey.app` 拖入 `/Applications` 后打开，首次运行按提示在 **「系统设置 → 隐私与安全性 → 输入监控」** 中勾选 **Clikey**。
>
> **关于重新打包后的权限说明**：未配置固定签名证书时，`bundle_app.sh` 会使用本地 ad-hoc 签名，每次重新打包都会变更二进制哈希，可能导致旧的「输入监控」授权失效。可在系统设置中先点击 **`-`** 移除旧条目后重新添加并重启应用；也可在「钥匙串访问」创建名为 `Clikey Local Sign` 的自签名代码签名证书（或通过环境变量 `CLIKEY_CODESIGN_IDENTITY` 指定证书），脚本将自动使用固定证书签名以跨构建保留授权。

#### 开发模式直接运行

```bash
cd macOS
swift run Clikey
```

---

## 数据存储与跨端互通

双端共用完全一致的 `clikey.sqlite` 表结构（`key_stats` 与 `mouse_distance`）及标准物理键码：

- **Windows**：`%LocalAppData%\Clikey\clikey.sqlite`
- **macOS**：`~/Library/Application Support/Clikey/clikey.sqlite`

可在应用「偏好设置」中一键打开数据目录、导出为 JSON / CSV，或在 Windows 版中直接**合并导入**来自 macOS 或其他设备的 `clikey.sqlite`。
