using System.Windows;
using Clikey.App.Native;
using Clikey.App.Services;
using Clikey.App.Views;
using Forms = System.Windows.Forms;
using WpfApplication = System.Windows.Application;

namespace Clikey.App;

public partial class App : WpfApplication
{
    private const string SingleInstanceMutexName = "Clikey_Windows_SingleInstance_Mutex";
    private const string ActivateEventName = "Clikey_Windows_Activate_Event";

    private Mutex? _singleInstanceMutex;
    private EventWaitHandle? _activateSignal;
    private CancellationTokenSource? _signalCts;

    private AppState? _appState;
    private MainWindow? _mainWindow;
    private TrayPopoverWindow? _trayPopover;
    private Forms.NotifyIcon? _trayIcon;
    private System.Drawing.Icon? _activeIcon;
    private System.Drawing.Icon? _pausedIcon;
    private Forms.ToolStripMenuItem? _pauseMenuItem;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        // 单实例互斥：若已有实例在后台运行，直接唤醒主窗口并退出新进程
        _singleInstanceMutex = new Mutex(initiallyOwned: true, SingleInstanceMutexName, out var createdNew);
        if (!createdNew)
        {
            try
            {
                using var existingEvent = EventWaitHandle.OpenExisting(ActivateEventName);
                existingEvent.Set();
            }
            catch
            {
                // 忽略
            }
            Shutdown(0);
            return;
        }

        StartSingleInstanceListener();

        _appState = new AppState(Dispatcher);
        _appState.RequestRestartForUpdate += () => Dispatcher.BeginInvoke(ExitApplication);
        _mainWindow = new MainWindow(_appState);
        _trayPopover = new TrayPopoverWindow(_appState, ShowMainWindow, ExitApplication);

        SetupTrayIcon();

        _appState.PropertyChanged += (_, args) =>
        {
            if (args.PropertyName is nameof(AppState.TodaySummary) or nameof(AppState.IsPaused))
            {
                Dispatcher.BeginInvoke(UpdateTrayState);
            }
        };

        var startMinimized = e.Args.Any(a => a.Equals("--minimized", StringComparison.OrdinalIgnoreCase));
        if (!startMinimized)
        {
            ShowMainWindow();
        }
    }

    private void StartSingleInstanceListener()
    {
        _activateSignal = new EventWaitHandle(false, EventResetMode.AutoReset, ActivateEventName);
        _signalCts = new CancellationTokenSource();
        var token = _signalCts.Token;

        Task.Run(() =>
        {
            while (!token.IsCancellationRequested)
            {
                if (_activateSignal.WaitOne(500))
                {
                    Dispatcher.BeginInvoke(ShowMainWindow);
                }
            }
        }, token);
    }

    private void SetupTrayIcon()
    {
        _activeIcon = AppIconGenerator.CreateTrayIcon(isPaused: false);
        _pausedIcon = AppIconGenerator.CreateTrayIcon(isPaused: true);

        var menu = new Forms.ContextMenuStrip();
        var openItem = new Forms.ToolStripMenuItem("打开热力图与统计面板", null, (_, _) => ShowMainWindow());
        _pauseMenuItem = new Forms.ToolStripMenuItem("暂停统计", null, (_, _) => _appState?.TogglePause());
        var saveItem = new Forms.ToolStripMenuItem("立即保存数据", null, async (_, _) =>
        {
            if (_appState is not null) await _appState.FlushNowAsync();
        });
        var updateItem = new Forms.ToolStripMenuItem("检查更新...", null, async (_, _) =>
        {
            ShowMainWindow();
            if (_appState is not null) await _appState.CheckForUpdatesAsync(manual: true);
        });
        var exitItem = new Forms.ToolStripMenuItem("退出 Clikey", null, (_, _) => ExitApplication());

        menu.Items.Add(openItem);
        menu.Items.Add(_pauseMenuItem);
        menu.Items.Add(saveItem);
        menu.Items.Add(updateItem);
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add(exitItem);

        _trayIcon = new Forms.NotifyIcon
        {
            Icon = _activeIcon,
            Text = "Clikey · 实时键鼠统计",
            Visible = true,
            ContextMenuStrip = menu
        };

        _trayIcon.MouseClick += (_, args) =>
        {
            if (args.Button == Forms.MouseButtons.Left)
            {
                ToggleTrayPopover();
            }
        };

        _trayIcon.MouseDoubleClick += (_, args) =>
        {
            if (args.Button == Forms.MouseButtons.Left)
            {
                _trayPopover?.Hide();
                ShowMainWindow();
            }
        };

        UpdateTrayState();
    }

    private void UpdateTrayState()
    {
        if (_trayIcon is null || _appState is null) return;

        var keys = _appState.TodaySummary.TotalKeystrokes;
        var clicks = _appState.TodaySummary.TotalMouseClicks;
        var status = _appState.IsPaused ? "已暂停" : "运行中";
        var tooltip = $"Clikey ({status})\n今日敲击 {keys:N0} · 点击 {clicks:N0}";
        _trayIcon.Text = tooltip.Length > 63 ? tooltip[..63] : tooltip;
        _trayIcon.Icon = _appState.IsPaused ? _pausedIcon : _activeIcon;

        if (_pauseMenuItem is not null)
        {
            _pauseMenuItem.Text = _appState.IsPaused ? "恢复统计" : "暂停统计";
        }
    }

    private void ToggleTrayPopover()
    {
        if (_trayPopover is null) return;
        if (_trayPopover.IsVisible)
        {
            _trayPopover.Hide();
        }
        else
        {
            _trayPopover.ShowNearTray();
        }
    }

    private void ShowMainWindow()
    {
        if (_mainWindow is null) return;
        if (!_mainWindow.IsVisible)
        {
            _mainWindow.Show();
        }
        if (_mainWindow.WindowState == WindowState.Minimized)
        {
            _mainWindow.WindowState = WindowState.Normal;
        }
        _mainWindow.Activate();
        _mainWindow.Topmost = true;
        _mainWindow.Topmost = false;
        _mainWindow.Focus();
    }

    private void ExitApplication()
    {
        _signalCts?.Cancel();
        _trayPopover?.Close();
        _mainWindow?.ForceClose();

        if (_trayIcon is not null)
        {
            _trayIcon.Visible = false;
            _trayIcon.Dispose();
            _trayIcon = null;
        }

        _activeIcon?.Dispose();
        _pausedIcon?.Dispose();
        _appState?.Dispose();
        _activateSignal?.Dispose();
        _singleInstanceMutex?.Dispose();

        Shutdown(0);
    }

    protected override void OnExit(ExitEventArgs e)
    {
        _appState?.FlushSynchronouslyForTermination();
        base.OnExit(e);
    }
}
