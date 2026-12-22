using System.ComponentModel;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using Clikey.App.Native;
using Clikey.App.Services;
using Clikey.App.Theme;
using Clikey.Core.Models;
using MediaColor = System.Windows.Media.Color;
using MediaPoint = System.Windows.Point;
using WpfButton = System.Windows.Controls.Button;
using WpfCursors = System.Windows.Input.Cursors;

namespace Clikey.App.Views;

public partial class MainWindow : Window
{
    private readonly AppState _state;
    private bool _allowRealClose;
    private bool _updatingToggle;

    public MainWindow(AppState state)
    {
        _state = state;
        InitializeComponent();

        Icon = AppIconGenerator.CreateWindowIcon();
        KeyboardHeatmap.AttachState(_state);
        HourlyChart.AttachState(_state);

        SourceInitialized += (_, _) => DwmGlassHelper.ApplyWindowChromeTheme(this, _state.IsDarkTheme);
        IsVisibleChanged += (_, _) => _state.SetMainWindowVisible(IsVisible);

        _state.PropertyChanged += (_, e) =>
        {
            Dispatcher.BeginInvoke(() => HandleStatePropertyChanged(e.PropertyName));
        };
        _state.ThemeOrPaletteChanged += () =>
        {
            Dispatcher.BeginInvoke(() =>
            {
                DwmGlassHelper.ApplyWindowChromeTheme(this, _state.IsDarkTheme);
                RefreshVisuals();
            });
        };

        RefreshVisuals();
    }

    public void ForceClose()
    {
        _allowRealClose = true;
        Close();
    }

    protected override void OnClosing(CancelEventArgs e)
    {
        if (!_allowRealClose)
        {
            // 关闭主窗口时最小化隐藏至系统托盘继续后台静默统计（与 macOS 一致）
            e.Cancel = true;
            Hide();
            return;
        }
        base.OnClosing(e);
    }

    private void HandleStatePropertyChanged(string? propertyName)
    {
        if (propertyName is nameof(AppState.DisplayedSummary)
            or nameof(AppState.SelectedScope)
            or nameof(AppState.SelectedDate)
            or nameof(AppState.SelectedKeyCode)
            or nameof(AppState.IsPaused)
            or nameof(AppState.MonitorState)
            or nameof(AppState.TrackMouseDistance)
            or nameof(AppState.LastFlushDate)
            or nameof(AppState.StatusBannerMessage)
            or nameof(AppState.UpdateState)
            or nameof(AppState.ShouldShowUpdateBanner)
            or nameof(AppState.AvailableDates)
            or nameof(AppState.HeatmapPalette)
            or nameof(AppState.IsDarkTheme))
        {
            RefreshVisuals();
        }
    }

