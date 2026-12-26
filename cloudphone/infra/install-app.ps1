param(
    [Parameter(Mandatory)]
    [string] $BuildVersionId,
    [string] $AwsProfile = "flexbot",
    [string] $Region = "us-east-2"
)

. (Join-Path $PSScriptRoot "common.ps1")
$artifactDir = Join-Path (Split-Path $PSScriptRoot -Parent) "artifacts"
New-Item -ItemType Directory -Force -Path $artifactDir | Out-Null
$apk = Join-Path $artifactDir "flexbot-android.apk"
revyl build download $BuildVersionId --out $apk --force --json | Out-Null
Write-Output "Downloaded Flexbot APK: $apk"
Write-Output "Open ws-scrcpy, drag this APK into its file panel, then install it from the browser terminal."
