using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;
using Clikey.App.Services;
using Clikey.App.Theme;
using Clikey.Core.Models;
using MediaPoint = System.Windows.Point;
using WpfButton = System.Windows.Controls.Button;
using WpfUserControl = System.Windows.Controls.UserControl;

namespace Clikey.App.Controls;

public partial class HourlyChartControl : WpfUserControl
{
    private AppState? _state;
    private int? _hoveredIndex;
    private IReadOnlyList<TimeBucketStat> _currentBuckets = [];
    private double _plotLeft = 44;
    private double _plotRight = 12;
    private double _plotTop = 10;
    private double _plotBottom = 26;

    public HourlyChartControl()
    {
        InitializeComponent();
    }

    public void AttachState(AppState state)
    {
        _state = state;
        _state.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName is nameof(AppState.DisplayedSummary)
                or nameof(AppState.TimeGranularity)
                or nameof(AppState.HeatmapPalette)
                or nameof(AppState.SelectedKeyCode)
                or nameof(AppState.IsDarkTheme))
            {
                Dispatcher.BeginInvoke(RefreshAll);
            }
        };
        RefreshAll();
    }

    public void RefreshAll()
    {
        if (_state is null) return;

        var tokens = ThemePaletteHelper.GetTokens(_state.IsDarkTheme);
        var palette = _state.HeatmapPalette;
        var accent = palette.AccentColor();
        var secondary = palette.SecondaryColor();
        var summary = _state.DisplayedSummary;
        var selectedKey = _state.SelectedKeyCode;

        CardRoot.Background = tokens.CardBackground;
        CardRoot.BorderBrush = tokens.CardBorder;
        IconBadge.Background = secondary.ToBrush(_state.IsDarkTheme ? (byte)46 : (byte)32);
        IconGlyph.Foreground = secondary.ToBrush();

        TitleText.Foreground = tokens.TextPrimary;
        SubtitleText.Foreground = tokens.TextSecondary;

        if (!string.IsNullOrEmpty(selectedKey))
        {
            TitleText.Text = $"「{EventKey.DisplayName(selectedKey)}」24 小时敲击节奏";
            SubtitleText.Text = "移动鼠标至柱体上方可查看该键各时段敲击次数";
            _currentBuckets = summary.HourlyDistribution(selectedKey);
            GranularityPill.Visibility = Visibility.Collapsed;
            BackToAllBtn.Visibility = Visibility.Visible;
            LegendMouseGroup.Visibility = Visibility.Collapsed;
            StylePillBtn(BackToAllBtn, true, tokens);
        }
        else
        {
            TitleText.Text = "活跃时段分布";
            SubtitleText.Text = summary.PeakHourBucket is { } peak
                ? $"峰值时段 {peak.Label} · 合计 {peak.TotalCount:N0} 次交互"
                : "移动鼠标至柱体上方可查看精确时段数据";
            _currentBuckets = _state.TimeGranularity == TimeGranularity.Hourly
                ? summary.HourlyBuckets
                : summary.HalfHourBuckets;
            GranularityPill.Visibility = Visibility.Visible;
            BackToAllBtn.Visibility = Visibility.Collapsed;
            LegendMouseGroup.Visibility = Visibility.Visible;
        }

        GranularityPill.Background = tokens.PillBackground;
        GranularityPill.BorderBrush = tokens.SubtleBorder;
        StylePillBtn(HourlyBtn, _state.TimeGranularity == TimeGranularity.Hourly, tokens);
        StylePillBtn(HalfHourlyBtn, _state.TimeGranularity == TimeGranularity.HalfHourly, tokens);

        LegendKbDot.Fill = accent.ToBrush();
        LegendKbLabel.Foreground = tokens.TextSecondary;
        LegendMouseDot.Fill = secondary.ToBrush();
        LegendMouseLabel.Foreground = tokens.TextSecondary;

        EmptyTitleText.Foreground = tokens.TextSecondary;
        EmptySubText.Foreground = tokens.TextMuted;

        if (_currentBuckets.All(b => b.TotalCount == 0))
        {
            EmptyStatePanel.Visibility = Visibility.Visible;
            ChartCanvas.Visibility = Visibility.Collapsed;
            HoverPill.Visibility = Visibility.Collapsed;
            return;
        }

        EmptyStatePanel.Visibility = Visibility.Collapsed;
        ChartCanvas.Visibility = Visibility.Visible;
        RenderChart(tokens);
        UpdateHoverPill(tokens);
    }

    private void RenderChart(ThemePaletteHelper.SurfaceTokens tokens)
    {
        if (_state is null) return;
        ChartCanvas.Children.Clear();

        var w = ChartCanvas.ActualWidth;
        var h = ChartCanvas.ActualHeight;
        if (w < 100 || h < 80 || _currentBuckets.Count == 0) return;

        var plotW = Math.Max(40, w - _plotLeft - _plotRight);
        var plotH = Math.Max(40, h - _plotTop - _plotBottom);

        var maxVal = _currentBuckets.Max(b => b.TotalCount);
        var yMax = ComputeNiceYMax(maxVal);
        const int yTicks = 4;

        // 1. 水平网格线与 Y 轴刻度
        for (var i = 0; i <= yTicks; i++)
        {
            var ratio = (double)i / yTicks;
            var y = _plotTop + plotH * (1.0 - ratio);
            var tickVal = (int)Math.Round(yMax * ratio);

            var line = new Line
            {
                X1 = _plotLeft,
                X2 = _plotLeft + plotW,
                Y1 = y,
                Y2 = y,
                Stroke = tokens.GridLine,
                StrokeThickness = 1
            };
            ChartCanvas.Children.Add(line);

            var label = new TextBlock
            {
                Text = ThemePaletteHelper.ShortCount(tickVal),
                FontSize = 10,
                FontFamily = new System.Windows.Media.FontFamily("Consolas"),
                Foreground = tokens.TextMuted,
                Width = _plotLeft - 8,
                TextAlignment = TextAlignment.Right
            };
            Canvas.SetLeft(label, 0);
            Canvas.SetTop(label, y - 7);
            ChartCanvas.Children.Add(label);
        }

        var count = _currentBuckets.Count;
        var slotW = plotW / count;
        var barW = Math.Max(3, slotW * (count <= 24 ? 0.62 : 0.68));
        var isSingleKey = !string.IsNullOrEmpty(_state.SelectedKeyCode);

        var accent = _state.HeatmapPalette.AccentColor();
        var secondary = _state.HeatmapPalette.SecondaryColor();

        var kbBrush = new LinearGradientBrush(accent.ToMediaColor(), accent.ToMediaColor(175), new MediaPoint(0, 0), new MediaPoint(0, 1));
        kbBrush.Freeze();
        var mouseBrush = new LinearGradientBrush(secondary.ToMediaColor(), secondary.ToMediaColor(165), new MediaPoint(0, 0), new MediaPoint(0, 1));
        mouseBrush.Freeze();

        // 2. 悬停虚线指示线
        if (_hoveredIndex is int hIdx && hIdx >= 0 && hIdx < count)
        {
            var cx = _plotLeft + (hIdx + 0.5) * slotW;
            var guide = new Line
            {
                X1 = cx,
                X2 = cx,
                Y1 = _plotTop,
                Y2 = _plotTop + plotH,
                Stroke = tokens.TextMuted,
                StrokeThickness = 1,
                StrokeDashArray = new DoubleCollection { 4, 4 },
                Opacity = 0.55
            };
            ChartCanvas.Children.Add(guide);
        }

        // 3. 堆叠渐变柱体（下方键盘，上方鼠标）
        for (var i = 0; i < count; i++)
        {
            var bucket = _currentBuckets[i];
            var barLeft = _plotLeft + i * slotW + (slotW - barW) / 2.0;
            var opacity = _hoveredIndex is null || _hoveredIndex == i ? 1.0 : 0.35;

            var kbH = bucket.KeyboardCount > 0 ? Math.Max(2, plotH * bucket.KeyboardCount / yMax) : 0;
            var mouseH = !isSingleKey && bucket.MouseCount > 0 ? Math.Max(2, plotH * bucket.MouseCount / yMax) : 0;

            if (kbH + mouseH > plotH)
            {
                var scale = plotH / (kbH + mouseH);
                kbH *= scale;
                mouseH *= scale;
            }

            if (kbH > 0)
            {
                var topRadius = mouseH > 0 ? 0 : Math.Min(4, barW / 2);
                var kbRect = new Border
                {
                    Width = barW,
                    Height = kbH,
                    Background = kbBrush,
                    Opacity = opacity,
                    CornerRadius = new CornerRadius(topRadius, topRadius, 0, 0)
                };
                Canvas.SetLeft(kbRect, barLeft);
                Canvas.SetTop(kbRect, _plotTop + plotH - kbH);
                ChartCanvas.Children.Add(kbRect);
            }

            if (mouseH > 0)
            {
                var topRadius = Math.Min(4, barW / 2);
                var mRect = new Border
                {
                    Width = barW,
                    Height = mouseH,
                    Background = mouseBrush,
                    Opacity = opacity,
                    CornerRadius = new CornerRadius(topRadius, topRadius, 0, 0)
                };
                Canvas.SetLeft(mRect, barLeft);
                Canvas.SetTop(mRect, _plotTop + plotH - kbH - mouseH);
                ChartCanvas.Children.Add(mRect);
            }
        }

        // 4. X 轴刻度标签
        var isHourly = isSingleKey || _state.TimeGranularity == TimeGranularity.Hourly;
        var step = isHourly ? 3 : 6;
        for (var i = 0; i < count; i += step)
        {
            var cx = _plotLeft + (i + 0.5) * slotW;
            var text = isHourly ? $"{i:D2}时" : DateSlotHelper.HalfHourLabel(i);
            var lbl = new TextBlock
            {
                Text = text,
                FontSize = 10,
                FontFamily = new System.Windows.Media.FontFamily("Consolas"),
                Foreground = tokens.TextMuted,
                Width = 38,
                TextAlignment = TextAlignment.Center
            };
            Canvas.SetLeft(lbl, cx - 19);
            Canvas.SetTop(lbl, _plotTop + plotH + 6);
            ChartCanvas.Children.Add(lbl);
        }
    }

    private void UpdateHoverPill(ThemePaletteHelper.SurfaceTokens tokens)
    {
        if (_state is null || _hoveredIndex is not int idx || idx < 0 || idx >= _currentBuckets.Count)
        {
            HoverPill.Visibility = Visibility.Collapsed;
            return;
        }

        var bucket = _currentBuckets[idx];
        var secondary = _state.HeatmapPalette.SecondaryColor();
        var accent = _state.HeatmapPalette.AccentColor();

        HoverPill.Visibility = Visibility.Visible;
        HoverPill.Background = secondary.ToBrush(_state.IsDarkTheme ? (byte)36 : (byte)22);
        HoverPill.BorderBrush = secondary.ToBrush(100);

        HoverTimeText.Text = bucket.Label;
        HoverTimeText.Foreground = tokens.TextPrimary;
        HoverKbDot.Fill = accent.ToBrush();
        HoverKbText.Text = $"键盘 {bucket.KeyboardCount:N0}";
        HoverKbText.Foreground = tokens.TextPrimary;

        if (string.IsNullOrEmpty(_state.SelectedKeyCode))
        {
            HoverMouseGroup.Visibility = Visibility.Visible;
            HoverMouseDot.Fill = secondary.ToBrush();
            HoverMouseText.Text = $"鼠标 {bucket.MouseCount:N0}";
            HoverMouseText.Foreground = tokens.TextPrimary;
        }
        else
        {
            HoverMouseGroup.Visibility = Visibility.Collapsed;
        }
    }

    private static double ComputeNiceYMax(int maxVal)
    {
        if (maxVal <= 4) return 4;
        var mag = Math.Pow(10, Math.Floor(Math.Log10(maxVal)));
        var norm = maxVal / mag;
        double nice = norm <= 1.2 ? 1.2 : norm <= 2 ? 2 : norm <= 4 ? 4 : norm <= 5 ? 5 : norm <= 8 ? 8 : 10;
        return Math.Ceiling(nice * mag);
    }

    private static void StylePillBtn(WpfButton btn, bool active, ThemePaletteHelper.SurfaceTokens tokens)
    {
        btn.Foreground = active ? tokens.TextPrimary : tokens.TextSecondary;
        btn.FontWeight = active ? FontWeights.SemiBold : FontWeights.Normal;
        btn.FontSize = 11.5;

        var template = new ControlTemplate(typeof(WpfButton));
        var bd = new FrameworkElementFactory(typeof(Border));
        bd.SetValue(Border.BackgroundProperty, active ? tokens.PillActiveBackground : System.Windows.Media.Brushes.Transparent);
        bd.SetValue(Border.CornerRadiusProperty, new CornerRadius(11));
        bd.SetValue(Border.PaddingProperty, new Thickness(10, 3, 10, 3));
        var cp = new FrameworkElementFactory(typeof(ContentPresenter));
        cp.SetValue(HorizontalAlignmentProperty, System.Windows.HorizontalAlignment.Center);
        cp.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
        bd.AppendChild(cp);
        template.VisualTree = bd;
        btn.Template = template;
    }

    private void ChartCanvas_SizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (_state is not null) RenderChart(ThemePaletteHelper.GetTokens(_state.IsDarkTheme));
    }

    private void ChartCanvas_MouseMove(object sender, System.Windows.Input.MouseEventArgs e)
    {
        if (_state is null || _currentBuckets.Count == 0) return;
        var pos = e.GetPosition(ChartCanvas);
        var plotW = Math.Max(40, ChartCanvas.ActualWidth - _plotLeft - _plotRight);
        var relX = pos.X - _plotLeft;

        int? nextIdx = null;
        if (relX >= 0 && relX <= plotW)
        {
            var idx = (int)(relX / (plotW / _currentBuckets.Count));
            if (idx >= 0 && idx < _currentBuckets.Count) nextIdx = idx;
        }

        if (nextIdx != _hoveredIndex)
        {
            _hoveredIndex = nextIdx;
            var tokens = ThemePaletteHelper.GetTokens(_state.IsDarkTheme);
            RenderChart(tokens);
            UpdateHoverPill(tokens);
        }
    }

    private void ChartCanvas_MouseLeave(object sender, System.Windows.Input.MouseEventArgs e)
    {
        if (_hoveredIndex is null || _state is null) return;
        _hoveredIndex = null;
        var tokens = ThemePaletteHelper.GetTokens(_state.IsDarkTheme);
        RenderChart(tokens);
        UpdateHoverPill(tokens);
    }

    private void HourlyBtn_Click(object sender, RoutedEventArgs e)
    {
        if (_state is not null) _state.TimeGranularity = TimeGranularity.Hourly;
    }

    private void HalfHourlyBtn_Click(object sender, RoutedEventArgs e)
    {
        if (_state is not null) _state.TimeGranularity = TimeGranularity.HalfHourly;
    }

    private void BackToAllBtn_Click(object sender, RoutedEventArgs e)
    {
        if (_state is not null) _state.SelectedKeyCode = null;
    }
}