    private void RefreshVisuals()
    {
        var tokens = ThemePaletteHelper.GetTokens(_state.IsDarkTheme);
        var palette = _state.HeatmapPalette;
        var accent = palette.AccentColor();
        var secondary = palette.SecondaryColor();
        var summary = _state.DisplayedSummary;

        // 1. 整体背景与极淡环境氛围光
        WindowRoot.Background = tokens.WindowBackground;
        AmbientOrbTop.Fill = new RadialGradientBrush(accent.ToMediaColor(180), MediaColor.FromArgb(0, 0, 0, 0));
        AmbientOrbBottom.Fill = new RadialGradientBrush(secondary.ToMediaColor(180), MediaColor.FromArgb(0, 0, 0, 0));

        // 2. 顶部控制栏
        TopToolbarBorder.Background = tokens.WindowBackground;
        TopToolbarBorder.BorderBrush = tokens.CardBorder;

        BrandPill.Background = tokens.CardBackground;
        BrandPill.BorderBrush = tokens.CardBorder;
        BrandTitleText.Foreground = tokens.TextPrimary;
        StatusLabelText.Text = _state.StatusText;
        StatusLabelText.Foreground = tokens.TextSecondary;
        StatusDot.Fill = _state.MonitorState == MonitorState.Error
            ? ThemePaletteHelper.FrozenBrush(239, 68, 68)
            : _state.IsPaused
                ? ThemePaletteHelper.FrozenBrush(245, 158, 11)
                : ThemePaletteHelper.FrozenBrush(34, 197, 94);

        ScopePillContainer.Background = tokens.PillBackground;
        ScopePillContainer.BorderBrush = tokens.SubtleBorder;
        StyleScopeButton(ScopeSingleDayBtn, _state.SelectedScope == StatsDateScope.SingleDay, tokens);
        StyleScopeButton(Scope7DaysBtn, _state.SelectedScope == StatsDateScope.Last7Days, tokens);
        StyleScopeButton(Scope30DaysBtn, _state.SelectedScope == StatsDateScope.Last30Days, tokens);
        StyleScopeButton(ScopeAllTimeBtn, _state.SelectedScope == StatsDateScope.AllTime, tokens);

        StyleCircleButton(PauseToggleBtn, _state.IsPaused ? "▶" : "⏸",
            _state.IsPaused ? ThemePaletteHelper.FrozenBrush(70, 245, 158, 11) : tokens.CardBackground,
            tokens);
        PauseToggleBtn.ToolTip = _state.IsPaused ? "恢复统计" : "暂停统计";

        StyleCircleButton(FlushNowBtn, "↻", tokens.CardBackground, tokens);
        StyleCircleButton(ThemeToggleBtn, _state.IsDarkTheme ? "☀" : "☾", tokens.CardBackground, tokens);
        ThemeToggleBtn.ToolTip = _state.IsDarkTheme ? "切换至浅色模式" : "切换至深色模式";
        StyleCircleButton(SettingsBtn, "⚙", tokens.CardBackground, tokens);

        // 3. 日期副栏
        if (_state.SelectedScope == StatsDateScope.SingleDay)
        {
            SingleDayNavPanel.Visibility = Visibility.Visible;
            MultiDayScopePill.Visibility = Visibility.Collapsed;
            DateNavPill.Background = tokens.CardBackground;
            DateNavPill.BorderBrush = tokens.CardBorder;
            PrevDayBtn.Foreground = tokens.TextPrimary;
            NextDayBtn.Foreground = tokens.TextPrimary;
            NextDayBtn.IsEnabled = !_state.IsSelectedDateToday;
            NextDayBtn.Opacity = _state.IsSelectedDateToday ? 0.3 : 1.0;
            SelectedDateText.Text = _state.FormattedSelectedDateTitle;
            SelectedDateText.Foreground = tokens.TextPrimary;

            JumpTodayBtn.Visibility = _state.IsSelectedDateToday ? Visibility.Collapsed : Visibility.Visible;
            JumpTodayBtn.Foreground = accent.ToBrush();
            JumpTodayBtn.Template = CreateChipTemplate(accent.ToBrush(34), new Thickness(10, 4, 10, 4), 12);

            CalendarPopupBorder.Background = tokens.CardBackground;
            CalendarPopupBorder.BorderBrush = tokens.CardBorder;
            PopupJumpTodayBtn.Background = accent.ToBrush();
            PopupJumpTodayBtn.Foreground = ThemePaletteHelper.FrozenBrush(255, 255, 255);
            PopupJumpTodayBtn.Visibility = _state.IsSelectedDateToday ? Visibility.Collapsed : Visibility.Visible;
        }
        else
        {
            SingleDayNavPanel.Visibility = Visibility.Collapsed;
            MultiDayScopePill.Visibility = Visibility.Visible;
            MultiDayScopePill.Background = tokens.CardBackground;
            MultiDayScopePill.BorderBrush = tokens.CardBorder;
            ScopeRangeText.Text = _state.ScopeRangeDescription;
            ScopeRangeText.Foreground = tokens.TextPrimary;
        }

        TotalAllEventsText.Text = $"累计总交互 {summary.TotalAllEvents:N0} 次";
        TotalAllEventsText.Foreground = tokens.TextSecondary;

        // 4. 状态横幅
        if (!string.IsNullOrWhiteSpace(_state.StatusBannerMessage))
        {
            StatusBanner.Visibility = Visibility.Visible;
            StatusBanner.Background = ThemePaletteHelper.FrozenBrush(_state.IsDarkTheme ? (byte)32 : (byte)22, 34, 197, 94);
            StatusBanner.BorderBrush = ThemePaletteHelper.FrozenBrush(110, 34, 197, 94);
            StatusBannerText.Text = _state.StatusBannerMessage;
            StatusBannerText.Foreground = tokens.TextPrimary;
        }
        else
        {
            StatusBanner.Visibility = Visibility.Collapsed;
        }

        // 4.5 新版本自动更新横幅
        if (_state.ShouldShowUpdateBanner && _state.UpdateState.Release is { } rel)
        {
            var st = _state.UpdateState;
            UpdateBanner.Visibility = Visibility.Visible;
            var isManual = st.Stage == UpdateStage.ManualInstallRequired;
            var tint = isManual ? new RgbColor(0.96, 0.62, 0.04) : accent;
            UpdateBanner.Background = tint.ToBrush(_state.IsDarkTheme ? (byte)36 : (byte)22);
            UpdateBanner.BorderBrush = tint.ToBrush(100);
            UpdateBannerTitle.Foreground = tokens.TextPrimary;
            UpdateBannerSub.Foreground = tokens.TextSecondary;
            InstallUpdateBtn.Background = accent.ToBrush();
            InstallUpdateBtn.Foreground = ThemePaletteHelper.FrozenBrush(255, 255, 255);
            SkipUpdateBtn.Foreground = tokens.TextSecondary;

            switch (st.Stage)
            {
                case UpdateStage.Available:
                    UpdateBannerTitle.Text = $"发现新版本 {rel.TagName}（当前 v{_state.CurrentAppVersion}）";
                    UpdateBannerSub.Text = "通过 GitHub Releases 官方校验包原地更新并自动重启，历史数据完整保留。";
                    UpdateBannerProgress.Visibility = Visibility.Collapsed;
                    UpdateBannerActions.Visibility = Visibility.Visible;
                    InstallUpdateBtn.Visibility = Visibility.Visible;
                    InstallUpdateBtn.IsEnabled = true;
                    SkipUpdateBtn.Visibility = Visibility.Visible;
                    break;
                case UpdateStage.Downloading:
                    var pct = (int)Math.Round(st.DownloadProgress * 100);
                    UpdateBannerTitle.Text = $"正在下载 {rel.TagName} 更新包（{pct}%）";
                    UpdateBannerSub.Text = "下载完成后将自动校验 SHA-256 完整性并替换重启。";
                    UpdateBannerProgress.Visibility = Visibility.Visible;
                    UpdateBannerProgress.IsIndeterminate = false;
                    UpdateBannerProgress.Value = pct;
                    UpdateBannerActions.Visibility = Visibility.Collapsed;
                    break;
                case UpdateStage.Verifying:
                    UpdateBannerTitle.Text = $"正在校验 {rel.TagName} 安装包 SHA-256 完整性...";
                    UpdateBannerSub.Text = "请稍候，校验通过后自动安装。";
                    UpdateBannerProgress.Visibility = Visibility.Visible;
                    UpdateBannerProgress.IsIndeterminate = true;
                    UpdateBannerActions.Visibility = Visibility.Collapsed;
                    break;
                case UpdateStage.Installing:
                    UpdateBannerTitle.Text = $"正在安装 {rel.TagName} 并准备重启 Clikey...";
                    UpdateBannerSub.Text = "统计数据已安全存盘，应用即将重启。";
                    UpdateBannerProgress.Visibility = Visibility.Visible;
                    UpdateBannerProgress.IsIndeterminate = true;
                    UpdateBannerActions.Visibility = Visibility.Collapsed;
                    break;
                case UpdateStage.ManualInstallRequired:
                    UpdateBannerTitle.Text = $"新版 {rel.TagName} 已下载就绪";
                    UpdateBannerSub.Text = st.Message ?? "请手动替换当前 Clikey.exe。";
                    UpdateBannerProgress.Visibility = Visibility.Collapsed;
                    UpdateBannerActions.Visibility = Visibility.Visible;
                    InstallUpdateBtn.Visibility = Visibility.Collapsed;
                    SkipUpdateBtn.Visibility = Visibility.Collapsed;
                    break;
            }
        }
        else
        {
            UpdateBanner.Visibility = Visibility.Collapsed;
        }

        // 5. KPI 卡片
        var indigo = new RgbColor(0.39, 0.40, 0.95);
        var pink = new RgbColor(0.93, 0.28, 0.60);
        var topKey = summary.CachedTopKeys.FirstOrDefault();

        StyleKpiCard(KpiCard1, Kpi1Title, Kpi1IconBg, Kpi1Icon, Kpi1Value, Kpi1Sub, accent, tokens,
            summary.TotalKeystrokes.ToString("N0"),
            topKey is not null ? $"最常按：{topKey.DisplayName} ({topKey.Count:N0})" : "等待敲击记录");

        StyleKpiCard(KpiCard2, Kpi2Title, Kpi2IconBg, Kpi2Icon, Kpi2Value, Kpi2Sub, secondary, tokens,
            summary.TotalMouseClicks.ToString("N0"),
            $"左键 {summary.MouseLeftClicks:N0} · 右键 {summary.MouseRightClicks:N0}");

        StyleKpiCard(KpiCard3, Kpi3Title, Kpi3IconBg, Kpi3Icon, Kpi3Value, Kpi3Sub, indigo, tokens,
            summary.MouseScrolls.ToString("N0"),
            _state.TrackMouseDistance
                ? $"移动约 {summary.EstimatedMouseMeters:0.0} 米"
                : "移动统计已关闭 · 省电");

        StyleKpiCard(KpiCard4, Kpi4Title, Kpi4IconBg, Kpi4Icon, Kpi4Value, Kpi4Sub, pink, tokens,
            summary.PeakHourBucket?.Label ?? "--:--",
            summary.PeakHourBucket is { } pk ? $"该小时交互 {pk.TotalCount:N0} 次" : "暂无活跃数据");

        // 6. Top 10 按键卡片
        RenderTopKeysCard(summary, palette, tokens);

        // 7. 鼠标使用统计卡片
        RenderMouseStatsCard(summary, palette, tokens);

        // 8. 页脚隐私条
        FooterPrivacyBar.Background = tokens.CardBackground;
        FooterPrivacyBar.BorderBrush = tokens.CardBorder;
        FooterPrivacyText.Foreground = tokens.TextSecondary;
        LastFlushText.Foreground = tokens.TextMuted;
        LastFlushText.Text = _state.LastFlushDate is { } dt
            ? $"上次存盘 {dt:HH:mm:ss}"
            : "每 30 秒自动存盘";
    }

