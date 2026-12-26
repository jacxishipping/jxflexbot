param(
    [string] $AwsProfile = "flexbot",
    [string] $Region = "us-east-2",
    [int] $LocalPort = 8000
)

. (Join-Path $PSScriptRoot "common.ps1")
$aws = Get-Aws
$instanceId = Get-InstanceId -AwsProfile $AwsProfile -Region $Region
Write-Output "Open http://127.0.0.1:$LocalPort after the SSM tunnel starts."
& $aws ssm start-session `
    --region $Region `
    --profile $AwsProfile `
    --target $instanceId `
    --document-name AWS-StartPortForwardingSession `
    --parameters "portNumber=8000,localPortNumber=$LocalPort"
