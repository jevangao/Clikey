using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.CompilerServices;
using System.Windows.Threading;
using Clikey.App.Native;
using Clikey.Core.Models;
using Clikey.Core.Services;
using Microsoft.Win32;

namespace Clikey.App.Services;

/// <summary>
/// 全局应用状态中心（与 macOS 版 AppState 1:1 对齐，并扩展 Windows 多布局/硬件识别/开机自启能力）
/// </summary>
public sealed class AppState : INotifyPropertyChanged, IDisposable
{
    public event PropertyChangedEventHandler? PropertyChanged;
    public event Action? ThemeOrPaletteChanged;
    public event Action? RequestRestartForUpdate;

    public StatsDatabase Database { get; }
    private readonly WindowsInputMonitor _monitor;
    private readonly AppSettings _settings;
    private readonly AppUpdateService _updateService = new();
    private readonly Dispatcher _dispatcher;
    private readonly DispatcherTimer _uiRefreshTimer;
    private readonly DispatcherTimer _flushTimer;

    private string _todayDayString = DateSlotHelper.DayString();
    private UsageSummary _todayBaseline = UsageSummary.Empty;
    private UsageSummary _displayedBaseline = UsageSummary.Empty;
    private MonitorDeltaSnapshot _inFlightDelta = new();
    private bool _isFlushing;
    private bool _pendingFlushRequested;
    private bool _isSyncing;
    private bool _isMainWindowVisible = true;
    private DateTime _lastAutoSyncUtc = DateTime.MinValue;
    private long _reloadGeneration;
    private (int Count, int Dist) _lastLiveSignature = (-1, -1);
    private CancellationTokenSource? _bannerCts;

    private MonitorState _monitorState = MonitorState.Stopped;
    private bool _isPaused;
    private StatsDateScope _selectedScope = StatsDateScope.SingleDay;
    private DateTime _selectedDate = DateTime.Today;
    private string? _selectedKeyCode;
    private UsageSummary _todaySummary = UsageSummary.Empty;
    private UsageSummary _displayedSummary = UsageSummary.Empty;
    private IReadOnlyList<string> _availableDates = [];
    private IReadOnlyList<SyncedDeviceInfo> _syncedDevices = [];
    private DateTime? _lastFlushDate;
    private DateTime? _lastSyncDate;
    private string? _statusBannerMessage;
    private KeyboardDetectionResult _detectionResult;
    private bool _isDarkTheme;
    private AppUpdateState _updateState = new(UpdateStage.Idle);

    public AppState(Dispatcher dispatcher)
    {
        _dispatcher = dispatcher;
        _settings = AppSettingsStore.Load();
        _isDarkTheme = ResolveIsDark(_settings.ThemePreference);

        Database = new StatsDatabase();
        _monitor = new WindowsInputMonitor();
        _monitor.DeviceListChanged += OnHardwareDevicesChanged;

        _detectionResult = WindowsHardwareDetector.DetectCurrentMachine();

        ApplyMonitorConfig();
        _monitorState = _monitor.Start();

        _uiRefreshTimer = new DispatcherTimer(DispatcherPriority.Background, _dispatcher)
        {
            Interval = TimeSpan.FromMilliseconds(1500)
        };
        _uiRefreshTimer.Tick += (_, _) => HandleHeartbeatTick();
        _uiRefreshTimer.Start();

        _flushTimer = new DispatcherTimer(DispatcherPriority.Background, _dispatcher)
        {
            Interval = TimeSpan.FromSeconds(Math.Max(10, _settings.FlushIntervalSeconds))
        };
        _flushTimer.Tick += async (_, _) => await FlushNowAsync();
        _flushTimer.Start();

        SystemEvents.PowerModeChanged += OnPowerModeChanged;
        SystemEvents.SessionEnding += OnSessionEnding;
        SystemEvents.UserPreferenceChanged += OnUserPreferenceChanged;

        _ = InitializeBaselinesAndSyncAsync();
    }

    private async Task InitializeBaselinesAndSyncAsync()
    {
        await ReloadAllBaselinesAsync();
        if (_settings.AutoSyncEnabled && !string.IsNullOrWhiteSpace(_settings.SyncDirectoryPath))
        {
            await SyncWithConfiguredDirectoryAsync(silent: true);
        }

        if (_settings.AutoCheckUpdates)
        {
            try
            {
                await Task.Delay(TimeSpan.FromSeconds(6));
                await CheckForUpdatesAsync(manual: false);
            }
            catch
            {
                // 静默忽略启动自动检查异常
            }
        }
    }