    private void StyleKpiCard(
        Border card, TextBlock title, Border iconBg, TextBlock icon, TextBlock val, TextBlock sub,
        RgbColor tint, ThemePaletteHelper.SurfaceTokens tokens, string valueText, string subText)
    {
        card.Background = tokens.CardBackground;
        card.BorderBrush = tokens.CardBorder;
        title.Foreground = tokens.TextSecondary;
        iconBg.Background = tint.ToBrush(_state.IsDarkTheme ? (byte)46 : (byte)32);
        icon.Foreground = tint.ToBrush();
        val.Text = valueText;
        val.Foreground = tokens.TextPrimary;
        sub.Text = subText;
        sub.Foreground = tokens.TextSecondary;
    }

    private void RenderTopKeysCard(UsageSummary summary, HeatmapPalette palette, ThemePaletteHelper.SurfaceTokens tokens)
    {
        var accent = palette.AccentColor();
        TopKeysCard.Background = tokens.CardBackground;
        TopKeysCard.BorderBrush = tokens.CardBorder;
        TopKeysIconBg.Background = accent.ToBrush(_state.IsDarkTheme ? (byte)46 : (byte)32);
        TopKeysTitle.Foreground = tokens.TextPrimary;
        TopKeysSubtitle.Foreground = tokens.TextSecondary;

        var items = summary.TopKeys(10);
        TopKeysListPanel.Children.Clear();

        if (items.Count == 0)
        {
            TopKeysEmptyPanel.Visibility = Visibility.Visible;
            TopKeysEmptyText.Foreground = tokens.TextSecondary;
            TopKeysSubtitle.Text = "开始打字后自动统计排名";
            return;
        }

        TopKeysEmptyPanel.Visibility = Visibility.Collapsed;
        TopKeysSubtitle.Text = "点击条目联动高亮热力图与时段分布";
        var maxVal = Math.Max(items[0].Count, 1);

        for (var i = 0; i < items.Count; i++)
        {
            var item = items[i];
            var isSelected = _state.SelectedKeyCode == item.KeyCode;
            var ratio = Math.Max(0.04, (double)item.Count / maxVal);
            var barColor = palette.HeatColor(Math.Max(0.18, ratio));

            var rowGrid = new Grid();
            rowGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(28) });
            rowGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(116) });
            rowGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            rowGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(60) });
            rowGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(46) });

            var rankBadge = new Border
            {
                Width = 20,
                Height = 20,
                CornerRadius = new CornerRadius(10),
                Background = i < 3 ? barColor.ToBrush() : tokens.TrackBackground,
                HorizontalAlignment = System.Windows.HorizontalAlignment.Left,
                VerticalAlignment = VerticalAlignment.Center,
                Child = new TextBlock
                {
                    Text = (i + 1).ToString(),
                    FontSize = 10.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = i < 3 ? ThemePaletteHelper.FrozenBrush(255, 255, 255) : tokens.TextSecondary,
                    HorizontalAlignment = System.Windows.HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                }
            };
            Grid.SetColumn(rankBadge, 0);
            rowGrid.Children.Add(rankBadge);

            var nameText = new TextBlock
            {
                Text = item.DisplayName,
                FontSize = 12.5,
                FontWeight = FontWeights.Medium,
                Foreground = tokens.TextPrimary,
                VerticalAlignment = VerticalAlignment.Center,
                TextTrimming = TextTrimming.CharacterEllipsis,
                Margin = new Thickness(0, 0, 8, 0)
            };
            Grid.SetColumn(nameText, 1);
            rowGrid.Children.Add(nameText);

            var barHost = BuildProgressBar(ratio, barColor, tokens.TrackBackground);
            barHost.VerticalAlignment = VerticalAlignment.Center;
            barHost.Margin = new Thickness(0, 0, 10, 0);
            Grid.SetColumn(barHost, 2);
            rowGrid.Children.Add(barHost);

            var countText = new TextBlock
            {
                Text = item.Count.ToString("N0"),
                FontSize = 12.5,
                FontWeight = FontWeights.SemiBold,
                FontFamily = new System.Windows.Media.FontFamily("Consolas"),
                Foreground = tokens.TextPrimary,
                HorizontalAlignment = System.Windows.HorizontalAlignment.Right,
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(countText, 3);
            rowGrid.Children.Add(countText);

            var pctText = new TextBlock
            {
                Text = $"{item.Ratio * 100:0.0}%",
                FontSize = 11,
                FontFamily = new System.Windows.Media.FontFamily("Consolas"),
                Foreground = tokens.TextSecondary,
                HorizontalAlignment = System.Windows.HorizontalAlignment.Right,
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(pctText, 4);
            rowGrid.Children.Add(pctText);

            var rowBorder = new Border
            {
                CornerRadius = new CornerRadius(10),
                Padding = new Thickness(8, 5.5, 8, 5.5),
                Margin = new Thickness(0, 0, 0, 3),
                Cursor = WpfCursors.Hand,
                Background = isSelected ? accent.ToBrush(_state.IsDarkTheme ? (byte)42 : (byte)26) : System.Windows.Media.Brushes.Transparent,
                BorderBrush = isSelected ? accent.ToBrush(140) : System.Windows.Media.Brushes.Transparent,
                BorderThickness = new Thickness(1),
                Child = rowGrid
            };

            var capturedKey = item.KeyCode;
            rowBorder.MouseLeftButtonUp += (_, _) =>
            {
                _state.SelectedKeyCode = _state.SelectedKeyCode == capturedKey ? null : capturedKey;
            };

            TopKeysListPanel.Children.Add(rowBorder);
        }
    }

    private void RenderMouseStatsCard(UsageSummary summary, HeatmapPalette palette, ThemePaletteHelper.SurfaceTokens tokens)
    {
        var secondary = palette.SecondaryColor();
        MouseStatsCard.Background = tokens.CardBackground;
        MouseStatsCard.BorderBrush = tokens.CardBorder;
        MouseIconBg.Background = secondary.ToBrush(_state.IsDarkTheme ? (byte)46 : (byte)32);
        MouseStatsTitle.Foreground = tokens.TextPrimary;
        MouseStatsSubtitle.Foreground = tokens.TextSecondary;
        MouseTotalBadge.Background = tokens.SubtleSurface;
        MouseTotalText.Foreground = tokens.TextSecondary;
        MouseTotalText.Text = $"合计 {summary.TotalMouseActions:N0}";

        MouseItemsPanel.Children.Clear();
        var total = Math.Max(summary.TotalMouseActions, 1);

        (string Title, int Count, RgbColor Color)[] mouseRows =
        [
            ("左键点击", summary.MouseLeftClicks, secondary),
            ("右键点击", summary.MouseRightClicks, new RgbColor(0.24, 0.56, 0.98)),
            ("滚轮 / 滚动", summary.MouseScrolls, new RgbColor(0.39, 0.40, 0.95)),
            ("中键 / 侧键", summary.MouseMiddleClicks + summary.MouseOtherClicks, new RgbColor(0.66, 0.36, 0.96))
        ];

        foreach (var (title, count, color) in mouseRows)
        {
            var ratio = (double)count / total;
            var stack = new StackPanel { Margin = new Thickness(0, 0, 0, 12) };

            var header = new Grid { Margin = new Thickness(0, 0, 0, 5) };
            header.Children.Add(new TextBlock
            {
                Text = title,
                FontSize = 13,
                FontWeight = FontWeights.Medium,
                Foreground = tokens.TextPrimary
            });

            var right = new StackPanel { Orientation = System.Windows.Controls.Orientation.Horizontal, HorizontalAlignment = System.Windows.HorizontalAlignment.Right };
            right.Children.Add(new TextBlock
            {
                Text = count.ToString("N0"),
                FontSize = 13,
                FontWeight = FontWeights.SemiBold,
                FontFamily = new System.Windows.Media.FontFamily("Consolas"),
                Foreground = tokens.TextPrimary,
                Margin = new Thickness(0, 0, 8, 0)
            });
            right.Children.Add(new TextBlock
            {
                Text = $"{ratio * 100:0}%",
                FontSize = 11.5,
                FontFamily = new System.Windows.Media.FontFamily("Consolas"),
                Foreground = tokens.TextSecondary,
                Width = 34,
                TextAlignment = TextAlignment.Right
            });
            header.Children.Add(right);
            stack.Children.Add(header);

            stack.Children.Add(BuildProgressBar(count > 0 ? Math.Max(0.03, ratio) : 0, color, tokens.TrackBackground));
            MouseItemsPanel.Children.Add(stack);
        }

        // 鼠标移动距离区块
        MouseDistanceBox.Background = tokens.SubtleSurface;
        MouseDistanceBox.BorderBrush = tokens.SubtleBorder;
        MouseDistTitle.Foreground = tokens.TextPrimary;
        MouseDistOffBadge.Background = tokens.TrackBackground;
        MouseDistOffBadgeText.Foreground = tokens.TextSecondary;
        MouseDistOffBadge.Visibility = _state.TrackMouseDistance ? Visibility.Collapsed : Visibility.Visible;
        MouseDistSub.Foreground = tokens.TextSecondary;

        if (_state.TrackMouseDistance || summary.MouseDistancePixels > 0)
        {
            MouseDistSub.Text = $"约 {summary.EstimatedMouseMeters:0.0} 米（{summary.MouseDistancePixels:0} px）";
        }
        else
        {
            MouseDistSub.Text = "高频移动事件较耗电，默认不统计，按需开启";
        }

        _updatingToggle = true;
        TrackMouseDistanceToggle.IsChecked = _state.TrackMouseDistance;
        _updatingToggle = false;
    }

    private static Grid BuildProgressBar(double ratio, RgbColor fillColor, System.Windows.Media.Brush trackBrush)
    {
        var clamped = Math.Clamp(ratio, 0.0, 1.0);
        var host = new Grid { Height = 7 };
        host.Children.Add(new Border
        {
            CornerRadius = new CornerRadius(3.5),
            Background = trackBrush
        });

        if (clamped > 0)
        {
            var innerGrid = new Grid();
            innerGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(clamped, GridUnitType.Star) });
            innerGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Math.Max(0.0001, 1.0 - clamped), GridUnitType.Star) });

            var grad = new LinearGradientBrush(fillColor.ToMediaColor(195), fillColor.ToMediaColor(), new MediaPoint(0, 0), new MediaPoint(1, 0));
            grad.Freeze();
            var bar = new Border
            {
                CornerRadius = new CornerRadius(3.5),
                Background = grad
            };
            Grid.SetColumn(bar, 0);
            innerGrid.Children.Add(bar);
            host.Children.Add(innerGrid);
        }

        return host;
    }

    private static void StyleScopeButton(WpfButton btn, bool active, ThemePaletteHelper.SurfaceTokens tokens)
    {
        btn.Foreground = active ? tokens.TextPrimary : tokens.TextSecondary;
        btn.FontWeight = active ? FontWeights.SemiBold : FontWeights.Normal;
        btn.FontSize = 12.5;
        btn.Template = CreateChipTemplate(active ? tokens.PillActiveBackground : System.Windows.Media.Brushes.Transparent, new Thickness(14, 6, 14, 6), 14);
    }

    private static void StyleCircleButton(WpfButton btn, string glyph, System.Windows.Media.Brush bg, ThemePaletteHelper.SurfaceTokens tokens)
    {
        btn.Content = glyph;
        btn.Foreground = tokens.TextPrimary;
        btn.FontSize = 13.5;

        var template = new ControlTemplate(typeof(WpfButton));
        var bd = new FrameworkElementFactory(typeof(Border));
        bd.SetValue(Border.BackgroundProperty, bg);
        bd.SetValue(Border.BorderBrushProperty, tokens.CardBorder);
        bd.SetValue(Border.BorderThicknessProperty, new Thickness(1));
        bd.SetValue(Border.CornerRadiusProperty, new CornerRadius(17));
        var cp = new FrameworkElementFactory(typeof(ContentPresenter));
        cp.SetValue(HorizontalAlignmentProperty, System.Windows.HorizontalAlignment.Center);
        cp.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
        bd.AppendChild(cp);
        template.VisualTree = bd;
        btn.Template = template;
    }

    private static ControlTemplate CreateChipTemplate(System.Windows.Media.Brush bg, Thickness padding, double radius)
    {
        var template = new ControlTemplate(typeof(WpfButton));
        var bd = new FrameworkElementFactory(typeof(Border));
        bd.SetValue(Border.BackgroundProperty, bg);
        bd.SetValue(Border.CornerRadiusProperty, new CornerRadius(radius));
        bd.SetValue(Border.PaddingProperty, padding);
        var cp = new FrameworkElementFactory(typeof(ContentPresenter));
        cp.SetValue(HorizontalAlignmentProperty, System.Windows.HorizontalAlignment.Center);
        cp.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
        bd.AppendChild(cp);
        template.VisualTree = bd;
        return template;
    }

    // ------------------------------------------------------------------
    // 事件处理
    // ------------------------------------------------------------------

    private void ScopeSingleDayBtn_Click(object sender, RoutedEventArgs e) => _state.SelectedScope = StatsDateScope.SingleDay;
    private void Scope7DaysBtn_Click(object sender, RoutedEventArgs e) => _state.SelectedScope = StatsDateScope.Last7Days;
    private void Scope30DaysBtn_Click(object sender, RoutedEventArgs e) => _state.SelectedScope = StatsDateScope.Last30Days;
    private void ScopeAllTimeBtn_Click(object sender, RoutedEventArgs e) => _state.SelectedScope = StatsDateScope.AllTime;

    private void PauseToggleBtn_Click(object sender, RoutedEventArgs e) => _state.TogglePause();

    private async void FlushNowBtn_Click(object sender, RoutedEventArgs e)
    {
        await _state.FlushNowAsync();
        _state.ShowBanner("已同步写入本地 SQLite 并刷新数据");
    }

    private void ThemeToggleBtn_Click(object sender, RoutedEventArgs e)
    {
        _state.ThemePreference = _state.IsDarkTheme ? ThemePreference.Light : ThemePreference.Dark;
    }

    private void SettingsBtn_Click(object sender, RoutedEventArgs e)
    {
        var dialog = new SettingsWindow(_state) { Owner = this };
        dialog.ShowDialog();
    }

    private void PrevDayBtn_Click(object sender, RoutedEventArgs e) => _state.StepDate(-1);
    private void NextDayBtn_Click(object sender, RoutedEventArgs e) => _state.StepDate(1);

    private void JumpTodayBtn_Click(object sender, RoutedEventArgs e)
    {
        CalendarPopup.IsOpen = false;
        _state.JumpToToday();
    }

    private void CalendarToggleBtn_Click(object sender, RoutedEventArgs e)
    {
        DateCalendar.DisplayDateEnd = DateTime.Today;
        DateCalendar.SelectedDate = _state.SelectedDate;
        DateCalendar.DisplayDate = _state.SelectedDate;
        CalendarPopup.IsOpen = !CalendarPopup.IsOpen;
    }

    private void DateCalendar_SelectedDatesChanged(object sender, SelectionChangedEventArgs e)
    {
        if (DateCalendar.SelectedDate is DateTime picked)
        {
            CalendarPopup.IsOpen = false;
            _state.SelectedDate = picked;
        }
    }

    private void TrackMouseDistanceToggle_Changed(object sender, RoutedEventArgs e)
    {
        if (_updatingToggle) return;
        _state.TrackMouseDistance = TrackMouseDistanceToggle.IsChecked == true;
    }

    private async void InstallUpdateBtn_Click(object sender, RoutedEventArgs e)
    {
        InstallUpdateBtn.IsEnabled = false;
        await _state.InstallAvailableUpdateAsync();
    }

    private void OpenReleaseBtn_Click(object sender, RoutedEventArgs e) => _state.OpenReleasePage();

    private void SkipUpdateBtn_Click(object sender, RoutedEventArgs e) => _state.SkipAvailableUpdate();
}
