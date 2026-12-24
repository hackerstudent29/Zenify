# Zenify Android developer guide

The Flutter app lives in `mobile/`. Its Android playback and device integration use Kotlin and AndroidX Media3. For APK downloads and screenshots, see the [Zenify Android README](../README.md).

## Requirements

- A Flutter SDK that bundles Dart 3.12.2 or later in the 3.x series. The Dart constraint is declared in [pubspec.yaml](pubspec.yaml).
- JDK 17 and the Android SDK Platform 36. Android Studio can install the SDK and emulator tooling.
- An Android device with USB debugging enabled or a running Android emulator.

| Android configuration | Value |
| --- | --- |
| Application ID | `com.zenify.mobile` |
| Minimum SDK | API 24 (Android 7.0) |
| Target SDK | API 34 (Android 14) |
| Compile SDK | API 36 (Android 16) |
| Playback | AndroidX Media3 ExoPlayer 1.9.2 |

The SDK levels and native dependencies are defined in [app/build.gradle.kts](android/app/build.gradle.kts). The minimum SDK is the build’s install floor. For testing, use the device or emulator versions relevant to your change.

## Run locally

From the repository root:

```bash
cd mobile
flutter doctor
flutter pub get
flutter devices
flutter run
```

## Analyze and test

Run these commands from `mobile/`:

```bash
flutter analyze lib/
flutter test test/search_pipeline_test.dart
```

Run `flutter test` to run the full Flutter test suite.

## Build an APK

Run either build from `mobile/`:

| Command | Output |
| --- | --- |
| `flutter build apk --release` | `build/app/outputs/flutter-apk/app-release.apk` |
| `flutter build apk --release --split-per-abi` | APKs in `build/app/outputs/flutter-apk/`, including `app-arm64-v8a-release.apk` |

The checked-in Gradle configuration uses the debug signing key for local release builds.

## Source layout

| Path | What lives there |
| --- | --- |
| [lib/main.dart](lib/main.dart) | Flutter entry point and app startup |
| [lib/views/](lib/views/) | Screens for search, playback, library, settings, and other app areas |
| [lib/services/](lib/services/) | Playback, catalog, downloads, and app services |
| [lib/features/](lib/features/) | Feature modules such as Replay and story sharing |
| [lib/atlas/](lib/atlas/) | Sound Atlas globe, regional pages, and data |
| [android/app/src/main/kotlin/com/zenify/mobile/](android/app/src/main/kotlin/com/zenify/mobile/) | Native audio, video, notifications, and device integration |
| [test/](test/) | Flutter tests |