    public void SetMainWindowVisible(bool visible)
    {
        if (_isMainWindowVisible == visible) return;
        _isMainWindowVisible = visible;
        if (visible)
        {
            RefreshLiveSummaries(force: true);
        }
    }

    // ------------------------------------------------------------------
    // 公开状态属性
    // ------------------------------------------------------------------

    public MonitorState MonitorState
    {
        get => _monitorState;
        private set => SetField(ref _monitorState, value);
    }

    public bool IsPaused
    {
        get => _isPaused;
        set
        {
            if (SetField(ref _isPaused, value))
            {
                _monitor.IsPaused = value;
                OnPropertyChanged(nameof(StatusText));
            }
        }
    }

    public string StatusText =>
        MonitorState == MonitorState.Error ? "监听初始化失败" :
        IsPaused ? "已暂停" :
        MonitorState == MonitorState.Running ? "实时统计中" : "未运行";

    public StatsDateScope SelectedScope
    {
        get => _selectedScope;
        set
        {
            if (SetField(ref _selectedScope, value))
            {
                SelectedKeyCode = null;
                OnPropertyChanged(nameof(ScopeRangeDescription));
                _ = ReloadDisplayedBaselineAsync();
            }
        }
    }

    public DateTime SelectedDate
    {
        get => _selectedDate;
        set
        {
            var clamped = value.Date > DateTime.Today ? DateTime.Today : value.Date;
            if (SetField(ref _selectedDate, clamped))
            {
                SelectedKeyCode = null;
                OnPropertyChanged(nameof(IsSelectedDateToday));
                OnPropertyChanged(nameof(FormattedSelectedDateTitle));
                OnPropertyChanged(nameof(ScopeRangeDescription));
                _ = ReloadDisplayedBaselineAsync();
            }
        }
    }

    public bool IsSelectedDateToday => SelectedDate.Date == DateTime.Today;

    public string FormattedSelectedDateTitle
    {
        get
        {
            var day = DateSlotHelper.DayString(SelectedDate);
            return IsSelectedDateToday ? $"{day} · 今天" : day;
        }
    }

    public string ScopeRangeDescription => SelectedScope switch
    {
        StatsDateScope.SingleDay => FormattedSelectedDateTitle,
        StatsDateScope.Last7Days => FormatRangeLabel(7),
        StatsDateScope.Last30Days => FormatRangeLabel(30),
        StatsDateScope.AllTime => $"全部历史汇总 · 已记录 {AvailableDates.Count} 天",
        _ => FormattedSelectedDateTitle
    };

    public string? SelectedKeyCode
    {
        get => _selectedKeyCode;
        set => SetField(ref _selectedKeyCode, value);
    }

    public HeatmapScaleMode HeatmapScaleMode
    {
        get => _settings.HeatmapScaleMode;
        set
        {
            if (_settings.HeatmapScaleMode == value) return;
            _settings.HeatmapScaleMode = value;
            AppSettingsStore.Save(_settings);
            OnPropertyChanged();
        }
    }

    public HeatmapPalette HeatmapPalette
    {
        get => _settings.HeatmapPalette;
        set
        {
            if (_settings.HeatmapPalette == value) return;
            _settings.HeatmapPalette = value;
            AppSettingsStore.Save(_settings);
            OnPropertyChanged();
            ThemeOrPaletteChanged?.Invoke();
        }
    }

    public TimeGranularity TimeGranularity
    {
        get => _settings.TimeGranularity;
        set
        {
            if (_settings.TimeGranularity == value) return;
            _settings.TimeGranularity = value;
            AppSettingsStore.Save(_settings);
            OnPropertyChanged();
        }
    }

    public bool TrackMouseDistance
    {
        get => _settings.TrackMouseDistance;
        set
        {
            if (_settings.TrackMouseDistance == value) return;
            _settings.TrackMouseDistance = value;
            AppSettingsStore.Save(_settings);
            ApplyMonitorConfig();
            OnPropertyChanged();
        }
    }

    public bool IgnoreAutoRepeat
    {
        get => _settings.IgnoreAutoRepeat;
        set
        {
            if (_settings.IgnoreAutoRepeat == value) return;
            _settings.IgnoreAutoRepeat = value;
            AppSettingsStore.Save(_settings);
            ApplyMonitorConfig();
            OnPropertyChanged();
        }
    }

