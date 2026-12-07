using System.Drawing;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using WpfApplication = System.Windows.Application;

namespace Clikey.App.Native;

/// <summary>
/// 加载嵌入的 Clikey 品牌高清图标资源（支持单文件发布模式下的窗口、托盘与顶栏品牌徽标）
/// </summary>
internal static class AppIconGenerator
{
    public static Icon CreateTrayIcon(bool isPaused = false, int size = 32)
    {
        var uri = new Uri(
            isPaused
                ? "pack://application:,,,/Assets/ClikeyPaused.ico"
                : "pack://application:,,,/Assets/Clikey.ico",
            UriKind.Absolute);

        var streamInfo = WpfApplication.GetResourceStream(uri);
        if (streamInfo?.Stream is not null)
        {
            using var s = streamInfo.Stream;
            return new Icon(s, new System.Drawing.Size(size, size));
        }

        return SystemIcons.Application;
    }

    public static ImageSource CreateWindowIcon()
    {
        var uri = new Uri("pack://application:,,,/Assets/Clikey.png", UriKind.Absolute);
        var bmp = new BitmapImage();
        bmp.BeginInit();
        bmp.UriSource = uri;
        bmp.CacheOption = BitmapCacheOption.OnLoad;
        bmp.EndInit();
        bmp.Freeze();
        return bmp;
    }
}
