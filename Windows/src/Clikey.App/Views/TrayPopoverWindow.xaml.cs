using System.Windows;
using System.Windows.Controls;
using Clikey.App.Services;
using Clikey.App.Theme;
using Clikey.Core.Models;
using WpfButton = System.Windows.Controls.Button;

namespace Clikey.App.Views;

public partial class TrayPopoverWindow : Window
{
    private readonly AppState _state;
    private readonly Action _openDashboard;
    private readonly Action _exitApp;

    public TrayPopoverWindow(AppState state, Action openDashboard, Action exitApp)
    {
        _state = state;
        _openDashboard = openDashboard;
        _exitApp = exitApp;

        InitializeComponent();

        Deactivated += (_, _) => Hide();
        _state.PropertyChanged += (_, e) =>
        {
            if (IsVisible && e.PropertyName is nameof(AppState.TodaySummary)
                or nameof(AppState.IsPaused)
                or nameof(AppState.HeatmapPalette)
                or nameof(AppState.IsDarkTheme))
            {
                Dispatcher.BeginInvoke(RefreshContent);
            }
        };
    }

    public void ShowNearTray()
    {
        RefreshContent();
        UpdateLayout();

        var workArea = SystemParameters.WorkArea;
        Left = workArea.Right - Width - 10;
        Top = workArea.Bottom - ActualHeight - 10;
        if (ActualHeight < 50)
        {
            Top = workArea.Bottom - 340;
        }

        Show();
        Activate();

        // 首次 Show 后根据真实高度微调贴边位置
        Dispatcher.BeginInvoke(() =>
        {
            var wa = SystemParameters.WorkArea;
            Left = wa.Right - ActualWidth - 10;
            Top = wa.Bottom - ActualHeight - 10;
        });
    }

    private void RefreshContent()
    {
        var tokens = ThemePaletteHelper.GetTokens(_state.IsDarkTheme);
        var palette = _state.HeatmapPalette;
        var accent = palette.AccentColor();
        var secondary = palette.SecondaryColor();
        var indigo = new RgbColor(0.39, 0.40, 0.95);
        var today = _state.TodaySummary;

        CardBorder.Background = tokens.CardBackground;
        CardBorder.BorderBrush = tokens.CardBorder;
        AppTitleText.Foreground = tokens.TextPrimary;
        StatusText.Foreground = tokens.TextSecondary;
        StatusText.Text = _state.IsPaused ? "已暂停" : "运行中";
        StatusDot.Fill = _state.IsPaused
            ? ThemePaletteHelper.FrozenBrush(245, 158, 11)
            : ThemePaletteHelper.FrozenBrush(34, 197, 94);

        StylePillButton(PauseBtn, _state.IsPaused ? "▶ 恢复" : "⏸ 暂停", tokens.PillBackground, tokens.TextPrimary, 11.5, new Thickness(10, 4, 10, 4));
        TodayHeaderText.Foreground = tokens.TextSecondary;

        StyleMiniMetric(MiniCard1, Mini1Label, Mini1Value, today.TotalKeystrokes.ToString("N0"), accent, tokens);
        StyleMiniMetric(MiniCard2, Mini2Label, Mini2Value, today.TotalMouseClicks.ToString("N0"), secondary, tokens);
        StyleMiniMetric(MiniCard3, Mini3Label, Mini3Value, today.MouseScrolls.ToString("N0"), indigo, tokens);

        var top5 = today.TopKeys(5);
        Top5ListPanel.Children.Clear();
        if (top5.Count > 0)
        {
            Top5Box.Visibility = Visibility.Visible;
            Top5Box.Background = tokens.SubtleSurface;
            Top5Box.BorderBrush = tokens.SubtleBorder;
            Top5HeaderText.Foreground = tokens.TextSecondary;

            foreach (var item in top5)
            {
                var row = new Grid { Margin = new Thickness(0, 2, 0, 2) };
                row.Children.Add(new TextBlock
                {
                    Text = item.DisplayName,
                    FontSize = 11.5,
                    FontWeight = FontWeights.Medium,
                    Foreground = tokens.TextPrimary
                });
                row.Children.Add(new TextBlock
                {
                    Text = $"{item.Count:N0} 次",
                    FontSize = 11.5,
                    FontFamily = new System.Windows.Media.FontFamily("Consolas, Microsoft YaHei UI"),
                    Foreground = tokens.TextSecondary,
                    HorizontalAlignment = System.Windows.HorizontalAlignment.Right
                });
                Top5ListPanel.Children.Add(row);
            }
        }
        else
        {
            Top5Box.Visibility = Visibility.Collapsed;
        }

        StylePillButton(OpenDashboardBtn, "打开热力图与统计面板", accent.ToBrush(), ThemePaletteHelper.FrozenBrush(255, 255, 255), 12.5, new Thickness(12, 8, 12, 8), bold: true);
        StylePillButton(SaveNowBtn, "立即保存", tokens.PillBackground, tokens.TextPrimary, 11.5, new Thickness(10, 6, 10, 6));
        StylePillButton(ExitBtn, "退出", tokens.PillBackground, tokens.TextPrimary, 11.5, new Thickness(10, 6, 10, 6));
    }

    private void StyleMiniMetric(Border card, TextBlock lbl, TextBlock val, string valueText, RgbColor tint, ThemePaletteHelper.SurfaceTokens tokens)
    {
        card.Background = tint.ToBrush(_state.IsDarkTheme ? (byte)36 : (byte)24);
        card.BorderBrush = tint.ToBrush(75);
        lbl.Foreground = tokens.TextSecondary;
        val.Text = valueText;
        val.Foreground = tint.ToBrush();
    }

    private static void StylePillButton(WpfButton btn, string text, System.Windows.Media.Brush bg, System.Windows.Media.Brush fg, double fontSize, Thickness padding, bool bold = false)
    {
        btn.Content = text;
        btn.Foreground = fg;
        btn.FontSize = fontSize;
        btn.FontWeight = bold ? FontWeights.SemiBold : FontWeights.Medium;

        var template = new ControlTemplate(typeof(WpfButton));
        var bd = new FrameworkElementFactory(typeof(Border));
        bd.SetValue(Border.BackgroundProperty, bg);
        bd.SetValue(Border.CornerRadiusProperty, new CornerRadius(10));
        bd.SetValue(Border.PaddingProperty, padding);
        var cp = new FrameworkElementFactory(typeof(ContentPresenter));
        cp.SetValue(HorizontalAlignmentProperty, System.Windows.HorizontalAlignment.Center);
        cp.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
        bd.AppendChild(cp);
        template.VisualTree = bd;
        btn.Template = template;
    }

    private void PauseBtn_Click(object sender, RoutedEventArgs e) => _state.TogglePause();

    private void OpenDashboardBtn_Click(object sender, RoutedEventArgs e)
    {
        Hide();
        _openDashboard();
    }

    private async void SaveNowBtn_Click(object sender, RoutedEventArgs e)
    {
        await _state.FlushNowAsync();
        Hide();
    }

    private void ExitBtn_Click(object sender, RoutedEventArgs e)
    {
        Hide();
        _exitApp();
    }
}
