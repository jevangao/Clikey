using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using Clikey.App.Services;
using Clikey.App.Theme;
using Clikey.Core.Models;
using MediaColor = System.Windows.Media.Color;
using MediaPoint = System.Windows.Point;
using WpfButton = System.Windows.Controls.Button;
using WpfControl = System.Windows.Controls.Control;
using WpfUserControl = System.Windows.Controls.UserControl;
using WpfCursors = System.Windows.Input.Cursors;

namespace Clikey.App.Controls;

public partial class KeyboardHeatmapControl : WpfUserControl
{
    private AppState? _state;
    private string? _hoveredKeyCode;
    private readonly Dictionary<string, KeyCapVisual> _keyVisuals = new(StringComparer.Ordinal);
    private KeyboardLayoutId? _renderedLayoutId;

    private sealed record KeyCapVisual(
        KeyCapSpec Spec,
        Border Container,
        TextBlock? SubLabelText,
        TextBlock MainLabelText,
        TextBlock CountText);

    public KeyboardHeatmapControl()
    {
        InitializeComponent();
        BuildPaletteButtons();
    }

    public void AttachState(AppState state)
    {
        _state = state;
        _state.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName is nameof(AppState.DisplayedSummary)
                or nameof(AppState.HeatmapPalette)
                or nameof(AppState.HeatmapScaleMode)
                or nameof(AppState.SelectedKeyCode)
                or nameof(AppState.ActiveLayoutId)
                or nameof(AppState.AutoDetectKeyboardLayout)
                or nameof(AppState.ShowExternalKeyboardBanner)
                or nameof(AppState.ExternalKeyboardSummary)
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

        CardRoot.Background = tokens.CardBackground;
        CardRoot.BorderBrush = tokens.CardBorder;
        TitleText.Foreground = tokens.TextPrimary;
        SubtitleText.Foreground = tokens.TextSecondary;

        IconBadge.Background = accent.ToBrush(_state.IsDarkTheme ? (byte)46 : (byte)32);
        IconGlyph.Foreground = accent.ToBrush();

        // 配列按钮样式与文案
        var layout = _state.ActiveLayout;
        var prefix = _state.AutoDetectKeyboardLayout ? "自动 · " : "";
        LayoutPickerBtn.Content = $"{prefix}{layout.ShortName}";
        LayoutPickerBtn.Tag = tokens.PillBackground;
        LayoutPickerBtn.BorderBrush = tokens.SubtleBorder;
        LayoutPickerBtn.Foreground = tokens.TextPrimary;
        LayoutPickerBtn.ToolTip = $"{layout.Name}\n{_state.DetectionResult.Reason}";

        // 外接键盘提示条
        if (_state.ShowExternalKeyboardBanner)
        {
            ExternalKeyboardBanner.Visibility = Visibility.Visible;
            ExternalKeyboardBanner.Background = accent.ToBrush(_state.IsDarkTheme ? (byte)34 : (byte)22);
            ExternalKeyboardBanner.BorderBrush = accent.ToBrush(110);
            ExternalBannerText.Foreground = tokens.TextPrimary;
            ExternalBannerText.Text = $"检测到外接键盘（{_state.ExternalKeyboardSummary}），当前按本机识别显示「{layout.ShortName}」，你可随时切换为实际外接键盘配列。";
            QuickSelectLayoutBtn.Background = accent.ToBrush();
            QuickSelectLayoutBtn.Foreground = ThemePaletteHelper.FrozenBrush(255, 255, 255);
            DismissBannerBtn.Foreground = tokens.TextSecondary;
        }
        else
        {
            ExternalKeyboardBanner.Visibility = Visibility.Collapsed;
        }

        // 配色 & 色阶胶囊
        PalettePill.Background = tokens.PillBackground;
        PalettePill.BorderBrush = tokens.SubtleBorder;
        ScalePill.Background = tokens.PillBackground;
        ScalePill.BorderBrush = tokens.SubtleBorder;
        UpdatePaletteButtonsVisual();
        UpdateScaleButtonsVisual(tokens);

        // 键盘凹槽底座
        KeyboardDeck.Background = tokens.DeckBackground;
        KeyboardDeck.BorderBrush = tokens.DeckBorder;

        // 重建或刷新键帽
        if (_renderedLayoutId != layout.Id)
        {
            BuildKeyCapsForLayout(layout);
            _renderedLayoutId = layout.Id;
        }
        ArrangeKeyCaps(layout);
        UpdateKeyCapHeatVisuals(layout);
        UpdateInspectPill(tokens);
        UpdateFooterLegend(layout, tokens);
    }

