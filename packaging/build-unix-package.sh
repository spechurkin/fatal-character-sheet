#!/usr/bin/env bash
set -euo pipefail

# Builds Linux (.deb/.rpm) or macOS (.dmg) native bundles for F.A.T.A.L. Character Sheet.
# Usage: packaging/build-unix-package.sh <deb|rpm|dmg> <x64|arm64> [version]

PKG_TYPE="${1:-}"
ARCH="${2:-}"
VERSION="${3:-}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

if [[ -z "$VERSION" ]]; then
  VERSION="$(tr -d '[:space:]' < "${REPO_ROOT}/VERSION")"
fi
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Version must match MAJOR.MINOR.PATCH (got '${VERSION}')" >&2
  exit 1
fi
if [[ "$PKG_TYPE" != "deb" && "$PKG_TYPE" != "rpm" && "$PKG_TYPE" != "dmg" ]]; then
  echo "Unsupported package type '${PKG_TYPE}' (expected deb, rpm, or dmg)" >&2
  exit 1
fi
if [[ "$ARCH" != "x64" && "$ARCH" != "arm64" ]]; then
  echo "Unsupported arch '${ARCH}' (expected x64 or arm64)" >&2
  exit 1
fi

: "${JAVA_HOME:?JAVA_HOME must point to JDK 25}"
CACHE_DIR="${CACHE_DIR:-${REPO_ROOT}/.tools/packaging-cache}"
OUT_DIR="${OUT_DIR:-${REPO_ROOT}/dist}"
STAGE_ROOT="${REPO_ROOT}/build/installer-unix"
APP_NAME="FATAL Character Sheet"
LINUX_PKG_NAME="fatal-character-sheet"

mkdir -p "$CACHE_DIR" "$OUT_DIR"
rm -rf "$STAGE_ROOT"
mkdir -p "${STAGE_ROOT}/classes" "${STAGE_ROOT}/input/payload" "${STAGE_ROOT}/gem"

sha1_check() {
  local file="$1" expected="$2" actual
  if command -v sha1sum >/dev/null 2>&1; then
    actual="$(sha1sum "$file" | awk '{print $1}')"
  else
    actual="$(shasum -a 1 "$file" | awk '{print $1}')"
  fi
  [[ "$actual" == "$expected" ]]
}

sha256_of() {
  local file="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$file" | awk '{print $1}'
  else
    shasum -a 256 "$file" | awk '{print $1}'
  fi
}

fetch_verified() {
  local url="$1" dest="$2" alg="$3" expected="$4"
  if [[ -f "$dest" ]]; then
    if [[ "$alg" == "sha1" ]] && sha1_check "$dest" "$expected"; then
      return 0
    fi
    if [[ "$alg" == "sha256" ]] && [[ "$(sha256_of "$dest")" == "$expected" ]]; then
      return 0
    fi
    rm -f "$dest"
  fi
  echo "Downloading $(basename "$dest")..."
  curl --fail --location --retry 3 --silent --show-error -o "$dest" "$url"
  if [[ "$alg" == "sha1" ]] && ! sha1_check "$dest" "$expected"; then
    rm -f "$dest"
    echo "SHA-1 mismatch for ${dest}" >&2
    exit 1
  fi
  if [[ "$alg" == "sha256" ]] && [[ "$(sha256_of "$dest")" != "$expected" ]]; then
    rm -f "$dest"
    echo "SHA-256 mismatch for ${dest}" >&2
    exit 1
  fi
}

