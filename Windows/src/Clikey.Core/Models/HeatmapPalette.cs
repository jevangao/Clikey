namespace Clikey.Core.Models;

/// <summary>
/// 归一化 RGB 颜色分量 [0, 1]
/// </summary>
public readonly record struct RgbColor(double R, double G, double B)
{
    public byte RByte => (byte)Math.Clamp(Math.Round(R * 255.0), 0, 255);
    public byte GByte => (byte)Math.Clamp(Math.Round(G * 255.0), 0, 255);
    public byte BByte => (byte)Math.Clamp(Math.Round(B * 255.0), 0, 255);

    /// <summary>
    /// ITU-R BT.709 感知亮度，用于自动选择高对比度文字颜色
    /// </summary>
    public double PerceivedLuminance => 0.2126 * R + 0.7152 * G + 0.0722 * B;
}

/// <summary>
/// 热力图配色主题（与 macOS 版三套色板 RGB 完全一致）
/// </summary>
public enum HeatmapPalette
{
    Ember,
    Aurora,
    Frost
}

public static class HeatmapPaletteExtensions
{
    public static string DisplayName(this HeatmapPalette palette) => palette switch
    {
        HeatmapPalette.Ember => "熔岩琥珀",
        HeatmapPalette.Aurora => "极光液态",
        HeatmapPalette.Frost => "冰晶晴空",
        _ => "熔岩琥珀"
    };

    public static RgbColor AccentColor(this HeatmapPalette palette) => palette switch
    {
        HeatmapPalette.Ember => new(1.00, 0.45, 0.18),
        HeatmapPalette.Aurora => new(0.18, 0.85, 0.72),
        HeatmapPalette.Frost => new(0.24, 0.62, 1.00),
        _ => new(1.00, 0.45, 0.18)
    };

    public static RgbColor SecondaryColor(this HeatmapPalette palette) => palette switch
    {
        HeatmapPalette.Ember => new(0.16, 0.78, 0.72),
        HeatmapPalette.Aurora => new(0.66, 0.42, 1.00),
        HeatmapPalette.Frost => new(0.34, 0.84, 0.88),
        _ => new(0.16, 0.78, 0.72)
    };

    public static RgbColor[] PreviewColors(this HeatmapPalette palette) => palette switch
    {
        HeatmapPalette.Ember =>
        [
            new(0.26, 0.76, 0.86),
            new(0.98, 0.76, 0.24),
            new(0.96, 0.26, 0.28)
        ],
        HeatmapPalette.Aurora =>
        [
            new(0.20, 0.56, 0.96),
            new(0.14, 0.86, 0.68),
            new(0.82, 0.34, 0.96)
        ],
        HeatmapPalette.Frost =>
        [
            new(0.46, 0.84, 0.98),
            new(0.22, 0.54, 0.98),
            new(0.44, 0.26, 0.94)
        ],
        _ => [new(0.26, 0.76, 0.86), new(0.98, 0.76, 0.24), new(0.96, 0.26, 0.28)]
    };

    public static RgbColor HeatColor(this HeatmapPalette palette, double intensity)
    {
        (double Stop, double R, double G, double B)[] stops = palette switch
        {
            HeatmapPalette.Ember =>
            [
                (0.00, 0.22, 0.74, 0.84),
                (0.32, 0.98, 0.77, 0.25),
                (0.68, 0.99, 0.44, 0.16),
                (1.00, 0.93, 0.19, 0.27)
            ],
            HeatmapPalette.Aurora =>
            [
                (0.00, 0.18, 0.46, 0.92),
                (0.35, 0.12, 0.82, 0.74),
                (0.70, 0.46, 0.40, 0.98),
                (1.00, 0.94, 0.28, 0.68)
            ],
            HeatmapPalette.Frost =>
            [
                (0.00, 0.38, 0.84, 0.96),
                (0.38, 0.22, 0.62, 0.99),
                (0.72, 0.32, 0.38, 0.98),
                (1.00, 0.56, 0.24, 0.96)
            ],
            _ =>
            [
                (0.00, 0.22, 0.74, 0.84),
                (1.00, 0.93, 0.19, 0.27)
            ]
        };

        var t = Math.Clamp(intensity, 0.0, 1.0);
        for (var i = 0; i < stops.Length - 1; i++)
        {
            var a = stops[i];
            var b = stops[i + 1];
            if (t >= a.Stop && t <= b.Stop)
            {
                var local = (t - a.Stop) / Math.Max(0.0001, b.Stop - a.Stop);
                return new RgbColor(
                    a.R + (b.R - a.R) * local,
                    a.G + (b.G - a.G) * local,
                    a.B + (b.B - a.B) * local);
            }
        }

        var last = stops[^1];
        return new RgbColor(last.R, last.G, last.B);
    }

    public static double NormalizedIntensity(int count, int maxKeyCount, HeatmapScaleMode scaleMode)
    {
        if (count <= 0 || maxKeyCount <= 0) return 0.0;
        return scaleMode switch
        {
            HeatmapScaleMode.Logarithmic =>
                Math.Clamp(Math.Log(1.0 + count) / Math.Log(1.0 + maxKeyCount), 0.08, 1.0),
            HeatmapScaleMode.Linear =>
                Math.Clamp((double)count / maxKeyCount, 0.08, 1.0),
            _ => 0.0
        };
    }
}