    private void BuildPaletteButtons()
    {
        PaletteButtonsPanel.Children.Clear();
        foreach (var pal in Enum.GetValues<HeatmapPalette>())
        {
            var captured = pal;
            var btn = new WpfButton
            {
                Tag = captured,
                Cursor = WpfCursors.Hand,
                Margin = new Thickness(3, 0, 3, 0),
                BorderThickness = new Thickness(0),
                Background = System.Windows.Media.Brushes.Transparent,
                ToolTip = $"切换配色：{captured.DisplayName()}",
                Width = 16,
                Height = 16
            };
            btn.Click += (_, _) =>
            {
                if (_state is not null) _state.HeatmapPalette = captured;
            };
            PaletteButtonsPanel.Children.Add(btn);
        }
    }

    private void UpdatePaletteButtonsVisual()
    {
        if (_state is null) return;
        foreach (var child in PaletteButtonsPanel.Children)
        {
            if (child is not WpfButton btn || btn.Tag is not HeatmapPalette pal) continue;
            var isCurrent = _state.HeatmapPalette == pal;
            var dot = new Border
            {
                Width = isCurrent ? 15 : 13,
                Height = isCurrent ? 15 : 13,
                CornerRadius = new CornerRadius(8),
                Background = ThemePaletteHelper.PreviewGradient(pal),
                BorderBrush = isCurrent
                    ? ThemePaletteHelper.FrozenBrush(255, 255, 255)
                    : ThemePaletteHelper.FrozenBrush(80, 255, 255, 255),
                BorderThickness = new Thickness(isCurrent ? 2 : 0.8),
                HorizontalAlignment = System.Windows.HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            };
            btn.Content = dot;
        }
    }

    private void UpdateScaleButtonsVisual(ThemePaletteHelper.SurfaceTokens tokens)
    {
        if (_state is null) return;
        StyleSegmentButton(ScaleLogBtn, _state.HeatmapScaleMode == HeatmapScaleMode.Logarithmic, tokens);
        StyleSegmentButton(ScaleLinearBtn, _state.HeatmapScaleMode == HeatmapScaleMode.Linear, tokens);
    }

    private static void StyleSegmentButton(WpfButton btn, bool active, ThemePaletteHelper.SurfaceTokens tokens)
    {
        btn.Foreground = active ? tokens.TextPrimary : tokens.TextSecondary;
        btn.FontWeight = active ? FontWeights.SemiBold : FontWeights.Normal;
        btn.FontSize = 11.5;
        btn.Template = CreatePillButtonTemplate(active ? tokens.PillActiveBackground : System.Windows.Media.Brushes.Transparent);
    }

    private static ControlTemplate CreatePillButtonTemplate(System.Windows.Media.Brush bg)
    {
        var template = new ControlTemplate(typeof(WpfButton));
        var borderFactory = new FrameworkElementFactory(typeof(Border));
        borderFactory.SetValue(Border.BackgroundProperty, bg);
        borderFactory.SetValue(Border.CornerRadiusProperty, new CornerRadius(11));
        borderFactory.SetValue(Border.PaddingProperty, new Thickness(10, 3, 10, 3));
        var presenter = new FrameworkElementFactory(typeof(ContentPresenter));
        presenter.SetValue(HorizontalAlignmentProperty, System.Windows.HorizontalAlignment.Center);
        presenter.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
        borderFactory.AppendChild(presenter);
        template.VisualTree = borderFactory;
        return template;
    }

