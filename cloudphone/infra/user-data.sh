#!/bin/bash
set -euxo pipefail

dnf install -y git nodejs npm unzip make gcc-c++ python3-devel java-17-amazon-corretto

export ANDROID_HOME=/opt/android-sdk
export ANDROID_SDK_ROOT=/opt/android-sdk
mkdir -p "$ANDROID_HOME/cmdline-tools"
curl -fsSL https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip -o /tmp/android-commandline-tools.zip
rm -rf /tmp/cmdline-tools "$ANDROID_HOME/cmdline-tools/latest"
unzip -q /tmp/android-commandline-tools.zip -d /tmp
mv /tmp/cmdline-tools "$ANDROID_HOME/cmdline-tools/latest"
rm -f /tmp/android-commandline-tools.zip
ln -sf "$ANDROID_HOME/platform-tools/adb" /usr/local/bin/adb
yes | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --sdk_root="$ANDROID_HOME" --licenses >/dev/null || true
"$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --sdk_root="$ANDROID_HOME" \
  "platform-tools" \
  "emulator" \
  "platforms;android-35" \
  "system-images;android-35;google_apis;x86_64"

mkdir -p /opt/flexbot-android-home
echo no | "$ANDROID_HOME/cmdline-tools/latest/bin/avdmanager" create avd \
  --force \
  --name flexbot \
  --package "system-images;android-35;google_apis;x86_64" \
  --device pixel_7 \
  --path /opt/flexbot-avd \
  --sdcard 1024M

cat >/opt/flexbot-avd/config.ini <<'EOF'
AvdId=flexbot
PlayStore.enabled=false
abi.type=x86_64
avd.ini.displayname=Flexbot Cloud Phone
disk.dataPartition.size=8192M
hw.accelerometer=yes
hw.audioInput=no
hw.battery=yes
hw.camera.back=none
hw.camera.front=none
hw.cpu.ncore=2
hw.cpu.arch=x86_64
hw.gps=yes
hw.gpu.enabled=yes
hw.gpu.mode=swiftshader_indirect
hw.keyboard=yes
hw.lcd.density=420
hw.lcd.height=2400
hw.lcd.width=1080
hw.ramSize=2048
hw.sensors.orientation=yes
image.sysdir.1=system-images/android-35/google_apis/x86_64/
runtime.network.latency=none
runtime.network.speed=full
skin.dynamic=yes
tag.display=Google APIs
tag.id=google_apis
EOF

cat >/etc/systemd/system/flexbot-android-emulator.service <<'UNIT'
[Unit]
Description=Flexbot Android cloud phone emulator
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
Environment=ANDROID_HOME=/opt/android-sdk
Environment=ANDROID_SDK_ROOT=/opt/android-sdk
Environment=ANDROID_AVD_HOME=/root/.android/avd
Environment=HOME=/root
ExecStart=/bin/bash -lc 'test -e /dev/kvm && /opt/android-sdk/emulator/emulator @flexbot -no-window -no-audio -no-boot-anim -gpu host -memory 4096 -cores 4 -no-snapshot -no-metrics -port 5554'
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
UNIT

if [ ! -d /opt/ws-scrcpy/.git ]; then
  git clone --depth 1 https://github.com/NetrisTV/ws-scrcpy.git /opt/ws-scrcpy
fi
cd /opt/ws-scrcpy
npm install

cat >/etc/systemd/system/flexbot-ws-scrcpy.service <<'UNIT'
[Unit]
Description=Flexbot ws-scrcpy cloud phone viewer
After=flexbot-android-emulator.service network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=/opt/ws-scrcpy
Environment=ADB=/usr/local/bin/adb
ExecStartPre=/bin/bash -lc 'for i in {1..120}; do adb -s emulator-5554 get-state | grep -q device && exit 0; sleep 5; done; exit 1'
ExecStart=/usr/bin/npm start
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable --now flexbot-android-emulator
systemctl enable --now flexbot-ws-scrcpy