    public int FlushIntervalSeconds
    {
        get => _settings.FlushIntervalSeconds;
        set
        {
            if (_settings.FlushIntervalSeconds == value) return;
            _settings.FlushIntervalSeconds = value;
            AppSettingsStore.Save(_settings);
            _flushTimer.Interval = TimeSpan.FromSeconds(Math.Max(10, value));
            OnPropertyChanged();
        }
    }

    public ThemePreference ThemePreference
    {
        get => _settings.ThemePreference;
        set
        {
            if (_settings.ThemePreference == value) return;
            _settings.ThemePreference = value;
            AppSettingsStore.Save(_settings);
            IsDarkTheme = ResolveIsDark(value);
            OnPropertyChanged();
        }
    }

    public bool IsDarkTheme
    {
        get => _isDarkTheme;
        private set
        {
            if (SetField(ref _isDarkTheme, value))
            {
                ThemeOrPaletteChanged?.Invoke();
            }
        }
    }

    public bool LaunchAtStartup
    {
        get => _settings.LaunchAtStartup;
        set
        {
            if (_settings.LaunchAtStartup == value) return;
            if (AppSettingsStore.SetLaunchAtStartup(value))
            {
                _settings.LaunchAtStartup = value;
                AppSettingsStore.Save(_settings);
                OnPropertyChanged();
            }
        }
    }

    public string SyncDirectoryPath
    {
        get => _settings.SyncDirectoryPath;
        set
        {
            var next = (value ?? string.Empty).Trim();
            if (string.Equals(_settings.SyncDirectoryPath, next, StringComparison.Ordinal)) return;
            _settings.SyncDirectoryPath = next;
            AppSettingsStore.Save(_settings);
            OnPropertyChanged();
        }
    }

    public bool AutoSyncEnabled
    {
        get => _settings.AutoSyncEnabled;
        set
        {
            if (_settings.AutoSyncEnabled == value) return;
            _settings.AutoSyncEnabled = value;
            AppSettingsStore.Save(_settings);
            OnPropertyChanged();
        }
    }

    public bool IsSyncing
    {
        get => _isSyncing;
        private set => SetField(ref _isSyncing, value);
    }

    public IReadOnlyList<SyncedDeviceInfo> SyncedDevices
    {
        get => _syncedDevices;
        private set => SetField(ref _syncedDevices, value);
    }

    public DateTime? LastSyncDate
    {
        get => _lastSyncDate;
        private set => SetField(ref _lastSyncDate, value);
    }

    // ------------------------------------------------------------------
    // 自动更新设置与状态
    // ------------------------------------------------------------------

    public string CurrentAppVersion => _updateService.CurrentVersionString;

    public bool AutoCheckUpdates
    {
        get => _settings.AutoCheckUpdates;
        set
        {
            if (_settings.AutoCheckUpdates == value) return;
            _settings.AutoCheckUpdates = value;
            AppSettingsStore.Save(_settings);
            OnPropertyChanged();
        }
    }

    public AppUpdateState UpdateState
    {
        get => _updateState;
        private set
        {
            if (SetField(ref _updateState, value))
            {
                OnPropertyChanged(nameof(ShouldShowUpdateBanner));
                OnPropertyChanged(nameof(HasUnignoredUpdate));
            }
        }
    }

    public bool HasUnignoredUpdate =>
        _updateState.Release is { } rel
        && !string.Equals(rel.Version.ToString(), _settings.SkippedUpdateVersion, StringComparison.OrdinalIgnoreCase);

    public bool ShouldShowUpdateBanner => _updateState.Stage switch
    {
        UpdateStage.Available => HasUnignoredUpdate,
        UpdateStage.Downloading or UpdateStage.Verifying or UpdateStage.Installing or UpdateStage.ManualInstallRequired => true,
        _ => false
    };

    // ------------------------------------------------------------------
    // 键盘配列与硬件智能识别
    // ------------------------------------------------------------------

    public KeyboardDetectionResult DetectionResult
    {
        get => _detectionResult;
        private set
        {
            if (SetField(ref _detectionResult, value))
            {
                OnPropertyChanged(nameof(ActiveLayoutId));
                OnPropertyChanged(nameof(ActiveLayout));
                OnPropertyChanged(nameof(ShowExternalKeyboardBanner));
                OnPropertyChanged(nameof(ExternalKeyboardSummary));
            }
        }
    }

