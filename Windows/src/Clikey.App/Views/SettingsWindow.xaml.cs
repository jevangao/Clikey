using System.Windows;
using System.Windows.Controls;
using Clikey.App.Native;
using Clikey.App.Services;
using Clikey.App.Theme;
using Clikey.Core.Models;
using Microsoft.Win32;
using Forms = System.Windows.Forms;
using WpfMessageBox = System.Windows.MessageBox;

namespace Clikey.App.Views;

public partial class SettingsWindow : Window
{
    private readonly AppState _state;
    private bool _initializing;

    private sealed record ComboOption<T>(string Label, T Value)
    {
        public override string ToString() => Label;
    }

    public SettingsWindow(AppState state)
    {
        _state = state;
        InitializeComponent();

        Icon = AppIconGenerator.CreateWindowIcon();
        SourceInitialized += (_, _) => DwmGlassHelper.ApplyWindowChromeTheme(this, _state.IsDarkTheme);

        PopulateCombos();
        SyncFromState();
        ApplyTheme();

        _state.ThemeOrPaletteChanged += OnThemeOrPaletteChanged;
        _state.PropertyChanged += OnStatePropertyChanged;
        Closed += (_, _) =>
        {
            _state.ThemeOrPaletteChanged -= OnThemeOrPaletteChanged;
            _state.PropertyChanged -= OnStatePropertyChanged;
        };
    }

    private void OnThemeOrPaletteChanged()
    {
        Dispatcher.BeginInvoke(() =>
        {
            DwmGlassHelper.ApplyWindowChromeTheme(this, _state.IsDarkTheme);
            ApplyTheme();
        });
    }

