using System.Windows;
using System.Windows.Media;
using Clikey.Core.Models;
using MediaColor = System.Windows.Media.Color;
using MediaBrush = System.Windows.Media.Brush;
using MediaPoint = System.Windows.Point;

namespace Clikey.App.Theme;

/// <summary>
/// 统一管理 Windows 版清爽 Fluent 深/浅色表面层级与三套热力配色画刷
/// </summary>
public static class ThemePaletteHelper
{
    public static MediaColor ToMediaColor(this RgbColor c, byte alpha = 255) =>
        MediaColor.FromArgb(alpha, c.RByte, c.GByte, c.BByte);

    public static SolidColorBrush ToBrush(this RgbColor c, byte alpha = 255)
    {
        var brush = new SolidColorBrush(c.ToMediaColor(alpha));
        brush.Freeze();
        return brush;
    }

    public static SolidColorBrush FrozenBrush(byte a, byte r, byte g, byte b)
    {
        var brush = new SolidColorBrush(MediaColor.FromArgb(a, r, g, b));
        brush.Freeze();
        return brush;
    }

    public static SolidColorBrush FrozenBrush(byte r, byte g, byte b) => FrozenBrush(255, r, g, b);

    public static LinearGradientBrush PreviewGradient(HeatmapPalette palette)
    {
        var stops = palette.PreviewColors();
        var brush = new LinearGradientBrush
        {
            StartPoint = new MediaPoint(0, 0),
            EndPoint = new MediaPoint(1, 1)
        };
        for (var i = 0; i < stops.Length; i++)
        {
            var offset = stops.Length == 1 ? 0 : (double)i / (stops.Length - 1);
            brush.GradientStops.Add(new GradientStop(stops[i].ToMediaColor(), offset));
        }
        brush.Freeze();
        return brush;
    }

    public sealed record SurfaceTokens(
        MediaBrush WindowBackground,
        MediaBrush CardBackground,
        MediaBrush CardBorder,
        MediaBrush SubtleSurface,
        MediaBrush SubtleBorder,
        MediaBrush PillBackground,
        MediaBrush PillActiveBackground,
        MediaBrush DeckBackground,
        MediaBrush DeckBorder,
        MediaBrush TextPrimary,
        MediaBrush TextSecondary,
        MediaBrush TextMuted,
        MediaBrush TrackBackground,
        MediaBrush GridLine,
        MediaBrush BannerSurface);

    public static SurfaceTokens GetTokens(bool isDark)
    {
        if (isDark)
        {
            return new SurfaceTokens(
                WindowBackground: FrozenBrush(15, 18, 24),          // #0F1218 舒适炭黑底
                CardBackground: FrozenBrush(23, 27, 36),            // #171B24 层次卡片
                CardBorder: FrozenBrush(42, 49, 64),                // #2A3140 细腻描边
                SubtleSurface: FrozenBrush(30, 35, 46),             // #1E232E 内嵌子区块
                SubtleBorder: FrozenBrush(48, 56, 72),              // #303848
                PillBackground: FrozenBrush(26, 31, 42),            // #1A1F2A 胶囊底
                PillActiveBackground: FrozenBrush(46, 54, 70),      // #2E3646 选中滑块
                DeckBackground: FrozenBrush(14, 17, 23),            // #0E1117 键盘凹槽
                DeckBorder: FrozenBrush(38, 45, 60),                // #262D3C
                TextPrimary: FrozenBrush(241, 245, 249),            // #F1F5F9
                TextSecondary: FrozenBrush(156, 166, 184),          // #9CA6B8
                TextMuted: FrozenBrush(110, 120, 140),              // #6E788C
                TrackBackground: FrozenBrush(38, 45, 58),           // #262D3A 进度条底槽
                GridLine: FrozenBrush(38, 255, 255, 255),
                BannerSurface: FrozenBrush(28, 34, 46));
        }

        return new SurfaceTokens(
            WindowBackground: FrozenBrush(243, 245, 249),           // #F3F5F9 柔和云灰底
            CardBackground: FrozenBrush(255, 255, 255),             // #FFFFFF 净白卡片
            CardBorder: FrozenBrush(225, 231, 240),                 // #E1E7F0 清晰细边
            SubtleSurface: FrozenBrush(246, 248, 252),              // #F6F8FC 内嵌子区块
            SubtleBorder: FrozenBrush(226, 232, 242),               // #E2E8F2
            PillBackground: FrozenBrush(234, 238, 245),             // #EAEEF5 胶囊底
            PillActiveBackground: FrozenBrush(255, 255, 255),       // #FFFFFF 选中滑块
            DeckBackground: FrozenBrush(232, 236, 243),             // #E8ECF3 金属浅灰凹槽
            DeckBorder: FrozenBrush(210, 217, 228),                 // #D2D9E4
            TextPrimary: FrozenBrush(22, 28, 38),                   // #161C26
            TextSecondary: FrozenBrush(96, 108, 128),               // #606C80
            TextMuted: FrozenBrush(142, 152, 170),                  // #8E98AA
            TrackBackground: FrozenBrush(232, 237, 245),            // #E8EDF5
            GridLine: FrozenBrush(26, 20, 30, 50),
            BannerSurface: FrozenBrush(255, 255, 255));
    }

