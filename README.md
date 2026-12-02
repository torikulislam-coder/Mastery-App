# Mastery App (Android)

Flutter app that loads **https://mastery.com.bd/** inside the app.

- Application id: `bd.com.mastery`
- Fast WebView (cache, hardware acceleration, no splash delay), pull-to-refresh, progress bar
- Offline screen with automatic reload when the internet returns
- Push notifications (Firebase Cloud Messaging) - see below
- Links from mastery.com.bd open inside the app; social / call / mail links open outside

## Build
GitHub Actions workflow **Build Mastery Android (APK + AAB)** (branch `app-v2`) builds the APK and the
Play Store bundle and publishes them to the `builds-v2` branch.

Locally: `bash setup.sh && flutter build apk --release` / `flutter build appbundle --release`

## Push notifications
1. Firebase Console -> create project -> add Android app with package name `bd.com.mastery`
2. Download `google-services.json` and save it as `firebase/google-services.json`
3. Rebuild. The app subscribes every user to the topic `all`.
4. Send: Firebase Console -> Messaging -> new notification -> target = topic `all`.
   To open a specific page on tap, add custom data `url` = `https://mastery.com.bd/courses`.