    public bool AutoDetectKeyboardLayout
    {
        get => _settings.AutoDetectKeyboardLayout;
        set
        {
            if (_settings.AutoDetectKeyboardLayout == value) return;
            _settings.AutoDetectKeyboardLayout = value;
            AppSettingsStore.Save(_settings);
            OnPropertyChanged();
            OnPropertyChanged(nameof(ActiveLayoutId));
            OnPropertyChanged(nameof(ActiveLayout));
            OnPropertyChanged(nameof(ShowExternalKeyboardBanner));
        }
    }

    public KeyboardLayoutId ActiveLayoutId =>
        _settings.AutoDetectKeyboardLayout ? _detectionResult.RecommendedLayout : _settings.ManualLayoutId;

    public KeyboardLayoutDefinition ActiveLayout => KeyboardLayoutCatalog.Get(ActiveLayoutId);

    /// <summary>
    /// 检测到外接键盘、且当前仍处于自动模式且未关闭提示条时，提醒用户可自由选择外接键盘配列
    /// </summary>
    public bool ShowExternalKeyboardBanner =>
        _detectionResult.HasExternalKeyboard &&
        _settings.AutoDetectKeyboardLayout &&
        !_settings.DismissedExternalKeyboardBanner;

    public string ExternalKeyboardSummary
    {
        get
        {
            if (!_detectionResult.HasExternalKeyboard) return "未检测到外接键盘";
            var names = _detectionResult.ExternalKeyboards
                .Select(k => k.FriendlyName)
                .Where(n => !string.IsNullOrWhiteSpace(n))
                .Distinct()
                .ToArray();
            return names.Length > 0 ? string.Join(" / ", names) : "外接 USB / 蓝牙键盘";
        }
    }

    public void SelectManualLayout(KeyboardLayoutId layoutId)
    {
        _settings.AutoDetectKeyboardLayout = false;
        _settings.ManualLayoutId = layoutId;
        AppSettingsStore.Save(_settings);
        OnPropertyChanged(nameof(AutoDetectKeyboardLayout));
        OnPropertyChanged(nameof(ActiveLayoutId));
        OnPropertyChanged(nameof(ActiveLayout));
        OnPropertyChanged(nameof(ShowExternalKeyboardBanner));
    }

    public void EnableAutoDetectLayout()
    {
        _settings.AutoDetectKeyboardLayout = true;
        _settings.DismissedExternalKeyboardBanner = false;
        AppSettingsStore.Save(_settings);
        RefreshHardwareDetection();
        OnPropertyChanged(nameof(AutoDetectKeyboardLayout));
        OnPropertyChanged(nameof(ActiveLayoutId));
        OnPropertyChanged(nameof(ActiveLayout));
        OnPropertyChanged(nameof(ShowExternalKeyboardBanner));
    }

    public void DismissExternalKeyboardBanner()
    {
        _settings.DismissedExternalKeyboardBanner = true;
        AppSettingsStore.Save(_settings);
        OnPropertyChanged(nameof(ShowExternalKeyboardBanner));
    }

    public void RefreshHardwareDetection()
    {
        DetectionResult = WindowsHardwareDetector.DetectCurrentMachine();
    }

    // ------------------------------------------------------------------
    // 展示数据快照
    // ------------------------------------------------------------------

    public UsageSummary TodaySummary
    {
        get => _todaySummary;
        private set => SetField(ref _todaySummary, value);
    }

    public UsageSummary DisplayedSummary
    {
        get => _displayedSummary;
        private set => SetField(ref _displayedSummary, value);
    }

    public IReadOnlyList<string> AvailableDates
    {
        get => _availableDates;
        private set
        {
            if (SetField(ref _availableDates, value))
            {
                OnPropertyChanged(nameof(ScopeRangeDescription));
            }
        }
    }

    public DateTime? LastFlushDate
    {
        get => _lastFlushDate;
        private set => SetField(ref _lastFlushDate, value);
    }

    public string? StatusBannerMessage
    {
        get => _statusBannerMessage;
        private set => SetField(ref _statusBannerMessage, value);
    }

    // ------------------------------------------------------------------
    // 交互操作
    // ------------------------------------------------------------------

    public void TogglePause() => IsPaused = !IsPaused;

    public void StepDate(int days)
    {
        SelectedDate = SelectedDate.AddDays(days);
    }

