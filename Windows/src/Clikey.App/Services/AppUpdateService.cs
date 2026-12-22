using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using Clikey.Core.Services;

namespace Clikey.App.Services;

public enum UpdateStage
{
    Idle,
    Checking,
    UpToDate,
    Available,
    Downloading,
    Verifying,
    Installing,
    ManualInstallRequired,
    Failed
}

public sealed record AppUpdateState(
    UpdateStage Stage,
    AppReleaseInfo? Release = null,
    double DownloadProgress = 0,
    string? Message = null,
    DateTime? CheckedAt = null)
{
    public bool IsBusy => Stage is UpdateStage.Checking
        or UpdateStage.Downloading
        or UpdateStage.Verifying
        or UpdateStage.Installing;
}

public sealed record UpdateInstallOutcome(
    bool WillRestartNow,
    string? DownloadedFilePath = null,
    string? ManualReason = null);

/// <summary>
/// Windows 原生自动更新服务：仅查询 GitHub Releases 公开元数据、下载并校验 SHA-256、原地替换单文件 EXE 并重启
/// </summary>
public sealed class AppUpdateService
{
    private static readonly HttpClient SharedHttpClient = CreateHttpClient();

    public string CurrentVersionString { get; }
    public SemanticVersion CurrentVersion { get; }

    public AppUpdateService()
    {
        var raw = ReadAssemblyVersion();
        CurrentVersionString = raw;
        CurrentVersion = SemanticVersion.TryParse(raw, out var parsed)
            ? parsed
            : new SemanticVersion(1, 2, 0, []);
    }

    public async Task<AppReleaseInfo?> CheckLatestReleaseAsync(CancellationToken cancellationToken = default)
    {
        using var req = new HttpRequestMessage(HttpMethod.Get, UpdateReleaseParser.LatestReleaseApiUri);
        req.Headers.TryAddWithoutValidation("Accept", "application/vnd.github+json");
        req.Headers.TryAddWithoutValidation("X-GitHub-Api-Version", "2022-11-28");
        req.Headers.TryAddWithoutValidation("User-Agent", $"Clikey/{CurrentVersionString} (Windows)");

        HttpResponseMessage resp;
        try
        {
            resp = await SharedHttpClient.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, cancellationToken);
        }
        catch (Exception ex)
        {
            throw new InvalidOperationException($"网络请求失败：{ex.Message}", ex);
        }