case "${PKG_TYPE}:${ARCH}" in
  deb:x64|rpm:x64)
    JFX_CLASSIFIER="linux"
    JFX_SHAS=(
      "javafx-base:91c8132acb9a3180b876370a34d87a447d314449"
      "javafx-graphics:b8d29f07512797114ead3f2206650d9b7e6aff15"
      "javafx-controls:27681ec0f2e180a8222446550780053636d55bf0"
      "javafx-fxml:f286e709002a289fab2ccbac4e14c4267da0a892"
      "javafx-media:f34e52480f3e028d7747fb7253e01ade737052f7"
    )
    ;;
  deb:arm64|rpm:arm64)
    JFX_CLASSIFIER="linux-aarch64"
    JFX_SHAS=(
      "javafx-base:3c19dfe6c994bcef13b884bda3869eda18478062"
      "javafx-graphics:3f69f248e260152912a20d2bcaa7de2b714ce404"
      "javafx-controls:73c9d67619b1d809d208dba2c8f652726bd73d9c"
      "javafx-fxml:42493f9354b9e23e259bcbe131ca62235ac9c269"
      "javafx-media:dee4f2c71230838685be8b01b0d13b28072f1c59"
    )
    ;;
  dmg:x64)
    JFX_CLASSIFIER="mac"
    JFX_SHAS=(
      "javafx-base:d237f3a3ebc039edb4adf38ecceb001b3f51d73a"
      "javafx-graphics:a2e05c9e3a78a6570412eb57299717b60440021a"
      "javafx-controls:13e3a70d69a1c39c15cab2d283413e74ece6835b"
      "javafx-fxml:9de22100f886fe6d5769778dd7a19317769b1f7c"
      "javafx-media:6fc4ce2002ec50196e5c747e4916059d07232b1a"
    )
    ;;
  dmg:arm64)
    JFX_CLASSIFIER="mac-aarch64"
    JFX_SHAS=(
      "javafx-base:1089fbf456ee109203dc246d0bdecf743f814cf9"
      "javafx-graphics:d3b6c34e0537444cae2cb60b1cd366c387e56246"
      "javafx-controls:63d3a2e8bc85355d196724959790d85564e999b4"
      "javafx-fxml:6ac9efc649a5290dde2e4781d80fe9714525f8ac"
      "javafx-media:9a00db93a8111b166133c1cfb897aaef4b5ad6b9"
    )
    ;;
esac

JRUBY_JAR="${CACHE_DIR}/jruby-complete-10.1.3.0.jar"
fetch_verified \
  "https://repo1.maven.org/maven2/org/jruby/jruby-complete/10.1.3.0/jruby-complete-10.1.3.0.jar" \
  "$JRUBY_JAR" sha1 "b9d5600bd1bfe9f6cfc467b92d1b4b8943fe9b97"

JAR_FILES=("$JRUBY_JAR")
for entry in "${JFX_SHAS[@]}"; do
  mod="${entry%%:*}"
  sha="${entry##*:}"
  jar_name="${mod}-25.0.4-${JFX_CLASSIFIER}.jar"
  dest="${CACHE_DIR}/${jar_name}"
  fetch_verified \
    "https://repo1.maven.org/maven2/org/openjfx/${mod}/25.0.4/${jar_name}" \
    "$dest" sha1 "$sha"
  JAR_FILES+=("$dest")
done

COMMON_JARS=(
  "pdfbox-3.0.8.jar:https://repo1.maven.org/maven2/org/apache/pdfbox/pdfbox/3.0.8/pdfbox-3.0.8.jar:c5d8c0b56aa156d64283f07729215a9938be2e69"
  "fontbox-3.0.8.jar:https://repo1.maven.org/maven2/org/apache/pdfbox/fontbox/3.0.8/fontbox-3.0.8.jar:e9f4225dc564b212ecdc31d1574f2d0c1dc3ad30"
  "pdfbox-io-3.0.8.jar:https://repo1.maven.org/maven2/org/apache/pdfbox/pdfbox-io/3.0.8/pdfbox-io-3.0.8.jar:0953f459ebc08048b75afc3e823aea2e0466a01b"
  "commons-logging-1.3.5.jar:https://repo1.maven.org/maven2/commons-logging/commons-logging/1.3.5/commons-logging-1.3.5.jar:a3fcc5d3c29b2b03433aa2d2f2d2c1b1638924a1"
)
for item in "${COMMON_JARS[@]}"; do
  name="${item%%:*}"
  rest="${item#*:}"
  url="${rest%:*}"
  sha="${rest##*:}"
  dest="${CACHE_DIR}/${name}"
  fetch_verified "$url" "$dest" sha1 "$sha"
  JAR_FILES+=("$dest")
done

GEM_PATH="${CACHE_DIR}/jrubyfx-2.0.0-java.gem"
fetch_verified \
  "https://rubygems.org/downloads/jrubyfx-2.0.0-java.gem" \
  "$GEM_PATH" sha256 "e42e795a365175238ed5e95f642851af479295f4729318849486e6f95333a91e"