    private void OnStatePropertyChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs e)
    {
        if (e.PropertyName is nameof(AppState.UpdateState) or nameof(AppState.AutoCheckUpdates))
        {
            Dispatcher.BeginInvoke(SyncUpdateSection);
        }
    }

    private void PopulateCombos()
    {
        _initializing = true;

        LayoutCombo.ItemsSource = KeyboardLayoutCatalog.All
            .Select(d => new ComboOption<KeyboardLayoutId>($"{d.Name}（{d.KeyCount}键）", d.Id))
            .ToArray();

        FlushIntervalCombo.ItemsSource = new ComboOption<int>[]
        {
            new("每 15 秒", 15),
            new("每 30 秒（推荐）", 30),
            new("每 60 秒", 60)
        };

        ThemeCombo.ItemsSource = new ComboOption<ThemePreference>[]
        {
            new("跟随系统", ThemePreference.System),
            new("深色模式", ThemePreference.Dark),
            new("浅色模式", ThemePreference.Light)
        };

        _initializing = false;
    }

    private void SyncFromState()
    {
        _initializing = true;

        var det = _state.DetectionResult;
        MachineModelValue.Text = $"{det.MachineInfo.DisplayModel} · {det.Reason}";
        ExternalValue.Text = det.HasExternalKeyboard
            ? $"已连接 {det.ExternalKeyboards.Count} 把外接键盘：{_state.ExternalKeyboardSummary}（可直接在下方选择最符合的配列）"
            : "当前未检测到外接 USB / 蓝牙键盘";

        AutoDetectLayoutCheck.IsChecked = _state.AutoDetectKeyboardLayout;
        SelectComboByValue(LayoutCombo, _state.ActiveLayoutId);

        TrackDistCheck.IsChecked = _state.TrackMouseDistance;
        AutoRepeatCheck.IsChecked = _state.IgnoreAutoRepeat;
        SelectComboByValue(FlushIntervalCombo, _state.FlushIntervalSeconds);
        SelectComboByValue(ThemeCombo, _state.ThemePreference);
        StartupCheck.IsChecked = _state.LaunchAtStartup;

        DbPathText.Text = _state.Database.DatabasePath;
        DbPathText.ToolTip = _state.Database.DatabasePath;
        RecordedDaysText.Text = $"已记录活跃天数：{_state.AvailableDates.Count} 天";

        DeviceNameBox.Text = _state.Database.LocalDeviceName;
        var devId = _state.Database.LocalDeviceId;
        DeviceIdText.Text = $"ID: {(devId.Length > 12 ? devId[..12] + "..." : devId)}";
        SyncDirPathText.Text = string.IsNullOrWhiteSpace(_state.SyncDirectoryPath)
            ? "未配置 · 可选 OneDrive / iCloud / Dropbox / Syncthing 共享文件夹，各设备独立写入 JSON，零冲突且重复同步绝不翻倍"
            : _state.SyncDirectoryPath;
        AutoSyncCheck.IsChecked = _state.AutoSyncEnabled;
        SyncNowBtn.IsEnabled = !string.IsNullOrWhiteSpace(_state.SyncDirectoryPath) && !_state.IsSyncing;
        ClearSyncDirBtn.IsEnabled = !string.IsNullOrWhiteSpace(_state.SyncDirectoryPath);

        if (_state.SyncedDevices.Count > 0)
        {
            var names = _state.SyncedDevices.Select(d =>
                d.DeviceId == _state.Database.LocalDeviceId
                    ? $"{d.DeviceName}（本机 · {d.PlatformDisplayName}）"
                    : $"{d.DeviceName}（{d.PlatformDisplayName}）");
            SyncedDevicesSummaryText.Text = $"已整合设备（{_state.SyncedDevices.Count} 台）：" + string.Join("、", names);
        }
        else
        {
            SyncedDevicesSummaryText.Text = "当前仅包含本机数据";
        }

        SyncUpdateSection();

        _initializing = false;
    }

    private void SyncUpdateSection()
    {
        var prevInit = _initializing;
        _initializing = true;

        UpdateVersionLabel.Text = $"当前版本：Clikey v{_state.CurrentAppVersion}";
        AutoCheckUpdatesCheck.IsChecked = _state.AutoCheckUpdates;

        var st = _state.UpdateState;
        CheckUpdateBtn.IsEnabled = !st.IsBusy;
        CheckUpdateBtn.Content = st.Stage == UpdateStage.Checking ? "检查中..." : "检查更新";

        if (st.Release is { } rel)
        {
            InstallUpdateBtn.Visibility = Visibility.Visible;
            InstallUpdateBtn.Content = $"下载并安装 {rel.TagName}";
            InstallUpdateBtn.IsEnabled = !st.IsBusy;
            UpdateNotesText.Visibility = Visibility.Visible;
            UpdateNotesText.Text = $"新版本说明（{rel.TagName}）：\n{rel.ConciseNotes}";
        }
        else
        {
            InstallUpdateBtn.Visibility = Visibility.Collapsed;
            UpdateNotesText.Visibility = Visibility.Collapsed;
        }

        switch (st.Stage)
        {
            case UpdateStage.Idle:
                UpdateStatusText.Text = "可通过 GitHub Releases 自动检查并原地更新（支持 SHA-256 校验）";
                UpdateProgressBar.Visibility = Visibility.Collapsed;
                break;
            case UpdateStage.Checking:
                UpdateStatusText.Text = "正在查询 GitHub Releases 最新版本...";
                UpdateProgressBar.Visibility = Visibility.Visible;
                UpdateProgressBar.IsIndeterminate = true;
                break;
            case UpdateStage.UpToDate:
                UpdateStatusText.Text = st.CheckedAt is { } ts
                    ? $"已是最新版本（检查于 {ts:HH:mm}）"
                    : "当前已是最新版本";
                UpdateProgressBar.Visibility = Visibility.Collapsed;
                break;
            case UpdateStage.Available:
                UpdateStatusText.Text = $"发现新版本 {st.Release?.TagName}，点击即可校验下载并原地重启更新";
                UpdateProgressBar.Visibility = Visibility.Collapsed;
                break;
            case UpdateStage.Downloading:
                var pct = (int)Math.Round(st.DownloadProgress * 100);
                UpdateStatusText.Text = $"正在下载 {st.Release?.TagName} 更新包（{pct}%）...";
                UpdateProgressBar.Visibility = Visibility.Visible;
                UpdateProgressBar.IsIndeterminate = false;
                UpdateProgressBar.Value = pct;
                break;
            case UpdateStage.Verifying:
                UpdateStatusText.Text = $"正在校验 {st.Release?.TagName} 安装包 SHA-256 完整性...";
                UpdateProgressBar.Visibility = Visibility.Visible;
                UpdateProgressBar.IsIndeterminate = true;
                break;
            case UpdateStage.Installing:
                UpdateStatusText.Text = $"正在替换安装 {st.Release?.TagName} 并准备重启...";
                UpdateProgressBar.Visibility = Visibility.Visible;
                UpdateProgressBar.IsIndeterminate = true;
                break;
            case UpdateStage.ManualInstallRequired:
                UpdateStatusText.Text = st.Message ?? "已下载新版安装包，请手动替换。";
                UpdateProgressBar.Visibility = Visibility.Collapsed;
                break;
            case UpdateStage.Failed:
                UpdateStatusText.Text = st.Message ?? "检查或更新失败，请稍后重试。";
                UpdateProgressBar.Visibility = Visibility.Collapsed;
                break;
        }

        _initializing = prevInit;
    }

    private void ApplyTheme()
    {
        var tokens = ThemePaletteHelper.GetTokens(_state.IsDarkTheme);
        var accent = _state.HeatmapPalette.AccentColor();

        RootGrid.Background = tokens.WindowBackground;
        HeaderBorder.Background = tokens.CardBackground;
        HeaderBorder.BorderBrush = tokens.CardBorder;
        HeaderTitle.Foreground = tokens.TextPrimary;
        DoneBtn.Background = accent.ToBrush();
        DoneBtn.Foreground = ThemePaletteHelper.FrozenBrush(255, 255, 255);

        foreach (var sec in new[] { SecKeyboardTitle, SecCaptureTitle, SecSystemTitle, SecPrivacyTitle, SecSyncTitle, SecDataTitle, SecUpdateTitle })
        {
            sec.Foreground = tokens.TextSecondary;
        }

        foreach (var card in new[] { CardKeyboard, CardCapture, CardSystem, CardPrivacy, CardSync, CardData, CardUpdate })
        {
            card.Background = tokens.CardBackground;
            card.BorderBrush = tokens.CardBorder;
        }

        ExternalInfoBox.Background = tokens.SubtleSurface;
        ExternalInfoBox.BorderBrush = tokens.SubtleBorder;

        foreach (var primary in new[]
                 {
                     MachineModelLabel, ExternalTitle, ManualLayoutLabel, TrackDistTitle,
                     AutoRepeatTitle, FlushIntervalTitle, ThemeTitle, StartupTitle,
                     DeviceNameLabel, SyncDirLabel, DbLabel, UpdateVersionLabel
                 })
        {
            primary.Foreground = tokens.TextPrimary;
        }

        foreach (var secondary in new[]
                 {
                     MachineModelValue, ExternalValue, ManualLayoutSub, TrackDistSub,
                     AutoRepeatSub, StartupSub, PrivacyBodyText,
                     DeviceIdText, SyncDirPathText, SyncedDevicesSummaryText, DbPathText, RecordedDaysText,
                     UpdateStatusText, UpdateNotesText
                 })
        {
            secondary.Foreground = tokens.TextSecondary;
        }

        AutoDetectLayoutCheck.Foreground = tokens.TextPrimary;
        AutoSyncCheck.Foreground = tokens.TextPrimary;
        AutoCheckUpdatesCheck.Foreground = tokens.TextPrimary;
        InstallUpdateBtn.Background = accent.ToBrush();
        InstallUpdateBtn.Foreground = ThemePaletteHelper.FrozenBrush(255, 255, 255);
    }

    private static void SelectComboByValue<T>(System.Windows.Controls.ComboBox combo, T value)
    {
        if (combo.ItemsSource is not IEnumerable<ComboOption<T>> items) return;
        foreach (var opt in items)
        {
            if (EqualityComparer<T>.Default.Equals(opt.Value, value))
            {
                combo.SelectedItem = opt;
                return;
            }
        }
    }

    private void DoneBtn_Click(object sender, RoutedEventArgs e) => Close();

    private void RescanHardwareBtn_Click(object sender, RoutedEventArgs e)
    {
        _state.RefreshHardwareDetection();
        SyncFromState();
    }

    private void AutoDetectLayoutCheck_Changed(object sender, RoutedEventArgs e)
    {
        if (_initializing) return;
        if (AutoDetectLayoutCheck.IsChecked == true)
        {
            _state.EnableAutoDetectLayout();
        }
        else
        {
            _state.SelectManualLayout(_state.ActiveLayoutId);
        }
        SyncFromState();
    }

    private void LayoutCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_initializing) return;
        if (LayoutCombo.SelectedItem is ComboOption<KeyboardLayoutId> opt)
        {
            _state.SelectManualLayout(opt.Value);
            _initializing = true;
            AutoDetectLayoutCheck.IsChecked = false;
            _initializing = false;
        }
    }

    private void TrackDistCheck_Changed(object sender, RoutedEventArgs e)
    {
        if (_initializing) return;
        _state.TrackMouseDistance = TrackDistCheck.IsChecked == true;
    }

    private void AutoRepeatCheck_Changed(object sender, RoutedEventArgs e)
    {
        if (_initializing) return;
        _state.IgnoreAutoRepeat = AutoRepeatCheck.IsChecked == true;
    }

    private void FlushIntervalCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_initializing) return;
        if (FlushIntervalCombo.SelectedItem is ComboOption<int> opt)
        {
            _state.FlushIntervalSeconds = opt.Value;
        }
    }

    private void ThemeCombo_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_initializing) return;
        if (ThemeCombo.SelectedItem is ComboOption<ThemePreference> opt)
        {
            _state.ThemePreference = opt.Value;
        }
    }

    private void StartupCheck_Changed(object sender, RoutedEventArgs e)
    {
        if (_initializing) return;
        _state.LaunchAtStartup = StartupCheck.IsChecked == true;
    }

    private async void SaveDeviceNameBtn_Click(object sender, RoutedEventArgs e)
    {
        var name = DeviceNameBox.Text?.Trim();
        if (string.IsNullOrEmpty(name)) return;
        await _state.UpdateLocalDeviceNameAsync(name);
        SyncFromState();
    }

    private async void ChooseSyncDirBtn_Click(object sender, RoutedEventArgs e)
    {
        using var dlg = new Forms.FolderBrowserDialog
        {
            Description = "选择跨设备共享同步文件夹（如 OneDrive / iCloud Drive / Dropbox / Syncthing）",
            UseDescriptionForTitle = true,
            ShowNewFolderButton = true
        };
        if (dlg.ShowDialog() == Forms.DialogResult.OK && !string.IsNullOrWhiteSpace(dlg.SelectedPath))
        {
            _state.SyncDirectoryPath = dlg.SelectedPath;
            SyncFromState();
            await _state.SyncWithConfiguredDirectoryAsync(silent: false);
            SyncFromState();
        }
    }

    private void AutoSyncCheck_Changed(object sender, RoutedEventArgs e)
    {
        if (_initializing) return;
        _state.AutoSyncEnabled = AutoSyncCheck.IsChecked == true;
    }

    private async void SyncNowBtn_Click(object sender, RoutedEventArgs e)
    {
        SyncNowBtn.IsEnabled = false;
        await _state.SyncWithConfiguredDirectoryAsync(silent: false);
        SyncFromState();
    }

    private void ClearSyncDirBtn_Click(object sender, RoutedEventArgs e)
    {
        _state.SyncDirectoryPath = string.Empty;
        _state.ShowBanner("已解除共享同步目录绑定");
        SyncFromState();
    }

    private void RevealDbBtn_Click(object sender, RoutedEventArgs e) => _state.RevealDatabaseInExplorer();

    private async void ExportJsonBtn_Click(object sender, RoutedEventArgs e)
    {
        var dayTag = DateSlotHelper.DayString(_state.SelectedDate);
        var dlg = new Microsoft.Win32.SaveFileDialog
        {
            FileName = $"clikey-{dayTag}.json",
            Filter = "JSON 文件 (*.json)|*.json|所有文件 (*.*)|*.*"
        };
        if (dlg.ShowDialog(this) == true)
        {
            await _state.ExportCurrentDataAsync(asJson: true, dlg.FileName);
        }
    }

    private async void ExportCsvBtn_Click(object sender, RoutedEventArgs e)
    {
        var dayTag = DateSlotHelper.DayString(_state.SelectedDate);
        var dlg = new Microsoft.Win32.SaveFileDialog
        {
            FileName = $"clikey-{dayTag}.csv",
            Filter = "CSV 表格 (*.csv)|*.csv|所有文件 (*.*)|*.*"
        };
        if (dlg.ShowDialog(this) == true)
        {
            await _state.ExportCurrentDataAsync(asJson: false, dlg.FileName);
        }
    }

    private async void MergeSqliteBtn_Click(object sender, RoutedEventArgs e)
    {
        var dlg = new Microsoft.Win32.OpenFileDialog
        {
            Title = "选择另一台设备（macOS / Windows）的 clikey.sqlite 数据库",
            Filter = "SQLite 数据库 (*.sqlite;*.db)|*.sqlite;*.db|所有文件 (*.*)|*.*"
        };
        if (dlg.ShowDialog(this) == true)
        {
            await _state.MergeExternalDatabaseAsync(dlg.FileName);
            SyncFromState();
        }
    }

    private async void ClearAllBtn_Click(object sender, RoutedEventArgs e)
    {
        var res = WpfMessageBox.Show(
            this,
            "确定要清空全部键鼠统计数据吗？该操作将删除本地 SQLite 中的全部历史记录且无法撤销。",
            "确认清空数据",
            MessageBoxButton.YesNo,
            MessageBoxImage.Warning);

        if (res == MessageBoxResult.Yes)
        {
            await _state.ClearAllStatsAsync();
            SyncFromState();
        }
    }

    private async void CheckUpdateBtn_Click(object sender, RoutedEventArgs e)
    {
        await _state.CheckForUpdatesAsync(manual: true);
        SyncUpdateSection();
    }

    private async void InstallUpdateBtn_Click(object sender, RoutedEventArgs e)
    {
        await _state.InstallAvailableUpdateAsync();
        SyncUpdateSection();
    }

    private void OpenReleaseBtn_Click(object sender, RoutedEventArgs e) => _state.OpenReleasePage();

    private void AutoCheckUpdatesCheck_Changed(object sender, RoutedEventArgs e)
    {
        if (_initializing) return;
        _state.AutoCheckUpdates = AutoCheckUpdatesCheck.IsChecked == true;
    }
}
