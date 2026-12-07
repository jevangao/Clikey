using System.Windows;
using System.Windows.Controls;
using Clikey.App.Native;
using Clikey.App.Services;
using Clikey.App.Theme;
using Clikey.Core.Models;
using Microsoft.Win32;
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

        _state.ThemeOrPaletteChanged += () =>
        {
            Dispatcher.BeginInvoke(() =>
            {
                DwmGlassHelper.ApplyWindowChromeTheme(this, _state.IsDarkTheme);
                ApplyTheme();
            });
        };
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

        _initializing = false;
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

        foreach (var sec in new[] { SecKeyboardTitle, SecCaptureTitle, SecSystemTitle, SecPrivacyTitle, SecDataTitle })
        {
            sec.Foreground = tokens.TextSecondary;
        }

        foreach (var card in new[] { CardKeyboard, CardCapture, CardSystem, CardPrivacy, CardData })
        {
            card.Background = tokens.CardBackground;
            card.BorderBrush = tokens.CardBorder;
        }

        ExternalInfoBox.Background = tokens.SubtleSurface;
        ExternalInfoBox.BorderBrush = tokens.SubtleBorder;

        foreach (var primary in new[]
                 {
                     MachineModelLabel, ExternalTitle, ManualLayoutLabel, TrackDistTitle,
                     AutoRepeatTitle, FlushIntervalTitle, ThemeTitle, StartupTitle, DbLabel
                 })
        {
            primary.Foreground = tokens.TextPrimary;
        }

        foreach (var secondary in new[]
                 {
                     MachineModelValue, ExternalValue, ManualLayoutSub, TrackDistSub,
                     AutoRepeatSub, StartupSub, PrivacyBodyText, DbPathText, RecordedDaysText
                 })
        {
            secondary.Foreground = tokens.TextSecondary;
        }

        AutoDetectLayoutCheck.Foreground = tokens.TextPrimary;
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
}
