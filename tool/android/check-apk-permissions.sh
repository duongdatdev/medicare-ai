#!/usr/bin/env bash
# FIX-13: fail when a built APK lacks the permissions the app needs at runtime.
# Usage: tool/android/check-apk-permissions.sh [path/to/app.apk]
set -euo pipefail

apk="${1:-build/app/outputs/flutter-apk/app-release.apk}"
required=(android.permission.INTERNET android.permission.CAMERA)

[[ -f "$apk" ]] || { echo "APK not found: $apk" >&2; exit 1; }
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
aapt="$(ls "$sdk"/build-tools/*/aapt 2>/dev/null | sort -V | tail -n1)"
[[ -x "$aapt" ]] || { echo "aapt not found under $sdk/build-tools" >&2; exit 1; }

permissions="$("$aapt" dump permissions "$apk")"
missing=0
for permission in "${required[@]}"; do
  if grep -q "name='$permission'" <<<"$permissions"; then echo "ok      $permission"
  else echo "MISSING $permission" >&2; missing=1; fi
done
exit "$missing"