    public void JumpToToday()
    {
        SelectedScope = StatsDateScope.SingleDay;
        SelectedDate = DateTime.Today;
    }

    public async Task FlushNowAsync()
    {
        if (_isFlushing)
        {
            _pendingFlushRequested = true;
            return;
        }

        _isFlushing = true;
        try
        {
            var drained = _monitor.DrainPendingSnapshot();
            if (drained.IsEmpty)
            {
                RefreshLiveSummaries();
                MaybeTriggerAutoDirectorySync();
                return;
            }

            _inFlightDelta.Merge(drained);
            await Database.ApplyAsync(drained);
            _inFlightDelta = new MonitorDeltaSnapshot();
            LastFlushDate = DateTime.Now;

            // 直接将刚落盘的增量合并到内存基线，避免每 30 秒全查 SQLite
            _todayBaseline = SummaryMerger.Merge(_todayBaseline, drained, new HashSet<string>(StringComparer.Ordinal) { _todayDayString });
            var scopeDates = TargetDatesForCurrentScope();
            var allowed = scopeDates is null ? null : new HashSet<string>(scopeDates, StringComparer.Ordinal);
            _displayedBaseline = SummaryMerger.Merge(_displayedBaseline, drained, allowed);

            if (drained.KeyDeltas.Any(kv => kv.Key.Date == _todayDayString && kv.Value > 0) &&
                !AvailableDates.Contains(_todayDayString))
            {
                var updatedDates = new List<string>(AvailableDates.Count + 1) { _todayDayString };
                updatedDates.AddRange(AvailableDates);
                AvailableDates = updatedDates;
            }

            _lastLiveSignature = (-1, -1);
            RefreshLiveSummaries(force: true);
            MaybeTriggerAutoDirectorySync();
        }
        finally
        {
            _isFlushing = false;
            if (_pendingFlushRequested)
            {
                _pendingFlushRequested = false;
                _ = FlushNowAsync();
            }
        }
    }

    private void MaybeTriggerAutoDirectorySync()
    {
        if (!_settings.AutoSyncEnabled || string.IsNullOrWhiteSpace(_settings.SyncDirectoryPath) || _isSyncing)
            return;
        if ((DateTime.UtcNow - _lastAutoSyncUtc).TotalMinutes >= 5)
        {
            _ = SyncWithConfiguredDirectoryAsync(silent: true);
        }
    }

    public void FlushSynchronouslyForTermination()
    {
        var drained = _monitor.DrainPendingSnapshot();
        var combined = _inFlightDelta.Clone();
        combined.Merge(drained);
        if (!combined.IsEmpty)
        {
            Database.ApplySync(combined);
            _inFlightDelta = new MonitorDeltaSnapshot();
        }
    }

    public async Task ReloadAllBaselinesAsync()
    {
        var gen = ++_reloadGeneration;
        _todayDayString = DateSlotHelper.DayString();

        var todayTask = Database.FetchSummaryAsync([_todayDayString]);
        var displayedTask = Database.FetchSummaryAsync(TargetDatesForCurrentScope());
        var datesTask = Database.FetchAvailableDatesAsync();
        var devicesTask = Database.FetchSyncedDevicesAsync();

        await Task.WhenAll(todayTask, displayedTask, datesTask, devicesTask);
        if (gen != _reloadGeneration) return;

        _todayBaseline = todayTask.Result;
        _displayedBaseline = displayedTask.Result;
        AvailableDates = datesTask.Result;
        SyncedDevices = devicesTask.Result;
        _lastLiveSignature = (-1, -1);
        RefreshLiveSummaries(force: true);
    }

    public async Task ReloadDisplayedBaselineAsync()
    {
        var gen = ++_reloadGeneration;
        var result = await Database.FetchSummaryAsync(TargetDatesForCurrentScope());
        if (gen != _reloadGeneration) return;

        _displayedBaseline = result;
        _lastLiveSignature = (-1, -1);
        RefreshLiveSummaries(force: true);
    }

    public async Task ExportCurrentDataAsync(bool asJson, string filePath)
    {
        await FlushNowAsync();
        var dates = TargetDatesForCurrentScope();
        try
        {
            if (asJson)
            {
                var json = await Database.ExportJsonAsync(dates);
                await File.WriteAllTextAsync(filePath, json);
            }
            else
            {
                var csv = await Database.ExportCsvAsync(dates);
                await File.WriteAllTextAsync(filePath, csv, new System.Text.UTF8Encoding(encoderShouldEmitUTF8Identifier: true));
            }
            ShowBanner($"已导出统计数据至 {Path.GetFileName(filePath)}");
        }
        catch (Exception ex)
        {
            ShowBanner($"导出失败：{ex.Message}");
        }
    }

