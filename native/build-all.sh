set -e
export PATH=/dev-server/.tools/flutter/bin:$PATH GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0="*"
export ANDROID_HOME=/dev-server/.android-sdk ANDROID_SDK_ROOT=/dev-server/.android-sdk
export JAVA_HOME=$(dirname $(dirname $(readlink -f $(which java))))
if [ ! -d $ANDROID_HOME/cmdline-tools/latest ]; then
  mkdir -p $ANDROID_HOME/cmdline-tools && cd $ANDROID_HOME
  curl -sSLo t.zip https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip
  unzip -qo t.zip -d cmdline-tools && mv cmdline-tools/cmdline-tools cmdline-tools/latest && rm t.zip
fi
yes | $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager --licenses >/dev/null || true
$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager "platform-tools" "platforms;android-35" "platforms;android-36" "build-tools;35.0.0" >/dev/null
cd /dev-server/native/chess_lens
flutter config --android-sdk $ANDROID_HOME >/dev/null
if [ ! -f android/app/build.gradle.kts ]; then
  flutter create --platforms=android,windows,web --org com.chesslens --project-name chess_lens . >/dev/null
  rm -f test/widget_test.dart
fi
grep -q 'permission.INTERNET' android/app/src/main/AndroidManifest.xml || sed -i 's|<application|<uses-permission android:name="android.permission.INTERNET"/>\n    <application|' android/app/src/main/AndroidManifest.xml
SF=android/app/src/main/jniLibs/arm64-v8a/libstockfish.so
if [ ! -f $SF ]; then
  mkdir -p $(dirname $SF) && curl -sSL https://github.com/official-stockfish/Stockfish/releases/download/sf_19/stockfish-android-arm64-universal.tar.gz | tar -xzO --wildcards '*/stockfish-android-arm64-universal' > $SF && chmod +x $SF
fi
echo "== web"; flutter build web --release --base-href /chess/ --no-web-resources-cdn
echo "== apk"; flutter build apk --release --target-platform android-arm64
rm -rf /dev-server/public/chess && cp -r build/web /dev-server/public/chess
echo DONE