    public static string ShortCount(int count)
    {
        if (count >= 1_000_000) return $"{count / 1_000_000.0:0.0}M";
        if (count >= 10_000) return $"{count / 1_000.0:0}k";
        if (count >= 1_000) return $"{count / 1_000.0:0.0}k";
        return count.ToString();
    }

    public static MediaBrush CreateKeyCapFill(HeatmapPalette palette, double intensity, bool isDark, bool isHovered)
    {
        var hoverBoost = isHovered ? 0.08 : 0.0;
        if (intensity <= 0.001)
        {
            if (isDark)
            {
                var top = (byte)Math.Clamp(Math.Round((0.23 + hoverBoost) * 255), 0, 255);
                var bot = (byte)Math.Clamp(Math.Round((0.16 + hoverBoost * 0.6) * 255), 0, 255);
                var g = new LinearGradientBrush(
                    MediaColor.FromRgb(top, (byte)(top + 4), (byte)Math.Min(255, top + 12)),
                    MediaColor.FromRgb(bot, (byte)(bot + 3), (byte)Math.Min(255, bot + 10)),
                    new MediaPoint(0, 0), new MediaPoint(0, 1));
                g.Freeze();
                return g;
            }
            else
            {
                var top = isHovered ? MediaColor.FromRgb(255, 255, 255) : MediaColor.FromRgb(252, 253, 255);
                var bot = isHovered ? MediaColor.FromRgb(240, 243, 248) : MediaColor.FromRgb(233, 237, 244);
                var g = new LinearGradientBrush(top, bot, new MediaPoint(0, 0), new MediaPoint(0, 1));
                g.Freeze();
                return g;
            }
        }

        var c = palette.HeatColor(intensity);
        var topColor = MediaColor.FromRgb(
            (byte)Math.Clamp(Math.Round((c.R * 1.16 + 0.07 + hoverBoost) * 255), 0, 255),
            (byte)Math.Clamp(Math.Round((c.G * 1.16 + 0.07 + hoverBoost) * 255), 0, 255),
            (byte)Math.Clamp(Math.Round((c.B * 1.16 + 0.07 + hoverBoost) * 255), 0, 255));
        var botColor = MediaColor.FromRgb(
            (byte)Math.Clamp(Math.Round((c.R * 0.82 + hoverBoost * 0.5) * 255), 0, 255),
            (byte)Math.Clamp(Math.Round((c.G * 0.82 + hoverBoost * 0.5) * 255), 0, 255),
            (byte)Math.Clamp(Math.Round((c.B * 0.82 + hoverBoost * 0.5) * 255), 0, 255));
        var heatBrush = new LinearGradientBrush(topColor, botColor, new MediaPoint(0, 0), new MediaPoint(0, 1));
        heatBrush.Freeze();
        return heatBrush;
    }

    public static MediaBrush CreateKeyCapBorder(HeatmapPalette palette, double intensity, bool isDark, bool isHovered, bool isSelected)
    {
        if (isSelected)
        {
            var g = new LinearGradientBrush(
                MediaColor.FromRgb(255, 255, 255),
                palette.AccentColor().ToMediaColor(),
                new MediaPoint(0, 0), new MediaPoint(1, 1));
            g.Freeze();
            return g;
        }
        if (isHovered)
        {
            return isDark ? FrozenBrush(230, 255, 255, 255) : palette.AccentColor().ToBrush(210);
        }
        if (intensity > 0.001)
        {
            return FrozenBrush(isDark ? (byte)110 : (byte)130, 255, 255, 255);
        }
        return isDark ? FrozenBrush(46, 54, 70) : FrozenBrush(204, 212, 224);
    }

    public static MediaBrush CreateKeyLabelBrush(HeatmapPalette palette, double intensity, bool isDark)
    {
        if (intensity <= 0.001)
        {
            return isDark ? FrozenBrush(220, 228, 240) : FrozenBrush(42, 50, 66);
        }

        var lum = palette.HeatColor(intensity).PerceivedLuminance;
        return lum > 0.60
            ? FrozenBrush(225, 18, 22, 28)
            : FrozenBrush(248, 255, 255, 255);
    }
}
