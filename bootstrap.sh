#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
flutter create --org online.novacraft --project-name novaduplipro --platforms android -a java "$tmp/novaduplipro"
cp -rn "$tmp/novaduplipro/android" .
sed -i 's/minSdk = flutter.minSdkVersion/minSdk = 29/' android/app/build.gradle.kts
flutter pub get
