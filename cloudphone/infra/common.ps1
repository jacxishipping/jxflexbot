Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Get-Aws {
    $path = "C:\Users\Administrator\AppData\Local\Programs\Amazon\AWSCLIV2\aws.exe"
    if (Test-Path $path) {
        return $path
    }
    return "aws"
}

function Get-InstanceId {
    param(
        [Parameter(Mandatory)]
        [string] $AwsProfile,
        [Parameter(Mandatory)]
        [string] $Region
    )
    $aws = Get-Aws
    $ids = & $aws ec2 describe-instances `
        --region $Region `
        --profile $AwsProfile `
        --filters "Name=tag:Name,Values=flexbot-cloudphone" "Name=instance-state-name,Values=pending,running,stopping,stopped" `
        --query "Reservations[].Instances[].InstanceId" `
        --output text
    if ($LASTEXITCODE -ne 0) {
        throw "Could not look up the Flexbot cloud-phone instance."
    }
    $id = ($ids -split "\s+") | Where-Object { $_ } | Select-Object -First 1
    if (-not $id) {
        throw "No active Flexbot cloud-phone instance exists."
    }
    return $id
}
