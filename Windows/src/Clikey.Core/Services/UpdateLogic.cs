using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.Json;

namespace Clikey.Core.Services;

/// <summary>
/// 语义化版本号（支持 v1.2.0、1.2.0-beta.1、1.2.0+build 等格式）
/// </summary>
public readonly record struct SemanticVersion(int Major, int Minor, int Patch, string[] Prerelease)
    : IComparable<SemanticVersion>
{
    public static bool TryParse(string? raw, out SemanticVersion result)
    {
        result = default;
        if (string.IsNullOrWhiteSpace(raw)) return false;

        var trimmed = raw.Trim();
        if (trimmed.StartsWith('v') || trimmed.StartsWith('V'))
        {
            trimmed = trimmed[1..];
        }

        var plusIdx = trimmed.IndexOf('+');
        if (plusIdx >= 0)
        {
            trimmed = trimmed[..plusIdx];
        }

        if (string.IsNullOrEmpty(trimmed)) return false;

        string corePart;
        string[] preParts;
        var dashIdx = trimmed.IndexOf('-');
        if (dashIdx >= 0)
        {
            corePart = trimmed[..dashIdx];
            preParts = trimmed[(dashIdx + 1)..]
                .Split('.', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        }
        else
        {
            corePart = trimmed;
            preParts = [];
        }

        var nums = corePart.Split('.');
        if (nums.Length is < 2 or > 3) return false;
        if (!int.TryParse(nums[0], out var maj) || maj < 0) return false;
        if (!int.TryParse(nums[1], out var min) || min < 0) return false;

        var pat = 0;
        if (nums.Length == 3 && (!int.TryParse(nums[2], out pat) || pat < 0))
        {
            return false;
        }

        result = new SemanticVersion(maj, min, pat, preParts);
        return true;
    }

    public int CompareTo(SemanticVersion other)
    {
        var c = Major.CompareTo(other.Major);
        if (c != 0) return c;
        c = Minor.CompareTo(other.Minor);
        if (c != 0) return c;
        c = Patch.CompareTo(other.Patch);
        if (c != 0) return c;

        var aPre = Prerelease ?? [];
        var bPre = other.Prerelease ?? [];
        if (aPre.Length == 0 && bPre.Length == 0) return 0;
        if (aPre.Length == 0) return 1;
        if (bPre.Length == 0) return -1;

        var count = Math.Min(aPre.Length, bPre.Length);
        for (var i = 0; i < count; i++)
        {
            var a = aPre[i];
            var b = bPre[i];
            if (string.Equals(a, b, StringComparison.Ordinal)) continue;

            var aIsNum = int.TryParse(a, out var aNum);
            var bIsNum = int.TryParse(b, out var bNum);
            if (aIsNum && bIsNum) return aNum.CompareTo(bNum);
            if (aIsNum) return -1;
            if (bIsNum) return 1;
            return string.CompareOrdinal(a, b);
        }

        return aPre.Length.CompareTo(bPre.Length);
    }

    public static bool operator <(SemanticVersion left, SemanticVersion right) => left.CompareTo(right) < 0;
    public static bool operator >(SemanticVersion left, SemanticVersion right) => left.CompareTo(right) > 0;
    public static bool operator <=(SemanticVersion left, SemanticVersion right) => left.CompareTo(right) <= 0;
    public static bool operator >=(SemanticVersion left, SemanticVersion right) => left.CompareTo(right) >= 0;

    public bool Equals(SemanticVersion other)
    {
        if (Major != other.Major || Minor != other.Minor || Patch != other.Patch) return false;
        var aPre = Prerelease ?? [];
        var bPre = other.Prerelease ?? [];
        return aPre.SequenceEqual(bPre, StringComparer.Ordinal);
    }

    public override int GetHashCode()
    {
        var hash = new HashCode();
        hash.Add(Major);
        hash.Add(Minor);
        hash.Add(Patch);
        foreach (var item in Prerelease ?? [])
        {
            hash.Add(item, StringComparer.Ordinal);
        }
        return hash.ToHashCode();
    }

    public override string ToString()
    {
        var baseStr = $"{Major}.{Minor}.{Patch}";
        var pre = Prerelease ?? [];
        return pre.Length == 0 ? baseStr : $"{baseStr}-{string.Join('.', pre)}";
    }
}

public sealed record ReleaseAssetInfo(string Name, Uri DownloadUri, long Size);

public sealed record AppReleaseInfo(
    string TagName,
    SemanticVersion Version,
    string Title,
    string Notes,
    Uri ReleasePageUri,
    DateTimeOffset? PublishedAt,
    ReleaseAssetInfo? WindowsAsset,
    ReleaseAssetInfo? Sha256Asset)
{
    public string ConciseNotes
    {
        get
        {
            if (string.IsNullOrWhiteSpace(Notes))
                return "点击查看 GitHub 发布页了解详细更新内容。";

            var lines = Notes
                .Replace("\r\n", "\n")
                .Split('\n')
                .Select(l => l.Trim())
                .Where(l => !string.IsNullOrWhiteSpace(l))
                .ToArray();

            if (lines.Length == 0)
                return "点击查看 GitHub 发布页了解详细更新内容。";

            var preview = string.Join("\n", lines.Take(6));
            return lines.Length > 6 ? preview + "\n..." : preview;
        }
    }
}

/// <summary>
/// GitHub Releases 解析、安全域名校验、Windows 架构资产匹配与 SHA-256 校验纯函数工具
/// </summary>
public static class UpdateReleaseParser
{
    public const string RepoOwner = "jevangao";
    public const string RepoName = "Clikey";
    public const string FallbackVersion = "1.2.0";

    public static Uri LatestReleaseApiUri { get; } =
        new($"https://api.github.com/repos/{RepoOwner}/{RepoName}/releases/latest");

    public static Uri ReleasesPageUri { get; } =
        new($"https://github.com/{RepoOwner}/{RepoName}/releases");

    public static bool IsTrustedDownloadUri(Uri? uri)
    {
        if (uri is null || !uri.IsAbsoluteUri) return false;
        if (!string.Equals(uri.Scheme, Uri.UriSchemeHttps, StringComparison.OrdinalIgnoreCase)) return false;

        var host = uri.Host.ToLowerInvariant();
        return host is "github.com" or "api.github.com" or "objects.githubusercontent.com" or "release-assets.githubusercontent.com"
               || host.EndsWith(".githubusercontent.com", StringComparison.Ordinal);
    }

    public static AppReleaseInfo ParseGitHubRelease(
        string json,
        Architecture targetArch,
        bool preferPortable = false)
    {
        using var doc = JsonDocument.Parse(json);
        var root = doc.RootElement;

        if (root.TryGetProperty("draft", out var draftProp) && draftProp.ValueKind == JsonValueKind.True)
            throw new InvalidOperationException("GitHub 仓库尚未发布正式 Release 版本。");
        if (root.TryGetProperty("prerelease", out var preProp) && preProp.ValueKind == JsonValueKind.True)
            throw new InvalidOperationException("GitHub 仓库尚未发布正式 Release 版本。");

        var tagName = root.TryGetProperty("tag_name", out var tagProp) ? tagProp.GetString() : null;
        var htmlUrl = root.TryGetProperty("html_url", out var htmlProp) ? htmlProp.GetString() : null;

        if (!SemanticVersion.TryParse(tagName, out var version)
            || !Uri.TryCreate(htmlUrl, UriKind.Absolute, out var pageUri)
            || !IsTrustedDownloadUri(pageUri))
        {
            throw new InvalidOperationException("无法解析 GitHub Release 响应数据。");
        }

        var name = root.TryGetProperty("name", out var nameProp) ? nameProp.GetString() : null;
        var body = root.TryGetProperty("body", out var bodyProp) ? bodyProp.GetString() ?? string.Empty : string.Empty;
        DateTimeOffset? publishedAt = null;
        if (root.TryGetProperty("published_at", out var pubProp)
            && DateTimeOffset.TryParse(pubProp.GetString(), out var parsedDate))
        {
            publishedAt = parsedDate;
        }

        var assets = new List<ReleaseAssetInfo>();
        if (root.TryGetProperty("assets", out var assetsProp) && assetsProp.ValueKind == JsonValueKind.Array)
        {
            foreach (var item in assetsProp.EnumerateArray())
            {
                var assetName = item.TryGetProperty("name", out var an) ? an.GetString() : null;
                var dlUrl = item.TryGetProperty("browser_download_url", out var du) ? du.GetString() : null;
                var size = item.TryGetProperty("size", out var sz) && sz.TryGetInt64(out var parsedSz) ? parsedSz : 0L;

                if (!string.IsNullOrWhiteSpace(assetName)
                    && Uri.TryCreate(dlUrl, UriKind.Absolute, out var dlUri)
                    && IsTrustedDownloadUri(dlUri))
                {
                    assets.Add(new ReleaseAssetInfo(assetName, dlUri, size));
                }
            }
        }

        var winAsset = SelectWindowsAsset(assets, targetArch, preferPortable);
        ReleaseAssetInfo? shaAsset = null;
        if (winAsset is not null)
        {
            var expectedShaName = winAsset.Name + ".sha256";
            shaAsset = assets.FirstOrDefault(a =>
                string.Equals(a.Name, expectedShaName, StringComparison.OrdinalIgnoreCase));
        }

        var cleanTitle = string.IsNullOrWhiteSpace(name) ? $"Clikey {tagName}" : name.Trim();
        return new AppReleaseInfo(tagName!, version, cleanTitle, body, pageUri, publishedAt, winAsset, shaAsset);
    }

    public static ReleaseAssetInfo? SelectWindowsAsset(
        IReadOnlyList<ReleaseAssetInfo> assets,
        Architecture targetArch,
        bool preferPortable)
    {
        if (assets.Count == 0) return null;

        var preferredNames = targetArch == Architecture.Arm64
            ? new[]
            {
                "Clikey-Windows-arm64-standalone.exe",
                "Clikey-Windows-x64-standalone.exe"
            }
            : preferPortable
                ? new[]
                {
                    "Clikey-Windows-x64-portable.exe",
                    "Clikey-Windows-x64-standalone.exe"
                }
                : new[]
                {
                    "Clikey-Windows-x64-standalone.exe",
                    "Clikey-Windows-x64-portable.exe"
                };

        foreach (var exact in preferredNames)
        {
            var match = assets.FirstOrDefault(a => string.Equals(a.Name, exact, StringComparison.OrdinalIgnoreCase));
            if (match is not null) return match;
        }

        var archHint = targetArch == Architecture.Arm64 ? "arm64" : "x64";
        return assets.FirstOrDefault(a =>
                   a.Name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)
                   && a.Name.Contains(archHint, StringComparison.OrdinalIgnoreCase))
               ?? assets.FirstOrDefault(a => a.Name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase));
    }

    public static string? ParseSha256Text(string? text)
    {
        if (string.IsNullOrWhiteSpace(text)) return null;
        var token = text.Trim()
            .Split([' ', '\t', '\r', '\n'], StringSplitOptions.RemoveEmptyEntries)
            .FirstOrDefault();
        if (string.IsNullOrEmpty(token) || token.Length != 64) return null;

        var lower = token.ToLowerInvariant();
        foreach (var ch in lower)
        {
            var isHex = (ch is >= '0' and <= '9') || (ch is >= 'a' and <= 'f');
            if (!isHex) return null;
        }
        return lower;
    }

    public static async Task<string> ComputeFileSha256Async(string filePath, CancellationToken cancellationToken = default)
    {
        await using var fs = new FileStream(filePath, FileMode.Open, FileAccess.Read, FileShare.Read, 131072, useAsync: true);
        var hashBytes = await SHA256.HashDataAsync(fs, cancellationToken);
        return Convert.ToHexString(hashBytes).ToLowerInvariant();
    }
}
