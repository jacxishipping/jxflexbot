param(
    [string] $AwsProfile = "flexbot",
    [string] $Region = "us-east-2"
)

. (Join-Path $PSScriptRoot "common.ps1")
$aws = Get-Aws
$instanceId = Get-InstanceId -AwsProfile $AwsProfile -Region $Region
& $aws ec2 terminate-instances `
    --region $Region --profile $AwsProfile `
    --instance-ids $instanceId
& $aws ec2 wait instance-terminated `
    --region $Region --profile $AwsProfile `
    --instance-ids $instanceId
Write-Output "Terminated $instanceId"