        using (resp)
        {
            if (resp.StatusCode == HttpStatusCode.NotFound)
                throw new InvalidOperationException("GitHub 仓库尚未发布正式 Release 版本。");
            if (resp.StatusCode is HttpStatusCode.Forbidden or (HttpStatusCode)429)
                throw new InvalidOperationException("GitHub API 访问频率暂时受限，请稍后再试或直接打开发布页。");
            if (!resp.IsSuccessStatusCode)
                throw new InvalidOperationException($"检查更新失败（HTTP {(int)resp.StatusCode}）。");

            var json = await resp.Content.ReadAsStringAsync(cancellationToken);
            var preferPortable = DetectCurrentIsPortable();
            var info = UpdateReleaseParser.ParseGitHubRelease(json, RuntimeInformation.ProcessArchitecture, preferPortable);
            return info.Version > CurrentVersion ? info : null;
        }
    }

    public async Task<UpdateInstallOutcome> DownloadAndInstallAsync(
        AppReleaseInfo release,
        Action<double> onProgress,
        Action<UpdateStage> onStageChanged,
        Action onBeforeRestart,
        CancellationToken cancellationToken = default)
    {
        var asset = release.WindowsAsset
            ?? throw new InvalidOperationException("该版本暂未附带适配当前架构的 Windows 安装包，请前往发布页查看。");

        if (!UpdateReleaseParser.IsTrustedDownloadUri(asset.DownloadUri))
            throw new InvalidOperationException("更新包下载地址未通过 HTTPS 域名安全校验，已中止下载。");

        var workDir = Path.Combine(Path.GetTempPath(), $"ClikeyUpdate-{Guid.NewGuid():N}");
        Directory.CreateDirectory(workDir);
        var downloadedPath = Path.Combine(workDir, asset.Name);

        // 1. 流式下载
        await DownloadFileAsync(asset.DownloadUri, asset.Size, downloadedPath, onProgress, cancellationToken);

        // 2. SHA-256 校验
        onStageChanged(UpdateStage.Verifying);
        if (release.Sha256Asset is not null)
        {
            var expectedHash = await FetchExpectedSha256Async(release.Sha256Asset.DownloadUri, cancellationToken);
            var actualHash = await UpdateReleaseParser.ComputeFileSha256Async(downloadedPath, cancellationToken);
            if (!string.Equals(expectedHash, actualHash, StringComparison.OrdinalIgnoreCase))
            {
                TryDeleteDirectory(workDir);
                throw new InvalidOperationException("安装包 SHA-256 校验失败，文件可能已损坏，已中止安装。");
            }
        }

        // 3. 判断当前进程是否可原地替换
        onStageChanged(UpdateStage.Installing);
        var currentExe = Environment.ProcessPath;
        var canReplaceInPlace = CanReplaceCurrentExecutable(currentExe);
        if (!canReplaceInPlace || string.IsNullOrWhiteSpace(currentExe))
        {
            var reason = string.IsNullOrWhiteSpace(currentExe) || Path.GetFileName(currentExe).Equals("dotnet.exe", StringComparison.OrdinalIgnoreCase)
                ? "当前处于开发调试运行模式，已下载新版安装包，请手动替换运行。"
                : "当前程序目录无写入权限（如 Program Files），已为你打开下载目录，请手动替换 Clikey.exe。";
            return new UpdateInstallOutcome(false, downloadedPath, reason);
        }

        // 4. 刷盘落库并启动独立 PowerShell 延迟替换脚本，然后优雅退出释放单实例互斥锁
        LaunchDetachedReplaceScript(workDir, downloadedPath, currentExe, Environment.ProcessId);
        onBeforeRestart();
        return new UpdateInstallOutcome(true, downloadedPath);
    }

    private async Task DownloadFileAsync(
        Uri uri,
        long expectedSize,
        string destinationPath,
        Action<double> onProgress,
        CancellationToken cancellationToken)
    {
        using var req = new HttpRequestMessage(HttpMethod.Get, uri);
        req.Headers.TryAddWithoutValidation("User-Agent", $"Clikey/{CurrentVersionString} (Windows)");

        using var resp = await SharedHttpClient.SendAsync(req, HttpCompletionOption.ResponseHeadersRead, cancellationToken);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException($"下载更新包失败（HTTP {(int)resp.StatusCode}）。");

        var totalBytes = resp.Content.Headers.ContentLength ?? expectedSize;
        await using var src = await resp.Content.ReadAsStreamAsync(cancellationToken);
        await using var dst = new FileStream(destinationPath, FileMode.Create, FileAccess.Write, FileShare.None, 131072, useAsync: true);

        var buffer = new byte[65536];
        long received = 0;
        double lastReported = -1;

        while (true)
        {
            var read = await src.ReadAsync(buffer.AsMemory(0, buffer.Length), cancellationToken);
            if (read == 0) break;

            await dst.WriteAsync(buffer.AsMemory(0, read), cancellationToken);
            received += read;

            if (totalBytes > 0)
            {
                var ratio = Math.Min(1.0, (double)received / totalBytes);
                if (ratio - lastReported >= 0.02 || ratio >= 1.0)
                {
                    lastReported = ratio;
                    onProgress(ratio);
                }
            }
        }

        onProgress(1.0);
    }

    private async Task<string> FetchExpectedSha256Async(Uri uri, CancellationToken cancellationToken)
    {
        if (!UpdateReleaseParser.IsTrustedDownloadUri(uri))
            throw new InvalidOperationException("校验文件下载地址未通过安全校验。");

        using var req = new HttpRequestMessage(HttpMethod.Get, uri);
        req.Headers.TryAddWithoutValidation("User-Agent", $"Clikey/{CurrentVersionString} (Windows)");

        using var resp = await SharedHttpClient.SendAsync(req, cancellationToken);
        if (!resp.IsSuccessStatusCode)
            throw new InvalidOperationException($"下载校验文件失败（HTTP {(int)resp.StatusCode}）。");

        var text = await resp.Content.ReadAsStringAsync(cancellationToken);
        return UpdateReleaseParser.ParseSha256Text(text)
               ?? throw new InvalidOperationException("无法解析远端 SHA-256 校验文件。");
    }

    private static bool DetectCurrentIsPortable()
    {
        try
        {
            var exe = Environment.ProcessPath;
            if (string.IsNullOrWhiteSpace(exe) || !File.Exists(exe)) return false;
            // Self-contained 单文件通常 > 50MB，framework-dependent 便携版通常 < 15MB
            var size = new FileInfo(exe).Length;
            return size > 0 && size < 25L * 1024 * 1024;
        }
        catch
        {
            return false;
        }
    }

    private static bool CanReplaceCurrentExecutable(string? exePath)
    {
        if (string.IsNullOrWhiteSpace(exePath)) return false;
        if (!exePath.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) return false;
        if (Path.GetFileName(exePath).Equals("dotnet.exe", StringComparison.OrdinalIgnoreCase)) return false;

        var dir = Path.GetDirectoryName(exePath);
        if (string.IsNullOrWhiteSpace(dir) || !Directory.Exists(dir)) return false;

        // 轻量写权限探测
        var probe = Path.Combine(dir, $".clikey-write-probe-{Guid.NewGuid():N}.tmp");
        try
        {
            File.WriteAllText(probe, "ok");
            File.Delete(probe);
            return true;
        }
        catch
        {
            return false;
        }
    }

    private static void LaunchDetachedReplaceScript(string workDir, string downloadedExe, string targetExe, int pid)
    {
        var scriptPath = Path.Combine(workDir, "apply_update.ps1");
        static string PsQuote(string s) => "'" + s.Replace("'", "''") + "'";

        var script = $$"""
            $ErrorActionPreference = 'Stop'
            $targetPid = {{pid}}
            $src = {{PsQuote(downloadedExe)}}
            $dst = {{PsQuote(targetExe)}}
            $bak = "$dst.old"
            $workDir = {{PsQuote(workDir)}}

            for ($i = 0; $i -lt 80; $i++) {
                if (-not (Get-Process -Id $targetPid -ErrorAction SilentlyContinue)) { break }
                Start-Sleep -Milliseconds 250
            }
            Start-Sleep -Milliseconds 350

            try {
                if (Test-Path -LiteralPath $bak) { Remove-Item -LiteralPath $bak -Force -ErrorAction SilentlyContinue }
                if (Test-Path -LiteralPath $dst) { Move-Item -LiteralPath $dst -Destination $bak -Force }
                Move-Item -LiteralPath $src -Destination $dst -Force
                Remove-Item -LiteralPath $bak -Force -ErrorAction SilentlyContinue
                Start-Process -FilePath $dst
            } catch {
                if ((Test-Path -LiteralPath $bak) -and (-not (Test-Path -LiteralPath $dst))) {
                    Move-Item -LiteralPath $bak -Destination $dst -Force -ErrorAction SilentlyContinue
                }
                if (Test-Path -LiteralPath $dst) { Start-Process -FilePath $dst }
                exit 1
            } finally {
                Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
            }
            """;

        File.WriteAllText(scriptPath, script, new UTF8Encoding(encoderShouldEmitUTF8Identifier: true));

        var psi = new ProcessStartInfo
        {
            FileName = "powershell.exe",
            Arguments = $"-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File \"{scriptPath}\"",
            UseShellExecute = false,
            CreateNoWindow = true,
            WindowStyle = ProcessWindowStyle.Hidden
        };
        Process.Start(psi);
    }

    private static string ReadAssemblyVersion()
    {
        var asm = Assembly.GetEntryAssembly() ?? typeof(AppUpdateService).Assembly;
        var infoVer = asm.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
        if (!string.IsNullOrWhiteSpace(infoVer))
        {
            var plus = infoVer.IndexOf('+');
            var clean = plus >= 0 ? infoVer[..plus] : infoVer;
            if (SemanticVersion.TryParse(clean, out var parsed))
                return parsed.ToString();
        }

        var v = asm.GetName().Version;
        if (v is not null && (v.Major > 0 || v.Minor > 0 || v.Build > 0))
        {
            return $"{v.Major}.{v.Minor}.{Math.Max(0, v.Build)}";
        }
        return UpdateReleaseParser.FallbackVersion;
    }

    private static HttpClient CreateHttpClient()
    {
        var handler = new HttpClientHandler
        {
            AutomaticDecompression = DecompressionMethods.All
        };
        return new HttpClient(handler)
        {
            Timeout = TimeSpan.FromMinutes(3)
        };
    }

    private static void TryDeleteDirectory(string path)
    {
        try
        {
            if (Directory.Exists(path)) Directory.Delete(path, recursive: true);
        }
        catch
        {
            // 忽略清理异常
        }
    }
}
