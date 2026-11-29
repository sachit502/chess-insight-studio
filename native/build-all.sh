set -e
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
flutter create --platforms=android,windows,web --org com.chesslens --project-name chess_lens . >/dev/null
rm -rf test
grep -q 'permission.INTERNET' android/app/src/main/AndroidManifest.xml || sed -i 's|<application|<uses-permission android:name="android.permission.INTERNET"/>\n    <application|' android/app/src/main/AndroidManifest.xml
echo "== web"; flutter build web --release
echo "== apk"; flutter build apk --release
echo DONE
