# QuickTodo Windows 构建脚本（在 Windows 上运行，需要 .NET 9 SDK）
#
# 用法：
#   powershell -ExecutionPolicy Bypass -File build.ps1                 # 自包含（目标机器无需装 .NET）
#   powershell -ExecutionPolicy Bypass -File build.ps1 -RuntimeFramework  # 依赖 .NET 9 Desktop Runtime（体积更小）
#   powershell -ExecutionPolicy Bypass -File build.ps1 -Runtime win-arm64

param(
    [switch]$RuntimeFramework,
    [string]$Runtime = "win-x64"
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$out = Join-Path $PSScriptRoot "dist"
if (Test-Path $out) { Remove-Item $out -Recurse -Force }

$selfContained = if ($RuntimeFramework) { "false" } else { "true" }

dotnet publish src/QuickTodo.Windows -c Release -r $Runtime --self-contained $selfContained `
  -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true -p:EnableCompressionInSingleFile=true `
  -p:DebugType=none -o $out
if ($LASTEXITCODE -ne 0) { throw "构建失败（dotnet publish 退出码 $LASTEXITCODE）" }

Write-Host ""
Write-Host ("构建完成：" + $out + "\QuickTodo.exe") -ForegroundColor Green
if ($RuntimeFramework) {
    Write-Host "这是依赖框架的构建：目标机器需要安装 .NET 9 Desktop Runtime。"
} else {
    Write-Host "这是自包含构建：目标机器无需安装 .NET，但体积较大。"
}