    public async Task MergeExternalDatabaseAsync(string sourcePath)
    {
        try
        {
            await FlushNowAsync();
            var report = await Database.MergeFromSqliteDetailedAsync(sourcePath);
            await ReloadAllBaselinesAsync();
            ShowBanner($"幂等合并完成：整合 {report.ImportedDevices} 台设备（{report.MergedKeyRows} 条键鼠记录，重复导入不会翻倍）");
        }
        catch (Exception ex)
        {
            ShowBanner($"合并数据库失败：{ex.Message}");
        }
    }

    public async Task SyncWithConfiguredDirectoryAsync(bool silent = false)
    {
        var dir = SyncDirectoryPath;
        if (string.IsNullOrWhiteSpace(dir))
        {
            if (!silent) ShowBanner("请先选择跨设备共享同步目录");
            return;
        }
        if (_isSyncing) return;

        IsSyncing = true;
        try
        {
            await FlushNowAsync();
            var report = await Database.SyncWithDirectoryAsync(dir);
            LastSyncDate = DateTime.Now;
            _lastAutoSyncUtc = DateTime.UtcNow;
            await ReloadAllBaselinesAsync();
            if (!silent)
            {
                ShowBanner(report.ImportedDevices > 0
                    ? $"跨设备同步完成：已导出本机快照，并整合 {report.ImportedDevices} 台设备（{report.MergedKeyRows} 条记录）"
                    : "已导出本机快照至同步目录（等待其他设备同步）");
            }
        }
        catch (Exception ex)
        {
            if (!silent) ShowBanner($"目录同步失败：{ex.Message}");
        }
        finally
        {
            IsSyncing = false;
        }
    }

    public async Task UpdateLocalDeviceNameAsync(string name)
    {
        var trimmed = (name ?? string.Empty).Trim();
        if (string.IsNullOrEmpty(trimmed)) return;
        await Database.UpdateLocalDeviceNameAsync(trimmed);
        SyncedDevices = await Database.FetchSyncedDevicesAsync();
        ShowBanner($"本机设备名称已更新为 {trimmed}");
    }

    public async Task ClearAllStatsAsync()
    {
        _ = _monitor.DrainPendingSnapshot();
        _inFlightDelta = new MonitorDeltaSnapshot();
        await Database.ClearAllDataAsync();
        await ReloadAllBaselinesAsync();
        ShowBanner("已清空所有统计数据");
    }

