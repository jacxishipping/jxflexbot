# Flexbot cloud phone prototype

This prototype runs one ephemeral Android userspace on a `c6i.metal` EC2 host in `us-east-2`.

## Design

- The official Android 15 x86_64 system image runs on KVM provided by the bare-metal EC2 host.
- `ws-scrcpy` streams the screen and accepts touch/keyboard input in a browser.
- The Flexbot Android APK is installed from a Revyl build artifact.
- AWS Systems Manager provides administrative access and an encrypted local port-forward tunnel.
- The EC2 security group has no public inbound rules.
- Amazon credentials remain in the Android app's encrypted storage and are transferred to the worker only through the existing one-time worker pairing flow.

## Launch

From PowerShell:

```powershell
.\cloudphone\infra\launch.ps1 -AwsProfile flexbot -Region us-east-2
```

## Connect

Keep this command running:

```powershell
.\cloudphone\infra\connect.ps1 -AwsProfile flexbot -Region us-east-2
```

Then open:

```text
http://127.0.0.1:8000
```

## Install Flexbot

Download a Revyl build artifact locally:

```powershell
.\cloudphone\infra\install-app.ps1 `
  -AwsProfile flexbot `
  -Region us-east-2 `
  -BuildVersionId <revyl-build-version-id>
```

Drag the downloaded APK into the ws-scrcpy browser file panel, then install and launch it from the browser terminal.

## Terminate

```powershell
.\cloudphone\infra\terminate.ps1 -AwsProfile flexbot -Region us-east-2
```

## Security notes

- Do not enable direct public access to ADB, VNC, or the ws-scrcpy port.
- Keep the SSM tunnel open only while actively using the cloud phone.
- Destroy the instance after authentication; do not persist an account on a shared host.
- Do not record or screenshot Amazon sign-in/MFA.
- The prototype uses standard Android without emulator-detection bypasses or device-integrity spoofing.

## Cost and quota

`c6i.metal` is approximately **$5.44/hour** or **$3,971/month** On-Demand in `us-east-2`, plus EBS and data transfer. The project requires a Standard vCPU quota of at least 128. A quota increase from 8 to 128 has been requested and is pending. No bare-metal instance has been launched.

## Authentication blocker

The Android UI and cloud-phone host are complete, but Amazon currently returns 404 for the legacy private device-login URL used by Flexbot. Live login still requires a current supported device-auth endpoint or an official Amazon integration before the cloud phone can complete onboarding.