tar -xf "$GEM_PATH" -C "${STAGE_ROOT}/gem"
mkdir -p "${STAGE_ROOT}/gem/data"
tar -xf "${STAGE_ROOT}/gem/data.tar.gz" -C "${STAGE_ROOT}/gem/data"

"${JAVA_HOME}/bin/javac" --release 25 -encoding UTF-8 -cp "$JRUBY_JAR" -d "${STAGE_ROOT}/classes" "${SCRIPT_DIR}/launcher/FatalLauncher.java"
"${JAVA_HOME}/bin/jar" --create --file "${STAGE_ROOT}/input/fatal-launcher.jar" --main-class FatalLauncher -C "${STAGE_ROOT}/classes" .

for jf in "${JAR_FILES[@]}"; do
  cp "$jf" "${STAGE_ROOT}/input/$(basename "$jf")"
done
for d in bin lib data locales assets; do
  cp -R "${REPO_ROOT}/${d}" "${STAGE_ROOT}/input/payload/${d}"
done
mkdir -p "${STAGE_ROOT}/input/payload/source"
for sheet in "F.A.T.A.L. - Character Sheet.pdf" "F.A.T.A.L. - Character Sheet (RU).pdf"; do
  sheet_src="${REPO_ROOT}/source/${sheet}"
  if [[ ! -f "$sheet_src" ]]; then
    echo "Missing required character sheet PDF: ${sheet_src}" >&2
    exit 1
  fi
  cp "$sheet_src" "${STAGE_ROOT}/input/payload/source/${sheet}"
done
mkdir -p "${STAGE_ROOT}/input/payload/gems/jrubyfx-2.0.0-java"
cp -R "${STAGE_ROOT}/gem/data/lib" "${STAGE_ROOT}/input/payload/gems/jrubyfx-2.0.0-java/lib"

MODULES="java.base,java.desktop,java.instrument,java.logging,java.management,java.naming,java.net.http,java.scripting,java.security.jgss,java.sql,java.xml,jdk.charsets,jdk.crypto.ec,jdk.unsupported,jdk.zipfs"
"${JAVA_HOME}/bin/jlink" \
  --add-modules "$MODULES" \
  --strip-debug \
  --no-man-pages \
  --no-header-files \
  --compress=zip-6 \
  --output "${STAGE_ROOT}/runtime"

APP_IMAGE_OUT="${OUT_DIR}/app-image"
rm -rf "$APP_IMAGE_OUT"
mkdir -p "$APP_IMAGE_OUT"