    public void RevealDatabaseInExplorer()
    {
        try
        {
            Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{Database.DatabasePath}\"")
            {
                UseShellExecute = true
            });
        }
        catch
        {
            // 忽略
        }
    }

    // ------------------------------------------------------------------
    // 自动更新动作
    // ------------------------------------------------------------------

    public async Task CheckForUpdatesAsync(bool manual)
    {
        if (UpdateState.IsBusy) return;

        if (!manual)
        {
            if (_settings.LastUpdateCheckUtc is { } lastUtc
                && (DateTime.UtcNow - lastUtc) < TimeSpan.FromHours(24))
            {
                return;
            }
        }
        else if (!string.IsNullOrEmpty(_settings.SkippedUpdateVersion))
        {
            _settings.SkippedUpdateVersion = string.Empty;
            AppSettingsStore.Save(_settings);
        }

        UpdateState = new AppUpdateState(UpdateStage.Checking);
        try
        {
            var latest = await _updateService.CheckLatestReleaseAsync();
            _settings.LastUpdateCheckUtc = DateTime.UtcNow;
            AppSettingsStore.Save(_settings);

            if (latest is not null)
            {
                UpdateState = new AppUpdateState(UpdateStage.Available, Release: latest, CheckedAt: DateTime.Now);
                if (manual)
                {
                    ShowBanner($"发现新版本 {latest.TagName}，可点击立即更新或前往设置查看");
                }
            }
            else
            {
                UpdateState = new AppUpdateState(UpdateStage.UpToDate, CheckedAt: DateTime.Now);
                if (manual)
                {
                    ShowBanner($"当前已是最新版本 v{CurrentAppVersion}");
                }
            }
        }
        catch (Exception ex)
        {
            if (!manual)
            {
                UpdateState = new AppUpdateState(UpdateStage.Idle);
                return;
            }
            UpdateState = new AppUpdateState(UpdateStage.Failed, Message: ex.Message);
            ShowBanner(ex.Message);
        }
    }

    public async Task InstallAvailableUpdateAsync()
    {
        var release = UpdateState.Release;
        if (release is null || UpdateState.IsBusy) return;

        UpdateState = new AppUpdateState(UpdateStage.Downloading, Release: release, DownloadProgress: 0);
        try
        {
            var outcome = await _updateService.DownloadAndInstallAsync(
                release,
                onProgress: progress =>
                {
                    _dispatcher.BeginInvoke(() =>
                    {
                        UpdateState = new AppUpdateState(UpdateStage.Downloading, Release: release, DownloadProgress: progress);
                    });
                },
                onStageChanged: stage =>
                {
                    _dispatcher.BeginInvoke(() =>
                    {
                        UpdateState = new AppUpdateState(stage, Release: release, DownloadProgress: stage == UpdateStage.Verifying ? 1.0 : 0);
                    });
                },
                onBeforeRestart: () =>
                {
                    FlushSynchronouslyForTermination();
                    RequestRestartForUpdate?.Invoke();
                });

            if (!outcome.WillRestartNow)
            {
                UpdateState = new AppUpdateState(
                    UpdateStage.ManualInstallRequired,
                    Release: release,
                    Message: outcome.ManualReason ?? "已下载新版安装包，请手动替换。");

                if (!string.IsNullOrWhiteSpace(outcome.DownloadedFilePath) && File.Exists(outcome.DownloadedFilePath))
                {
                    try
                    {
                        Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{outcome.DownloadedFilePath}\"")
                        {
                            UseShellExecute = true
                        });
                    }
                    catch
                    {
                        // 忽略
                    }
                }
                ShowBanner($"已下载新版 {release.TagName}，请在打开的文件夹中手动替换");
            }
        }
        catch (Exception ex)
        {
            UpdateState = new AppUpdateState(UpdateStage.Failed, Release: release, Message: ex.Message);
            ShowBanner($"自动更新失败：{ex.Message}");
        }
    }

    public void SkipAvailableUpdate()
    {
        if (UpdateState.Release is { } rel)
        {
            _settings.SkippedUpdateVersion = rel.Version.ToString();
            AppSettingsStore.Save(_settings);
            OnPropertyChanged(nameof(HasUnignoredUpdate));
            OnPropertyChanged(nameof(ShouldShowUpdateBanner));
            ShowBanner($"已忽略 {rel.TagName}，可在设置中随时重新检查");
        }
    }

    public void OpenReleasePage()
    {
        var uri = UpdateState.Release?.ReleasePageUri ?? UpdateReleaseParser.ReleasesPageUri;
        try
        {
            Process.Start(new ProcessStartInfo(uri.AbsoluteUri) { UseShellExecute = true });
        }
        catch
        {
            // 忽略
        }
    }

    public void ShowBanner(string message)
    {
        _bannerCts?.Cancel();
        _bannerCts = new CancellationTokenSource();
        var token = _bannerCts.Token;
        StatusBannerMessage = message;

        _ = Task.Run(async () =>
        {
            try
            {
                await Task.Delay(TimeSpan.FromSeconds(3.5), token);
                _dispatcher.Invoke(() =>
                {
                    if (StatusBannerMessage == message)
                    {
                        StatusBannerMessage = null;
                    }
                });
            }
            catch (TaskCanceledException) { }
        });
    }

    // ------------------------------------------------------------------
    // 内部心跳与系统事件
    // ------------------------------------------------------------------

    private void ApplyMonitorConfig()
    {
        _monitor.UpdateConfig(new InputMonitorConfig(
            TrackMouseDistance: _settings.TrackMouseDistance,
            IgnoreAutoRepeat: _settings.IgnoreAutoRepeat));
    }

    private IReadOnlyList<string>? TargetDatesForCurrentScope() => SelectedScope switch
    {
        StatsDateScope.SingleDay => [DateSlotHelper.DayString(SelectedDate)],
        StatsDateScope.Last7Days => DateSlotHelper.DateStrings(7),
        StatsDateScope.Last30Days => DateSlotHelper.DateStrings(30),
        StatsDateScope.AllTime => null,
        _ => [DateSlotHelper.DayString(SelectedDate)]
    };

    private string FormatRangeLabel(int days)
    {
        var list = DateSlotHelper.DateStrings(days);
        var start = list.Count > 0 ? list[^1] : "";
        var end = list.Count > 0 ? list[0] : "";
        return $"最近 {days} 天汇总 · {start} 至 {end}";
    }

    private void HandleHeartbeatTick()
    {
        var currentDay = DateSlotHelper.DayString();
        if (currentDay != _todayDayString)
        {
            _todayDayString = currentDay;
            if (SelectedScope == StatsDateScope.SingleDay)
            {
                SelectedDate = DateTime.Today;
            }
            _ = FlushNowAsync();
            return;
        }

        RefreshLiveSummaries();
    }

    private void RefreshLiveSummaries(bool force = false)
    {
        var liveDelta = _inFlightDelta.Clone();
        liveDelta.Merge(_monitor.PeekPendingSnapshot());

        var deltaCount = 0;
        foreach (var v in liveDelta.KeyDeltas.Values) deltaCount += v;
        var deltaDist = 0;
        foreach (var v in liveDelta.DistanceDeltas.Values) deltaDist += (int)v;

        var sig = (deltaCount, deltaDist);
        if (!force && sig == _lastLiveSignature) return;
        _lastLiveSignature = sig;

        TodaySummary = SummaryMerger.Merge(_todayBaseline, liveDelta, new HashSet<string>(StringComparer.Ordinal) { _todayDayString });

        // 主窗口隐藏在托盘时跳过 DisplayedSummary 完整重建
        if (!_isMainWindowVisible && !force) return;

        var scopeDates = TargetDatesForCurrentScope();
        var allowed = scopeDates is null ? null : new HashSet<string>(scopeDates, StringComparer.Ordinal);
        DisplayedSummary = SummaryMerger.Merge(_displayedBaseline, liveDelta, allowed);
    }

    private void OnHardwareDevicesChanged()
    {
        _dispatcher.BeginInvoke(() =>
        {
            var prevExternalCount = _detectionResult.ExternalKeyboards.Count;
            var updated = WindowsHardwareDetector.DetectCurrentMachine();
            DetectionResult = updated;

            // 新接入外接键盘时，如果此前关闭过提示，重新提醒一次
            if (updated.ExternalKeyboards.Count > prevExternalCount && _settings.AutoDetectKeyboardLayout)
            {
                _settings.DismissedExternalKeyboardBanner = false;
                OnPropertyChanged(nameof(ShowExternalKeyboardBanner));
            }
        });
    }

    private void OnPowerModeChanged(object sender, PowerModeChangedEventArgs e)
    {
        if (e.Mode == PowerModes.Suspend)
        {
            FlushSynchronouslyForTermination();
        }
        else if (e.Mode == PowerModes.Resume)
        {
            _monitor.ResetTransientKeyState();
        }
    }

    private void OnSessionEnding(object sender, SessionEndingEventArgs e)
    {
        FlushSynchronouslyForTermination();
    }

    private void OnUserPreferenceChanged(object sender, UserPreferenceChangedEventArgs e)
    {
        if (e.Category == UserPreferenceCategory.General && _settings.ThemePreference == ThemePreference.System)
        {
            _dispatcher.BeginInvoke(() => IsDarkTheme = ResolveIsDark(ThemePreference.System));
        }
    }

    private static bool ResolveIsDark(ThemePreference pref) => pref switch
    {
        ThemePreference.Dark => true,
        ThemePreference.Light => false,
        _ => DwmGlassHelper.IsSystemDarkTheme()
    };

    private bool SetField<T>(ref T field, T value, [CallerMemberName] string? propertyName = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return false;
        field = value;
        OnPropertyChanged(propertyName);
        return true;
    }

    private void OnPropertyChanged([CallerMemberName] string? propertyName = null) =>
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(propertyName));

    public void Dispose()
    {
        _uiRefreshTimer.Stop();
        _flushTimer.Stop();
        SystemEvents.PowerModeChanged -= OnPowerModeChanged;
        SystemEvents.SessionEnding -= OnSessionEnding;
        SystemEvents.UserPreferenceChanged -= OnUserPreferenceChanged;
        _monitor.DeviceListChanged -= OnHardwareDevicesChanged;

        FlushSynchronouslyForTermination();
        _monitor.Dispose();
        Database.Dispose();
    }
}
