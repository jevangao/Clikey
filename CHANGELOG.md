# 更新日志（Changelog）

本项目遵循 [语义化版本（Semantic Versioning）](https://semver.org/lang/zh-CN/) 规范，记录 Clikey（macOS & Windows）的历次重要更新。

---

## [1.2.0] - 2026-12-22

### 新增功能（Added）
- **macOS & Windows 双端原生自动更新引擎（零第三方依赖 + SHA-256 校验）**：
  - **公开 GitHub Releases 检查**：仅按需向 `api.github.com/repos/jevangao/Clikey/releases/latest` 发送只读 GET 请求查询新版本，**绝不上传任何键鼠统计或设备隐私数据**；支持设置中开关「启动时自动检查更新」（默认开启，启动后延迟 6 秒执行并做 24 小时节流），同时支持随时手动「检查更新」。
  - **安全下载与 SHA-256 完整性校验**：仅允许 `https://github.com` 与 `*.githubusercontent.com` 受信域名下载；自动根据平台与架构精准匹配官方产物（macOS 匹配 `Clikey-macOS-universal.zip`，Windows 自动识别 `x64` / `arm64` 以及独立版 / 便携版 `.exe`），下载完成后自动核验对应的 `.sha256` 校验文件，校验失败立即中止安装。
  - **一键原地原子替换与安全自重启**：
    - 更新前强制同步落盘内存统计数据（`flushSynchronouslyForTermination`），保障历史与实时数据零丢失；
    - macOS 使用系统 `ditto` 解压并移除隔离属性，启动脱离会话的后台替换脚本等待旧进程退出后原子替换 `.app`（失败自动回滚备份）并重新拉起新版；
    - Windows 优雅释放单实例互斥锁，后台延迟替换单文件 `.exe`（失败自动回滚 `.old` 备份）并重新拉起新版；
    - 当运行目录无写权限（如非管理员目录或命令行开发模式）时，自动降级为打开已下载新版所在文件夹引导手动替换。
  - **克制清晰的更新交互入口**：
    - 双端主界面顶部在发现新版本时展示轻量更新横幅，支持实时下载进度条、SHA-256 校验状态、「立即更新」「查看详情」「跳过此版本」；
    - 双端偏好设置新增「软件更新」卡片，集中展示当前版本、检查状态、下载进度、更新说明预览与自动检查开关；
    - macOS 菜单栏快捷弹窗新增更新提示胶囊，设置图标附带提示圆点；Windows 系统托盘右键菜单新增「检查更新...」入口。
- **单元测试扩充**：macOS（扩充至 14 项）与 Windows 核心测试套件均补充语义化版本解析比对、GitHub Release 资产/架构匹配、HTTPS 受信域名校验及文件流式 SHA-256 计算与解析单元测试。

---

## [1.1.0] - 2026-12-20

### 新增功能（Added）
- **跨设备幂等整合架构（macOS & Windows 双端互通）**：
  - 数据库升级至 **Schema v2**（新增 `device_meta`、`synced_devices`、`device_key_stats`、`device_mouse_distance`），打开旧版 `clikey.sqlite` 时自动无损迁移，并持续维护兼容汇总表。
  - **零服务器共享目录自动同步**：双端新增「共享同步目录」配置，可将同步目录指向 iCloud Drive / OneDrive / Dropbox / Syncthing 共享文件夹；每台设备独立原子写入专属快照 `clikey-device-<device_id>.json`（零云盘冲突），支持每 5 分钟后台自动同步与手动一键同步。
  - **双向幂等合并导入**：macOS 补齐导入外部 `clikey.sqlite` 能力；双端导入外部 SQLite 或目录快照均按 `(device_id, date, slot, key_code)` 采用 `MAX` 策略幂等合并，**重复导入或反复同步绝不翻倍**。
  - 偏好设置中支持自定义本机设备名称，并展示当前已整合的多台设备清单（如 MacBook + Windows PC）。
- **macOS 多键盘配列与跨平台键码别名联动**：
  - macOS 端同步引入全部 **6 套主流物理配列**：MacBook 78 键、65% 紧凑 68 键、75% 84 键、80% 标准 TKL 87 键、98% 紧凑全尺寸 99 键、100% 标准全尺寸 104 键，支持在热力图顶部或偏好设置一键切换。
  - 补齐 `Option ↔ Alt`、`Command ↔ Win/Meta` 跨平台等价别名聚合及 `F13–F19` / 导航编辑扩展键映射，跨平台合并数据可在任意配列准确点亮。
- **macOS 原生系统集成体验**：
  - 新增基于 `ServiceManagement (SMAppService.mainApp)` 的**开机自动启动**。
  - 新增**启动时静默驻留菜单栏**与**关闭窗口时隐藏 Dock 图标（纯菜单栏模式）**开关。
  - 新增**菜单栏显示样式自定义**（图标 + 今日敲击 / 图标 + 总交互 / 仅显示图标）。
- **数据洞察与社交分享升级（macOS）**：
  - **年度活跃热力日历（365 天 GitHub 风格贡献图）**：原生双层 `Canvas` 渲染，展示近一年活跃天数、当前连续活跃天数（Streak）、最长连续天数与单日最高记录；悬停查看当日统计，点击任意格子一键跳转该日热力图。
  - **多日按天趋势视图**：在「近 7 天 / 近 30 天 / 全部历史」模式下新增「按日趋势 / 时段分布」切换，支持点击柱体直达单日详情。
  - **单日 KPI 环比徽章与有效活跃时长**：单日视图自动对比前一天敲击/点击/滚动变化百分比，并在峰值卡片展示当日活跃时长估算。
  - **左右手与十指人体工学负载均衡卡片**：纯基于现有物理键位计数（零额外隐私数据），可视化左右手占比与九区手指负载，提示小指过载或单手偏重。
  - **高清键鼠报告分享海报 PNG**：支持一键复制 @2x 高清报告海报到剪贴板或导出为 PNG 文件，包含当前配列键盘热力图、核心指标、左右手均衡与 Top 5 常用键。
- **开源工程化与自动化发布基建**：
  - 新增 `MIT` 开源许可证（[LICENSE](LICENSE)）。
  - 新增 GitHub Actions 持续集成工作流（`.github/workflows/ci.yml`），自动执行 macOS 与 Windows 双端单元测试与构建。
  - 新增 GitHub Actions 自动发布工作流（`.github/workflows/release.yml`），推送 `v*` 标签即可自动产出 macOS Universal Binary（`arm64 + x86_64`）与 Windows `win-x64` / `win-arm64` 单文件安装包及 SHA-256 校验文件。
  - `macOS/Scripts/bundle_app.sh` 新增 `--universal` 通用二进制打包参数。

### 性能优化与健壮性加固（Changed & Fixed）
- **Windows 事件热路径零分配优化**：`WindowsInputMonitor` 改为复用消息循环线程私有非托管缓冲区（消除每次 `WM_INPUT` 的 `AllocHGlobal`/`FreeHGlobal`），并同步采用事件前置过滤 + 分钟级本地日期槽位缓存。
- **Windows 刷盘与后台降载同步**：`AppState.FlushNowAsync` 改为防重入并直接增量合并内存基线（免去每 30 秒全查 3 次 SQLite），主窗口隐藏在系统托盘时跳过完整 `DisplayedSummary` 重建。
- **macOS 并发与休眠唤醒加固**：为 `AppState.flushNow()` 增加防重入保护；新增 `NSWorkspace.didWakeNotification` 监听，系统休眠唤醒后主动自检并恢复 `CGEventTap` 监听。
- **Windows 便携单文件发布脚本修复**：修复 `Windows/Scripts/publish_windows.ps1` 在非 `-SelfContained` 便携模式下启用 `EnableCompressionInSingleFile=true` 触发 `NETSDK1176` 的构建失败问题。
- **单元测试扩充**：macOS（11 项）与 Windows 核心测试套件均补充幂等重复合并（3 次导入不翻倍）、零冲突目录双向同步、6 套配列几何校验、人体工学统计与分享海报生成用例。

---

## [1.0.1] - 2026-12-08

### 性能优化（Performance）
- **macOS 界面渲染与监听管线全面重构（流畅优先）**：
  - 移除窗口全屏实时 `NSVisualEffectView` 模糊、全屏径向渐变、macOS 26+ 实时 `.glassEffect()` 折射与大卡片 `.shadow(...)` 离屏阴影。
  - 将 78 键键盘热力图重构为双层隔离硬件加速 `Canvas`（悬停移动时底层 78 键零重绘、零 78x tracking area）。
  - 将分时段柱状图从高布局开销的 Swift Charts 替换为双层原生 `Canvas`。
  - 主窗口改为固定顶栏 + 独立 `ScrollView`，消除滚动穿层重合成；`InputMonitor` 热路径加入分钟级时间槽缓存；`AppState` 改为增量刷盘合并与后台轻量更新。

### 文档（Documentation）
- 重写正式版跨平台 `README.md`，补充 macOS / Windows 详细安装方式及 AI Agent 辅助一键安装提示词与执行规范。

---

## [1.0.0] - 2026-12-07

### 首次发布（Initial Release）
- **跨平台项目结构**：建立 `macOS/`（SwiftUI + libsqlite3）与 `Windows/`（.NET 8 + WPF + Win32 Raw Input + Microsoft.Data.Sqlite）统一仓库与共享极简品牌 Logo。
- **macOS 原生版**：MacBook 78 键 ANSI 实体键盘热力图、24/48 分时段柱状图、鼠标点击与滚轮统计（默认关闭移动距离以省电）、Top 10 常用按键、`.listenOnly` 只读监听与输入监控权限严格校验、顶部菜单栏常驻、JSON/CSV 导出。
- **Windows 原生版**：6 套主流物理键盘配列与 BIOS/外接键盘智能匹配、系统托盘快捷卡、只读 Raw Input 监听、开机自启与外部 SQLite 导入支持。
