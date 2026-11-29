# ChessLens — native chess review app (Windows + Android)

Native Flutter app (compiled to machine code, not a web page in a wrapper).

## Get the .exe and .apk
Option A — automatic: push this repo to GitHub. The workflow `.github/workflows/build-native.yml`
builds `ChessLens.apk` and `ChessLens-Windows.zip` (contains `chess_lens.exe`). Download them from the
run's "Artifacts" in the GitHub Actions tab.

Option B — on your PC: install Flutter (https://docs.flutter.dev/get-started/install), then in this folder:
```
flutter create --platforms=android,windows --org com.chesslens --project-name chess_lens .
flutter pub get
flutter build windows --release   # -> build/windows/x64/runner/Release/chess_lens.exe
flutter build apk --release       # -> build/app/outputs/flutter-apk/app-release.apk
```
For Android, add `<uses-permission android:name="android.permission.INTERNET"/>` to
`android/app/src/main/AndroidManifest.xml` (the workflow does this automatically).
