#!/usr/bin/env bash
set -euxo pipefail
flutter --version
bash setup.sh
flutter build apk --release --target-platform android-arm,android-arm64
flutter build appbundle --release
mkdir -p /tmp/out
cp build/app/outputs/flutter-apk/app-release.apk /tmp/out/Mastery.apk
cp build/app/outputs/bundle/release/app-release.aab /tmp/out/Mastery-unsigned.aab
( cd /tmp/out && sha256sum Mastery.apk Mastery-unsigned.aab > SHA256SUMS.txt )
ls -la /tmp/out
