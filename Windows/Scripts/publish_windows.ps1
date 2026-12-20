param(
    [ValidateSet("Release", "Debug")]
    [string]$Configuration = "Release",
    [switch]$SelfContained,
    [string]$Runtime = "win-x64"
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$winRoot = Split-Path -Parent $scriptDir
$appProj = Join-Path $winRoot "src\Clikey.App\Clikey.App.csproj"
$outDir = Join-Path $winRoot "publish"

Write-Host "==> 正在构建 Clikey Windows ($Configuration, $Runtime, SelfContained=$SelfContained)..."

$selfContainedArg = if ($SelfContained) { "true" } else { "false" }
$compressionArg = if ($SelfContained) { "true" } else { "false" }

dotnet publish $appProj `
    -c $Configuration `
    -r $Runtime `
    --self-contained $selfContainedArg `
    -p:PublishSingleFile=true `
    -p:IncludeNativeLibrariesForSelfExtract=true `
    -p:EnableCompressionInSingleFile=$compressionArg `
    -o $outDir

if ($LASTEXITCODE -ne 0) {
    throw "dotnet publish 失败（退出码 $LASTEXITCODE）"
}

$exePath = Join-Path $outDir "Clikey.exe"
Write-Host "==> 打包完成：$exePath"