if [[ "$PKG_TYPE" == "dmg" ]]; then
  ICON_PATH="${MACOS_ICON_PATH:?MACOS_ICON_PATH must point to AppIcon.icns}"
  DMG_BG="${MACOS_DMG_BG:?MACOS_DMG_BG must point to dmg-background.tiff}"
  "${JAVA_HOME}/bin/jpackage" \
    --type app-image \
    --name "$APP_NAME" \
    --app-version "$VERSION" \
    --vendor "F.A.T.A.L. Character Sheet Contributors" \
    --description "F.A.T.A.L. 2e Character and Campaign Workspace" \
    --input "${STAGE_ROOT}/input" \
    --main-jar fatal-launcher.jar \
    --main-class FatalLauncher \
    --runtime-image "${STAGE_ROOT}/runtime" \
    --icon "$ICON_PATH" \
    --mac-package-identifier "io.fatal.charactersheet" \
    --java-options "--enable-native-access=ALL-UNNAMED" \
    --java-options "-Dfile.encoding=UTF-8" \
    --dest "$APP_IMAGE_OUT"

  BUNDLE_DIR="${APP_IMAGE_OUT}/${APP_NAME}.app"
  SMOKE_OUT="$("${BUNDLE_DIR}/Contents/runtime/Contents/Home/bin/java" \
    --enable-native-access=ALL-UNNAMED -Dfile.encoding=UTF-8 \
    -cp "${BUNDLE_DIR}/Contents/app/*" FatalLauncher --smoke-check 2>&1)" || {
      echo "$SMOKE_OUT" >&2
      exit 1
    }
  grep -q 'FATAL_PACKAGED_SMOKE_OK' <<< "$SMOKE_OUT"

  DMG_NAME="FATAL.Character.Sheet-${VERSION}-macos-${ARCH}.dmg"
  DMG_OUT="${OUT_DIR}/installer/${DMG_NAME}"
  rm -rf "${OUT_DIR}/installer"
  mkdir -p "${OUT_DIR}/installer"
  create-dmg \
    --volname "$APP_NAME" \
    --volicon "$ICON_PATH" \
    --background "$DMG_BG" \
    --window-size 660 400 \
    --icon-size 112 \
    --icon "${APP_NAME}.app" 190 220 \
    --app-drop-link 470 220 \
    --hide-extension "${APP_NAME}.app" \
    --no-internet-enable \
    "$DMG_OUT" \
    "$APP_IMAGE_OUT"
  echo "$(sha256_of "$DMG_OUT")  ${DMG_NAME}" > "${DMG_OUT}.sha256"
  echo "DMG ready: ${DMG_OUT}"
else
  ICON_PATH="${REPO_ROOT}/packaging/installer/linux/linux-icon.png"
  "${JAVA_HOME}/bin/jpackage" \
    --type app-image \
    --name "$APP_NAME" \
    --app-version "$VERSION" \
    --vendor "F.A.T.A.L. Character Sheet Contributors" \
    --description "F.A.T.A.L. 2e Character and Campaign Workspace" \
    --input "${STAGE_ROOT}/input" \
    --main-jar fatal-launcher.jar \
    --main-class FatalLauncher \
    --runtime-image "${STAGE_ROOT}/runtime" \
    --icon "$ICON_PATH" \
    --java-options "--enable-native-access=ALL-UNNAMED" \
    --java-options "-Dfile.encoding=UTF-8" \
    --dest "$APP_IMAGE_OUT"

  BUNDLE_DIR="${APP_IMAGE_OUT}/${APP_NAME}"
  # Headless Linux runners lack X11, so run smoke-check under xvfb-run when available.
  SMOKE_CMD=("${BUNDLE_DIR}/lib/runtime/bin/java" --enable-native-access=ALL-UNNAMED -Dfile.encoding=UTF-8 -cp "${BUNDLE_DIR}/lib/app/*" FatalLauncher --smoke-check)
  if command -v xvfb-run >/dev/null 2>&1; then
    SMOKE_CMD=(xvfb-run --auto-servernum "${SMOKE_CMD[@]}")
  fi
  SMOKE_OUT="$("${SMOKE_CMD[@]}" 2>&1)" || {
    echo "$SMOKE_OUT" >&2
    exit 1
  }
  grep -q 'FATAL_PACKAGED_SMOKE_OK' <<< "$SMOKE_OUT"

  PKG_OUT_DIR="${OUT_DIR}/installer"
  rm -rf "$PKG_OUT_DIR"
  mkdir -p "$PKG_OUT_DIR"
  EXTRA_ARGS=()
  if [[ "$PKG_TYPE" == "deb" ]]; then
    EXTRA_ARGS+=(--linux-deb-maintainer "pechurkins@gmail.com")
  fi
  "${JAVA_HOME}/bin/jpackage" \
    --type "$PKG_TYPE" \
    --name "$APP_NAME" \
    --app-version "$VERSION" \
    --vendor "F.A.T.A.L. Character Sheet Contributors" \
    --description "F.A.T.A.L. 2e Character and Campaign Workspace" \
    --app-image "$BUNDLE_DIR" \
    --icon "$ICON_PATH" \
    --linux-package-name "$LINUX_PKG_NAME" \
    --linux-menu-group "Games" \
    --linux-shortcut \
    "${EXTRA_ARGS[@]}" \
    --dest "$PKG_OUT_DIR"

  PKG_FILE="$(find "$PKG_OUT_DIR" -maxdepth 1 -type f -name "*.${PKG_TYPE}" | head -n 1)"
  if [[ -z "$PKG_FILE" ]]; then
    echo "No .${PKG_TYPE} produced in ${PKG_OUT_DIR}" >&2
    exit 1
  fi
  PKG_BASE="$(basename "$PKG_FILE")"
  echo "$(sha256_of "$PKG_FILE")  ${PKG_BASE}" > "${PKG_FILE}.sha256"
  echo "Package ready: ${PKG_FILE}"
fi
