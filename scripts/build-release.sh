#!/usr/bin/env bash
# Build Android (debug + release + lint) and HarmonyOS (signed release HAP)
# artifacts and stage them in dist/ with SHA256SUMS.
#
# Secrets are never accepted as script arguments or embedded here. Android
# release signing reads LOGISIM_RELEASE_* environment variables / Gradle
# properties (see docs/release-guide.md). HarmonyOS signing uses the local
# signingConfig in harmony/build-profile.json5 managed by DevEco Studio.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ANDROID_DIR="$ROOT_DIR/android"
HARMONY_DIR="$ROOT_DIR/harmony"
DIST_DIR="$ROOT_DIR/dist"

log() { printf '\n==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

VERSION_NAME="$(sed -n 's/^[[:space:]]*versionName = "\([^"]*\)".*/\1/p' "$ANDROID_DIR/app/build.gradle.kts" | head -n1)"
VERSION_CODE="$(sed -n 's/^[[:space:]]*versionCode = \([0-9][0-9]*\).*/\1/p' "$ANDROID_DIR/app/build.gradle.kts" | head -n1)"
[ -n "$VERSION_NAME" ] || VERSION_NAME="release"
[ -n "$VERSION_CODE" ] || VERSION_CODE="0"

log "Android: assembleDebug + assembleRelease + lint (${VERSION_NAME}, versionCode ${VERSION_CODE})"
cd "$ANDROID_DIR"
[ -x ./gradlew ] || die "missing executable android/gradlew"
./gradlew assembleDebug assembleRelease lint --no-daemon

log "HarmonyOS: configure DevEco tool environment"
if [ -z "${DEVECO_HOME:-}" ]; then
  for candidate in \
    "/c/Program Files/Huawei/DevEco Studio" \
    "/mnt/c/Program Files/Huawei/DevEco Studio"; do
    if [ -d "$candidate" ]; then
      DEVECO_HOME="$candidate"
      break
    fi
  done
fi
if [ -n "${DEVECO_HOME:-}" ] && [ -d "$DEVECO_HOME" ]; then
  if [ -d "$DEVECO_HOME/jbr" ]; then
    export JAVA_HOME="${HARMONY_JAVA_HOME:-$DEVECO_HOME/jbr}"
    export PATH="$JAVA_HOME/bin:$PATH"
  fi
  if [ -d "$DEVECO_HOME/tools/node" ]; then
    export NODE_HOME="${NODE_HOME:-$DEVECO_HOME/tools/node}"
    export PATH="$NODE_HOME:$PATH"
  fi
  if [ -d "$DEVECO_HOME/sdk" ]; then
    export DEVECO_SDK_HOME="${DEVECO_SDK_HOME:-$DEVECO_HOME/sdk}"
  fi
  export PATH="$DEVECO_HOME/tools/ohpm/bin:$DEVECO_HOME/tools/hvigor/bin:$PATH"
fi

run_dev_tool() {
  local tool="$1"
  shift
  if command -v "$tool" >/dev/null 2>&1; then
    "$tool" "$@"
  elif command -v "${tool}.bat" >/dev/null 2>&1 && command -v cmd.exe >/dev/null 2>&1; then
    cmd.exe //c "${tool}.bat" "$@"
  else
    printf 'error: %s not found on PATH (set DEVECO_HOME or add DevEco tools to PATH)\n' "$tool" >&2
    return 127
  fi
}

if grep -Eq '"signingConfigs"[[:space:]]*:[[:space:]]*\[\]' "$HARMONY_DIR/build-profile.json5"; then
  die "harmony/build-profile.json5 has no signingConfigs; configure local signing in DevEco Studio first (do not commit signing material)"
fi

cd "$HARMONY_DIR"
log "HarmonyOS: ohpm install --all"
run_dev_tool ohpm install --all

log "HarmonyOS: assembleHap (release, signed)"
run_dev_tool hvigorw --mode module -p module=entry@default -p product=default -p buildMode=release assembleHap --no-daemon

ANDROID_DEBUG_APK="$ANDROID_DIR/app/build/outputs/apk/debug/app-debug.apk"
ANDROID_RELEASE_APK="$ANDROID_DIR/app/build/outputs/apk/release/app-release.apk"
HARMONY_SIGNED_HAP="$HARMONY_DIR/entry/build/default/outputs/default/entry-default-signed.hap"

[ -f "$ANDROID_DEBUG_APK" ] || die "missing Android debug APK: $ANDROID_DEBUG_APK"
[ -f "$ANDROID_RELEASE_APK" ] || die "missing Android release APK: $ANDROID_RELEASE_APK"
[ -f "$HARMONY_SIGNED_HAP" ] || die "missing signed HarmonyOS HAP: $HARMONY_SIGNED_HAP"

log "Staging artifacts in dist/"
rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

ARTIFACTS=(
  "logisim-evolution-mobile-${VERSION_NAME}-android-debug.apk"
  "logisim-evolution-mobile-${VERSION_NAME}-android-release.apk"
  "logisim-evolution-mobile-${VERSION_NAME}-harmonyos-signed.hap"
)
cp "$ANDROID_DEBUG_APK" "$DIST_DIR/${ARTIFACTS[0]}"
cp "$ANDROID_RELEASE_APK" "$DIST_DIR/${ARTIFACTS[1]}"
cp "$HARMONY_SIGNED_HAP" "$DIST_DIR/${ARTIFACTS[2]}"

LINT_REPORT="$(find "$ANDROID_DIR/app/build/reports" -maxdepth 1 -name 'lint-results*.html' 2>/dev/null | head -n1 || true)"
if [ -n "$LINT_REPORT" ] && [ -f "$LINT_REPORT" ]; then
  cp "$LINT_REPORT" "$DIST_DIR/logisim-evolution-mobile-${VERSION_NAME}-android-lint.html"
  ARTIFACTS+=("logisim-evolution-mobile-${VERSION_NAME}-android-lint.html")
fi

if command -v sha256sum >/dev/null 2>&1; then
  (cd "$DIST_DIR" && sha256sum "${ARTIFACTS[@]}" > SHA256SUMS)
elif command -v shasum >/dev/null 2>&1; then
  (cd "$DIST_DIR" && shasum -a 256 "${ARTIFACTS[@]}" > SHA256SUMS)
else
  die "sha256sum/shasum not found; cannot generate SHA256SUMS"
fi

log "Release artifacts"
ls -lh "$DIST_DIR"
printf '\nSHA256SUMS:\n'
cat "$DIST_DIR/SHA256SUMS"
printf '\nDone. Artifacts are in %s\n' "$DIST_DIR"
