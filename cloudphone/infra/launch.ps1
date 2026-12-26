param(
    [string] $AwsProfile = "flexbot",
    [string] $Region = "us-east-2",
    [string] $InstanceType = "c6i.metal"
)

. (Join-Path $PSScriptRoot "common.ps1")
$aws = Get-Aws
$roleName = "flexbot-cloudphone-ec2-role"
$profileName = "flexbot-cloudphone-instance-profile"
$securityGroupName = "flexbot-cloudphone-ssm-only"

& $aws sts get-caller-identity --profile $AwsProfile --region $Region | Out-Null
if ($LASTEXITCODE -ne 0) {
    throw "AWS credentials are unavailable for profile '$AwsProfile'. Run 'aws login --profile $AwsProfile'."
}

$existing = & $aws ec2 describe-instances `
    --region $Region --profile $AwsProfile `
    --filters "Name=tag:Name,Values=flexbot-cloudphone" "Name=instance-state-name,Values=pending,running,stopping,stopped" `
    --query "Reservations[].Instances[].InstanceId" --output text
if (($existing ?? "").Trim()) {
    throw "A Flexbot cloud-phone instance already exists: $($existing.Trim())."
}

$role = & $aws iam get-role --role-name $roleName --profile $AwsProfile --output text 2>$null
if ($LASTEXITCODE -ne 0) {
    & $aws iam create-role `
        --role-name $roleName `
        --assume-role-policy-document "file://$PSScriptRoot\trust-policy.json" `
        --profile $AwsProfile | Out-Null
}
& $aws iam attach-role-policy `
    --role-name $roleName `
    --policy-arn "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore" `
    --profile $AwsProfile | Out-Null

$profile = & $aws iam get-instance-profile --instance-profile-name $profileName --profile $AwsProfile --output text 2>$null
if ($LASTEXITCODE -ne 0) {
    & $aws iam create-instance-profile `
        --instance-profile-name $profileName `
        --profile $AwsProfile | Out-Null
    & $aws iam add-role-to-instance-profile `
        --instance-profile-name $profileName `
        --role-name $roleName `
        --profile $AwsProfile | Out-Null
}

$vpcId = & $aws ec2 describe-vpcs `
    --region $Region --profile $AwsProfile `
    --filters "Name=isDefault,Values=true" `
    --query "Vpcs[0].VpcId" --output text
$subnetId = & $aws ec2 describe-subnets `
    --region $Region --profile $AwsProfile `
    --filters "Name=vpc-id,Values=$vpcId" "Name=default-for-az,Values=true" `
    --query "Subnets[0].SubnetId" --output text
$amiId = & $aws ec2 describe-images `
    --region $Region --profile $AwsProfile --owners amazon `
    --filters "Name=name,Values=al2023-ami-2023.*-kernel-6.1-x86_64" "Name=architecture,Values=x86_64" "Name=state,Values=available" `
    --query "reverse(sort_by(Images,&CreationDate))[0].ImageId" --output text

$securityGroupId = & $aws ec2 describe-security-groups `
    --region $Region --profile $AwsProfile `
    --filters "Name=group-name,Values=$securityGroupName" "Name=vpc-id,Values=$vpcId" `
    --query "SecurityGroups[0].GroupId" --output text
if (-not $securityGroupId -or $securityGroupId -eq "None") {
    $securityGroupId = & $aws ec2 create-security-group `
        --region $Region --profile $AwsProfile `
        --group-name $securityGroupName `
        --description "Flexbot cloud phone - no inbound ports; SSM access only" `
        --vpc-id $vpcId `
        --tag-specifications "ResourceType=security-group,Tags=[{Key=Name,Value=$securityGroupName}]" `
        --query "GroupId" --output text
}
if (-not $securityGroupId -or $securityGroupId -eq "None") {
    throw "The security group could not be found or created."
}

$userData = [Convert]::ToBase64String(
    [Text.Encoding]::UTF8.GetBytes(
        (Get-Content (Join-Path $PSScriptRoot "user-data.sh") -Raw).Replace("`r`n", "`n")
    )
)
$instanceId = & $aws ec2 run-instances `
    --region $Region --profile $AwsProfile `
    --image-id $amiId `
    --instance-type $InstanceType `
    --iam-instance-profile "Name=$profileName" `
    --subnet-id $subnetId `
    --security-group-ids $securityGroupId `
    --block-device-mappings "DeviceName=/dev/xvda,Ebs={VolumeSize=30,VolumeType=gp3,Encrypted=true,DeleteOnTermination=true}" `
    --metadata-options "HttpTokens=required,HttpEndpoint=enabled" `
    --user-data $userData `
    --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=flexbot-cloudphone},{Key=Purpose,Value=temporary-authentication},{Key=ManagedBy,Value=flexbot}]" "ResourceType=volume,Tags=[{Key=Name,Value=flexbot-cloudphone}]" `
    --query "Instances[0].InstanceId" --output text
if ($LASTEXITCODE -ne 0 -or -not $instanceId) {
    throw "EC2 instance launch failed."
}

& $aws ec2 wait instance-running --region $Region --profile $AwsProfile --instance-ids $instanceId
Write-Output "Instance launched: $instanceId"
Write-Output "Wait for SSM registration, then run .\cloudphone\infra\connect.ps1"
