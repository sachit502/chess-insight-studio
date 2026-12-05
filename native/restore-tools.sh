#!/usr/bin/env bash
# Restores the gitignored Flutter/Android toolchain after a sandbox reset.
set -e
CA=$(nix build --no-link --print-out-paths nixpkgs#cacert)/etc/ssl/certs/ca-bundle.crt
mkdir -p /etc/ssl/certs; cp "$CA" /etc/ssl/certs/ca-certificates.crt; cp "$CA" /tmp/flutter-ca.pem
J=$(nix build --no-link --print-out-paths nixpkgs#jdk17); echo "$J/lib/openjdk" >/tmp/chesslens-java-home
mkdir -p /dev-server/.tools
[ -x /dev-server/.tools/flutter/bin/flutter ] || { curl -fsSL https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.38.3-stable.tar.xz -o /tmp/flutter.tar.xz; tar xf /tmp/flutter.tar.xz -C /dev-server/.tools; rm /tmp/flutter.tar.xz; }
export PATH=/dev-server/.tools/flutter/bin:$PATH CI=true SSL_CERT_FILE=/tmp/flutter-ca.pem GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0='*'
flutter --version
export JAVA_HOME=$(cat /tmp/chesslens-java-home) ANDROID_HOME=/dev-server/.android-sdk ANDROID_SDK_ROOT=/dev-server/.android-sdk
if [ ! -d "$ANDROID_HOME/cmdline-tools/latest" ]; then
  mkdir -p "$ANDROID_HOME/cmdline-tools"
  curl -fsSL https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip -o /tmp/android-tools.zip
  unzip -qo /tmp/android-tools.zip -d "$ANDROID_HOME/cmdline-tools"; mv "$ANDROID_HOME/cmdline-tools/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
fi
yes | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --licenses >/dev/null || true
"$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" 'platform-tools' 'platforms;android-36' 'build-tools;35.0.0' 'ndk;28.2.13676358' 'cmake;3.22.1' >/dev/null
flutter config --android-sdk "$ANDROID_HOME" >/dev/null
cd /dev-server/native/chess_lens
SF=android/app/src/main/jniLibs/arm64-v8a/libstockfish.so; mkdir -p "$(dirname "$SF")"
[ -s "$SF" ] || { curl -fsSL https://github.com/official-stockfish/Stockfish/releases/download/sf_19/stockfish-android-arm64-universal.tar.gz | tar -xzO --wildcards '*/stockfish-android-arm64-universal' > "$SF"; chmod +x "$SF"; }
flutter pub get
echo TOOLS_READY