    private void BuildKeyCapsForLayout(KeyboardLayoutDefinition layout)
    {
        KeyCanvas.Children.Clear();
        _keyVisuals.Clear();

        foreach (var spec in layout.Keys)
        {
            var grid = new Grid();

            TextBlock? subText = null;
            var mainText = new TextBlock
            {
                Text = spec.Label,
                FontWeight = spec.IsCompact ? FontWeights.Medium : FontWeights.SemiBold,
                TextTrimming = TextTrimming.CharacterEllipsis
            };

            var countText = new TextBlock
            {
                FontFamily = new System.Windows.Media.FontFamily("Consolas"),
                FontWeight = FontWeights.SemiBold,
                FontSize = 8.5,
                Opacity = 0.88,
                Visibility = Visibility.Collapsed
            };

            if (spec.IsCompact)
            {
                mainText.FontSize = spec.Label.Length > 3 ? 8.5 : 9.5;
                mainText.HorizontalAlignment = System.Windows.HorizontalAlignment.Center;
                mainText.VerticalAlignment = VerticalAlignment.Center;
                grid.Children.Add(mainText);

                countText.FontSize = 7.5;
                countText.HorizontalAlignment = System.Windows.HorizontalAlignment.Right;
                countText.VerticalAlignment = VerticalAlignment.Bottom;
                countText.Margin = new Thickness(0, 0, 3, 1);
                grid.Children.Add(countText);
            }
            else if (spec.Alignment == KeyLabelAlignment.Center)
            {
                var stack = new StackPanel
                {
                    HorizontalAlignment = System.Windows.HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, -3, 0, 4)
                };
                if (!string.IsNullOrEmpty(spec.SubLabel))
                {
                    subText = new TextBlock
                    {
                        Text = spec.SubLabel,
                        FontSize = 8.5,
                        Opacity = 0.65,
                        HorizontalAlignment = System.Windows.HorizontalAlignment.Center
                    };
                    stack.Children.Add(subText);
                }
                mainText.FontSize = spec.Label.Length > 2 ? 10 : 12.5;
                mainText.HorizontalAlignment = System.Windows.HorizontalAlignment.Center;
                stack.Children.Add(mainText);
                grid.Children.Add(stack);

                countText.HorizontalAlignment = System.Windows.HorizontalAlignment.Center;
                countText.VerticalAlignment = VerticalAlignment.Bottom;
                countText.Margin = new Thickness(0, 0, 0, 3);
                grid.Children.Add(countText);
            }
            else
            {
                var isLeading = spec.Alignment == KeyLabelAlignment.BottomLeading;
                mainText.FontSize = spec.Label.Length == 1 ? 13 : 10;
                mainText.HorizontalAlignment = isLeading
                    ? System.Windows.HorizontalAlignment.Left
                    : System.Windows.HorizontalAlignment.Right;
                mainText.VerticalAlignment = VerticalAlignment.Bottom;
                mainText.Margin = new Thickness(6, 0, 6, 4);
                grid.Children.Add(mainText);

                countText.HorizontalAlignment = isLeading
                    ? System.Windows.HorizontalAlignment.Right
                    : System.Windows.HorizontalAlignment.Left;
                countText.VerticalAlignment = VerticalAlignment.Top;
                countText.Margin = new Thickness(6, 3.5, 6, 0);
                grid.Children.Add(countText);
            }

            var border = new Border
            {
                CornerRadius = new CornerRadius(spec.IsCompact ? 5.5 : 7.5),
                BorderThickness = new Thickness(0.9),
                Child = grid,
                Cursor = WpfCursors.Hand,
                Tag = spec.KeyCode
            };

            var capturedCode = spec.KeyCode;
            border.MouseEnter += (_, _) =>
            {
                _hoveredKeyCode = capturedCode;
                if (_state is not null)
                {
                    UpdateSingleKeyVisual(capturedCode);
                    UpdateInspectPill(ThemePaletteHelper.GetTokens(_state.IsDarkTheme));
                }
            };
            border.MouseLeave += (_, _) =>
            {
                if (_hoveredKeyCode == capturedCode)
                {
                    _hoveredKeyCode = null;
                    if (_state is not null)
                    {
                        UpdateSingleKeyVisual(capturedCode);
                        UpdateInspectPill(ThemePaletteHelper.GetTokens(_state.IsDarkTheme));
                    }
                }
            };
            border.MouseLeftButtonUp += (_, _) =>
            {
                if (_state is not null)
                {
                    _state.SelectedKeyCode = _state.SelectedKeyCode == capturedCode ? null : capturedCode;
                }
            };

            KeyCanvas.Children.Add(border);
            _keyVisuals[spec.KeyCode] = new KeyCapVisual(spec, border, subText, mainText, countText);
        }
    }

    private void ArrangeKeyCaps(KeyboardLayoutDefinition layout)
    {
        var availableW = KeyCanvas.ActualWidth;
        if (availableW < 200) availableW = 920;

        const double gap = 4.5;
        var unit = Math.Clamp(availableW / layout.TotalWidthUnits, 24, 56);
        var totalPixelW = unit * layout.TotalWidthUnits;
        var totalPixelH = unit * layout.TotalHeightUnits;

        // 限制最大高度保持页面紧凑美观
        const double maxDeckHeight = 330;
        if (totalPixelH > maxDeckHeight)
        {
            unit *= maxDeckHeight / totalPixelH;
            totalPixelW = unit * layout.TotalWidthUnits;
            totalPixelH = unit * layout.TotalHeightUnits;
        }

        KeyCanvas.Height = Math.Max(200, Math.Ceiling(totalPixelH));
        var offsetX = Math.Max(0, (availableW - totalPixelW) / 2.0);

        foreach (var visual in _keyVisuals.Values)
        {
            var s = visual.Spec;
            var left = offsetX + s.X * unit + gap / 2.0;
            var top = s.Y * unit + gap / 2.0;
            var width = Math.Max(14, s.Width * unit - gap);
            var height = Math.Max(12, s.Height * unit - gap);

            Canvas.SetLeft(visual.Container, left);
            Canvas.SetTop(visual.Container, top);
            visual.Container.Width = width;
            visual.Container.Height = height;

            // 自适应字体大小（104 键较窄时自动微调字号防截断）
            if (!s.IsCompact)
            {
                var scale = Math.Clamp(unit / 48.0, 0.72, 1.05);
                visual.MainLabelText.FontSize = (s.Label.Length > 2 ? 10.0 : 12.5) * scale;
                visual.CountText.FontSize = Math.Max(7.0, 8.2 * scale);
                if (visual.SubLabelText is not null)
                {
                    visual.SubLabelText.FontSize = Math.Max(7.0, 8.2 * scale);
                }
            }
        }
    }

    private void UpdateKeyCapHeatVisuals(KeyboardLayoutDefinition layout)
    {
        foreach (var spec in layout.Keys)
        {
            UpdateSingleKeyVisual(spec.KeyCode);
        }
    }

    private void UpdateSingleKeyVisual(string keyCode)
    {
        if (_state is null || !_keyVisuals.TryGetValue(keyCode, out var visual)) return;

        var summary = _state.DisplayedSummary;
        var count = EventKey.GetEffectiveCount(summary.KeyCounts, keyCode);
        var intensity = HeatmapPaletteExtensions.NormalizedIntensity(count, summary.MaxKeyCount, _state.HeatmapScaleMode);
        var isHovered = _hoveredKeyCode == keyCode;
        var isSelected = _state.SelectedKeyCode == keyCode;

        visual.Container.Background = ThemePaletteHelper.CreateKeyCapFill(_state.HeatmapPalette, intensity, _state.IsDarkTheme, isHovered);
        visual.Container.BorderBrush = ThemePaletteHelper.CreateKeyCapBorder(_state.HeatmapPalette, intensity, _state.IsDarkTheme, isHovered, isSelected);
        visual.Container.BorderThickness = new Thickness(isSelected ? 2.0 : isHovered ? 1.4 : 0.9);

        var labelBrush = ThemePaletteHelper.CreateKeyLabelBrush(_state.HeatmapPalette, intensity, _state.IsDarkTheme);
        visual.MainLabelText.Foreground = labelBrush;
        visual.CountText.Foreground = labelBrush;
        if (visual.SubLabelText is not null) visual.SubLabelText.Foreground = labelBrush;

        if (count > 0 && (!visual.Spec.IsCompact || visual.Container.Width >= 38))
        {
            visual.CountText.Text = ThemePaletteHelper.ShortCount(count);
            visual.CountText.Visibility = Visibility.Visible;
        }
        else
        {
            visual.CountText.Visibility = Visibility.Collapsed;
        }

        visual.Container.ToolTip = $"{EventKey.DisplayName(keyCode)}：{count:N0} 次";
    }

    private void UpdateInspectPill(ThemePaletteHelper.SurfaceTokens tokens)
    {
        if (_state is null) return;
        var activeKey = _hoveredKeyCode ?? _state.SelectedKeyCode;
        if (string.IsNullOrEmpty(activeKey))
        {
            InspectPill.Visibility = Visibility.Collapsed;
            return;
        }

        var summary = _state.DisplayedSummary;
        var count = EventKey.GetEffectiveCount(summary.KeyCounts, activeKey);
        var total = Math.Max(summary.TotalKeystrokes, 1);
        var percent = (double)count / total * 100.0;
        var intensity = HeatmapPaletteExtensions.NormalizedIntensity(count, summary.MaxKeyCount, _state.HeatmapScaleMode);
        var accent = _state.HeatmapPalette.AccentColor();

        InspectPill.Visibility = Visibility.Visible;
        InspectPill.Background = intensity > 0
            ? accent.ToBrush(_state.IsDarkTheme ? (byte)36 : (byte)24)
            : tokens.PillBackground;
        InspectPill.BorderBrush = intensity > 0 ? accent.ToBrush(110) : tokens.SubtleBorder;

        InspectDot.Fill = intensity > 0
            ? _state.HeatmapPalette.HeatColor(intensity).ToBrush()
            : tokens.TextMuted;
        InspectNameText.Text = EventKey.DisplayName(activeKey);
        InspectNameText.Foreground = tokens.TextPrimary;
        InspectCountText.Text = $"{count:N0} 次";
        InspectCountText.Foreground = intensity > 0 ? accent.ToBrush() : tokens.TextSecondary;
        InspectPercentText.Text = $"{percent:0.0}%";
        InspectPercentText.Foreground = tokens.TextSecondary;
        ClearSelectedKeyBtn.Foreground = tokens.TextSecondary;
        ClearSelectedKeyBtn.Visibility = _state.SelectedKeyCode == activeKey ? Visibility.Visible : Visibility.Collapsed;
    }

    private void UpdateFooterLegend(KeyboardLayoutDefinition layout, ThemePaletteHelper.SurfaceTokens tokens)
    {
        if (_state is null) return;
        var palette = _state.HeatmapPalette;
        var summary = _state.DisplayedSummary;

        LegendLabel.Foreground = tokens.TextSecondary;
        LegendMin.Foreground = tokens.TextSecondary;
        LegendMax.Foreground = tokens.TextSecondary;
        LegendMax.Text = summary.MaxKeyCount > 0 ? $"{summary.MaxKeyCount:N0} 次" : "峰值";

        var baseColor = _state.IsDarkTheme ? MediaColor.FromRgb(46, 52, 66) : MediaColor.FromRgb(220, 226, 236);
        var lg = new LinearGradientBrush { StartPoint = new MediaPoint(0, 0), EndPoint = new MediaPoint(1, 0) };
        lg.GradientStops.Add(new GradientStop(baseColor, 0.0));
        lg.GradientStops.Add(new GradientStop(palette.HeatColor(0.08).ToMediaColor(), 0.22));
        lg.GradientStops.Add(new GradientStop(palette.HeatColor(0.38).ToMediaColor(), 0.50));
        lg.GradientStops.Add(new GradientStop(palette.HeatColor(0.70).ToMediaColor(), 0.78));
        lg.GradientStops.Add(new GradientStop(palette.HeatColor(1.00).ToMediaColor(), 1.0));
        lg.Freeze();
        LegendGradientBar.Background = lg;

        var triggeredInLayout = layout.Keys.Count(k => EventKey.GetEffectiveCount(summary.KeyCounts, k.KeyCode) > 0);
        LegendSparkle.Foreground = palette.AccentColor().ToBrush();
        TriggeredStatsText.Foreground = tokens.TextSecondary;
        TriggeredStatsText.Text = $"已点亮 {triggeredInLayout} / {layout.KeyCount} 键  ·  {layout.ShortName}  ·  {palette.DisplayName()}";
    }

    private void KeyCanvas_SizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (_state is not null)
        {
            ArrangeKeyCaps(_state.ActiveLayout);
        }
    }

    private void LayoutPickerBtn_Click(object sender, RoutedEventArgs e)
    {
        if (_state is null) return;

        var menu = new ContextMenu();

        // 自动识别项
        var detectedDef = KeyboardLayoutCatalog.Get(_state.DetectionResult.RecommendedLayout);
        var autoItem = new MenuItem
        {
            Header = $"✨ 自动识别本机型号（{detectedDef.ShortName}）",
            IsCheckable = true,
            IsChecked = _state.AutoDetectKeyboardLayout,
            ToolTip = _state.DetectionResult.Reason
        };
        autoItem.Click += (_, _) => _state.EnableAutoDetectLayout();
        menu.Items.Add(autoItem);
        menu.Items.Add(new Separator());

        // 全部 6 套主流配列
        foreach (var def in KeyboardLayoutCatalog.All)
        {
            var capturedId = def.Id;
            var item = new MenuItem
            {
                Header = $"{def.Name}（{def.KeyCount} 键）",
                IsCheckable = true,
                IsChecked = !_state.AutoDetectKeyboardLayout && _state.ActiveLayoutId == capturedId,
                ToolTip = def.Description
            };
            item.Click += (_, _) => _state.SelectManualLayout(capturedId);
            menu.Items.Add(item);
        }

        menu.PlacementTarget = LayoutPickerBtn;
        menu.Placement = System.Windows.Controls.Primitives.PlacementMode.Bottom;
        menu.IsOpen = true;
    }

    private void ScaleLogBtn_Click(object sender, RoutedEventArgs e)
    {
        if (_state is not null) _state.HeatmapScaleMode = HeatmapScaleMode.Logarithmic;
    }

    private void ScaleLinearBtn_Click(object sender, RoutedEventArgs e)
    {
        if (_state is not null) _state.HeatmapScaleMode = HeatmapScaleMode.Linear;
    }

    private void ClearSelectedKeyBtn_Click(object sender, RoutedEventArgs e)
    {
        if (_state is not null) _state.SelectedKeyCode = null;
    }

    private void DismissBannerBtn_Click(object sender, RoutedEventArgs e)
    {
        _state?.DismissExternalKeyboardBanner();
    }
}
