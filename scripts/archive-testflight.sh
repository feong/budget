#!/bin/bash
# Archive Leave a Bite for TestFlight, locally or in CI.
# No Team ID, bundle prefix, or App Store Connect App ID is hardcoded here.
#
# Usage:
#   scripts/archive-testflight.sh           # archive + export a signed IPA
#   scripts/archive-testflight.sh --upload  # also re-export with destination=upload
#   scripts/archive-testflight.sh --check   # print environment readiness, do not build
#
# Required for archive/export:
#   Config/Local.xcconfig          BUNDLE_PREFIX and DEVELOPMENT_TEAM
#   APP_STORE_TEAM                 or DEVELOPMENT_TEAM in Local.xcconfig
#   APP_STORE_CONNECT_KEY_ID
#   APP_STORE_CONNECT_ISSUER_ID
#   APP_STORE_CONNECT_AUTH_KEY_PATH
#
# Optional:
#   MARKETING_VERSION              default: project.yml
#   CURRENT_PROJECT_VERSION        default: project.yml. With --upload the default is the next
#                                  free number, which needs APP_STORE_CONNECT_APP_ID
#   BUNDLE_PREFIX                  default: Local.xcconfig / Shared.xcconfig
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

UPLOAD=0
CHECK=0

usage() {
  sed -n '2,21p' "$0"
}

while [ $# -gt 0 ]; do
  case "$1" in
    --upload) UPLOAD=1 ;;
    --check) CHECK=1 ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
  shift
done

if [ "$UPLOAD" -eq 1 ] && [ "$CHECK" -eq 1 ]; then
  echo "Use either --upload or --check, not both." >&2
  exit 1
fi

log() { echo "$*" >&2; }

xcconfig_get() {
  local file="$1" key="$2"
  [ -f "$file" ] || return 0
  awk -F= -v k="$key" '
    $0 ~ "^[[:space:]]*" k "[[:space:]]*=" {
      sub(/^[^=]*=[[:space:]]*/, "", $0)
      sub(/[[:space:]]*\/\/.*$/, "", $0)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", $0)
      print
      exit
    }
  ' "$file"
}

yml_get() {
  local key="$1"
  python3 - "$key" <<'PY'
import pathlib, re, sys
key = sys.argv[1]
text = pathlib.Path("project.yml").read_text()
match = re.search(rf'(?m)^\s*{re.escape(key)}:\s*"([^"]+)"', text)
if not match:
    sys.exit(f"{key} not found in project.yml")
print(match.group(1))
PY
}

need_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required tool: $1" >&2
    return 1
  fi
}

status_line() {
  local label="$1" ok="$2" detail="${3:-}"
  if [ "$ok" = "1" ]; then
    printf '  [ok]   %s%s\n' "$label" "${detail:+ — $detail}"
  else
    printf '  [miss] %s%s\n' "$label" "${detail:+ — $detail}"
  fi
}

resolve_team() {
  if [ -n "${APP_STORE_TEAM:-}" ]; then
    printf '%s' "$APP_STORE_TEAM"
    return
  fi
  xcconfig_get Config/Local.xcconfig DEVELOPMENT_TEAM
}

resolve_prefix() {
  if [ -n "${BUNDLE_PREFIX:-}" ]; then
    printf '%s' "$BUNDLE_PREFIX"
    return
  fi
  local prefix
  prefix="$(xcconfig_get Config/Local.xcconfig BUNDLE_PREFIX)"
  if [ -n "$prefix" ]; then
    printf '%s' "$prefix"
    return
  fi
  xcconfig_get Config/Shared.xcconfig BUNDLE_PREFIX
}

check_source_entitlements() {
  local file
  for file in App/App.entitlements Widgets/Widgets.entitlements; do
    if [ ! -f "$file" ]; then
      echo "Missing entitlements file: $file" >&2
      return 1
    fi
    if ! grep -q 'com.apple.security.application-groups' "$file"; then
      echo "$file is missing the App Group entitlement key." >&2
      return 1
    fi
    if ! grep -q '\$(APP_GROUP)' "$file"; then
      echo "$file must keep \$(APP_GROUP) so the group expands from xcconfig." >&2
      return 1
    fi
  done
  if ! grep -q 'CODE_SIGN_ENTITLEMENTS: App/App.entitlements' project.yml; then
    echo "project.yml must keep CODE_SIGN_ENTITLEMENTS for LeaveABite." >&2
    return 1
  fi
  if ! grep -q 'CODE_SIGN_ENTITLEMENTS: Widgets/Widgets.entitlements' project.yml; then
    echo "project.yml must keep CODE_SIGN_ENTITLEMENTS for LeaveABiteWidgets." >&2
    return 1
  fi
  if ! grep -q 'APP_GROUP = group.\$(BUNDLE_PREFIX).leaveabite' Config/Shared.xcconfig; then
    echo "Config/Shared.xcconfig must define APP_GROUP = group.\$(BUNDLE_PREFIX).leaveabite." >&2
    return 1
  fi
}

plist_versions() {
  local plist="$1"
  local short build
  short="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")"
  build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")"
  printf '%s %s' "$short" "$build"
}

entitlements_groups() {
  local plist="$1"
  python3 - "$plist" <<'PY'
import plistlib, sys
path = sys.argv[1]
with open(path, "rb") as fh:
    data = plistlib.load(fh)
groups = data.get("com.apple.security.application-groups") or []
print("\n".join(groups))
PY
}

# -exportArchive takes entitlements only from the signature already in the archive, and this
# archive is unsigned. An ad-hoc signature carries them in; the export replaces it with the real one.
sign_with_entitlements() {
  local bundle="$1" source="$2"
  local expanded
  expanded="$ROOT/build/$(basename "$source")"
  sed "s/[$](APP_GROUP)/$EXPECTED_GROUP/g" "$source" >"$expanded"
  if grep -q '[$](' "$expanded"; then
    echo "$source uses a build setting that sign_with_entitlements does not fill in." >&2
    return 1
  fi
  codesign --force --sign - --entitlements "$expanded" "$bundle"
}

assert_group() {
  local plist="$1" expected="$2" label="$3"
  local groups
  groups="$(entitlements_groups "$plist")"
  if ! printf '%s\n' "$groups" | grep -qx "$expected"; then
    echo "$label is missing App Group $expected" >&2
    echo "Found groups:" >&2
    printf '%s\n' "$groups" >&2
    return 1
  fi
  if printf '%s\n' "$groups" | grep -q '\$('; then
    echo "$label still has an unexpanded App Group variable." >&2
    return 1
  fi
}

# The App Group the app and widget open at run time: Intents/ reads it from this Info.plist key.
assert_info_group() {
  local plist="$1" expected="$2" label="$3"
  local got
  got="$(/usr/libexec/PlistBuddy -c 'Print :AppGroup' "$plist")"
  if [ "$got" != "$expected" ]; then
    echo "$label opens App Group $got, expected $expected." >&2
    return 1
  fi
}

assert_versions() {
  local plist="$1" marketing="$2" build="$3" label="$4"
  local got_short got_build
  read -r got_short got_build <<<"$(plist_versions "$plist")"
  if [ "$got_short" != "$marketing" ] || [ "$got_build" != "$build" ]; then
    echo "$label version is $got_short ($got_build), expected $marketing ($build)." >&2
    return 1
  fi
}

write_export_plist() {
  local path="$1" team="$2" destination="$3"
  python3 - "$path" "$team" "$destination" <<'PY'
import plistlib, sys
path, team, destination = sys.argv[1:4]
plistlib.dump(
    {
        "method": "app-store-connect",
        "signingStyle": "automatic",
        "teamID": team,
        "destination": destination,
        "uploadSymbols": True,
        "manageAppVersionAndBuildNumber": False,
    },
    open(path, "wb"),
)
PY
}

run_export() {
  local destination="$1" export_path="$2" log_file="$3"
  mkdir -p "$export_path"
  write_export_plist "$EXPORT_PLIST" "$TEAM" "$destination"
  if ! xcodebuild -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportPath "$export_path" \
    -exportOptionsPlist "$EXPORT_PLIST" \
    -allowProvisioningUpdates \
    -authenticationKeyID "$APP_STORE_CONNECT_KEY_ID" \
    -authenticationKeyIssuerID "$APP_STORE_CONNECT_ISSUER_ID" \
    -authenticationKeyPath "$APP_STORE_CONNECT_AUTH_KEY_PATH" \
    >"$log_file" 2>&1
  then
    echo "xcodebuild -exportArchive failed ($destination). Last lines of $log_file:" >&2
    tail -40 "$log_file" >&2
    return 1
  fi
}

TEAM="$(resolve_team)"
PREFIX="$(resolve_prefix)"
MARKETING_VERSION="${MARKETING_VERSION:-$(yml_get MARKETING_VERSION)}"
BUILD_GIVEN="${CURRENT_PROJECT_VERSION:-}"
CURRENT_PROJECT_VERSION="${CURRENT_PROJECT_VERSION:-$(yml_get CURRENT_PROJECT_VERSION)}"
EXPECTED_GROUP=""
if [ -n "$PREFIX" ]; then
  EXPECTED_GROUP="group.${PREFIX}.leaveabite"
fi

READY=1

if [ "$CHECK" -eq 1 ]; then
  echo "Leave a Bite TestFlight environment"
  if [ -d /Applications/Xcode.app/Contents/Developer ]; then
    status_line "Xcode" 1 "$(/usr/bin/xcodebuild -version 2>/dev/null | tr '\n' ' ')"
  elif command -v xcodebuild >/dev/null 2>&1; then
    status_line "Xcode" 1 "$(xcodebuild -version 2>/dev/null | tr '\n' ' ')"
  else
    status_line "Xcode" 0 "xcodebuild not found"
    READY=0
  fi
  if command -v xcodegen >/dev/null 2>&1; then
    status_line "xcodegen" 1 "$(xcodegen --version 2>/dev/null || true)"
  else
    status_line "xcodegen" 0 "not on PATH"
    READY=0
  fi
  if command -v python3 >/dev/null 2>&1; then
    status_line "python3" 1
  else
    status_line "python3" 0
    READY=0
  fi
  if [ -f Config/Local.xcconfig ]; then
    status_line "Config/Local.xcconfig" 1
  else
    status_line "Config/Local.xcconfig" 0 "copy Config/Local.xcconfig.example and fill in your values"
    READY=0
  fi
  if [ -n "$TEAM" ]; then
    status_line "APP_STORE_TEAM / DEVELOPMENT_TEAM" 1 "set"
  else
    status_line "APP_STORE_TEAM / DEVELOPMENT_TEAM" 0
    READY=0
  fi
  if [ -n "$PREFIX" ]; then
    status_line "BUNDLE_PREFIX" 1 "set"
  else
    status_line "BUNDLE_PREFIX" 0
    READY=0
  fi
  if [ -n "${APP_STORE_CONNECT_KEY_ID:-}" ]; then
    status_line "APP_STORE_CONNECT_KEY_ID" 1 "set"
  else
    status_line "APP_STORE_CONNECT_KEY_ID" 0
    READY=0
  fi
  if [ -n "${APP_STORE_CONNECT_ISSUER_ID:-}" ]; then
    status_line "APP_STORE_CONNECT_ISSUER_ID" 1 "set"
  else
    status_line "APP_STORE_CONNECT_ISSUER_ID" 0
    READY=0
  fi
  if [ -n "${APP_STORE_CONNECT_AUTH_KEY_PATH:-}" ] && [ -f "${APP_STORE_CONNECT_AUTH_KEY_PATH}" ]; then
    status_line "APP_STORE_CONNECT_AUTH_KEY_PATH" 1 "file present"
  else
    status_line "APP_STORE_CONNECT_AUTH_KEY_PATH" 0 "path missing or file not found"
    READY=0
  fi
  if [ -n "${APP_STORE_CONNECT_APP_ID:-}" ]; then
    status_line "APP_STORE_CONNECT_APP_ID" 1 "set"
  else
    status_line "APP_STORE_CONNECT_APP_ID" 0 "only --upload needs it, to look up the next build number"
  fi
  if check_source_entitlements; then
    status_line "App Group entitlements" 1 "\$(APP_GROUP) / group.\$(BUNDLE_PREFIX).leaveabite"
  else
    status_line "App Group entitlements" 0
    READY=0
  fi
  status_line "MARKETING_VERSION" 1 "$MARKETING_VERSION"
  status_line "CURRENT_PROJECT_VERSION" 1 "$CURRENT_PROJECT_VERSION"
  if [ "$READY" -eq 1 ]; then
    echo "Ready to archive."
    exit 0
  fi
  echo "Not ready to archive."
  exit 1
fi

if [ -d /Applications/Xcode.app/Contents/Developer ]; then
  export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
fi

need_cmd xcodebuild
need_cmd xcodegen
need_cmd python3
need_cmd unzip

if [ ! -f Config/Local.xcconfig ]; then
  echo "Missing Config/Local.xcconfig. Copy Config/Local.xcconfig.example and fill in your team and prefix." >&2
  exit 1
fi
if [ -z "$TEAM" ]; then
  echo "Set APP_STORE_TEAM or DEVELOPMENT_TEAM in Config/Local.xcconfig." >&2
  exit 1
fi
if [ -z "$PREFIX" ]; then
  echo "Set BUNDLE_PREFIX in the environment or Config/Local.xcconfig." >&2
  exit 1
fi
if [ -z "${APP_STORE_CONNECT_KEY_ID:-}" ] || [ -z "${APP_STORE_CONNECT_ISSUER_ID:-}" ] || [ -z "${APP_STORE_CONNECT_AUTH_KEY_PATH:-}" ]; then
  echo "Set APP_STORE_CONNECT_KEY_ID, APP_STORE_CONNECT_ISSUER_ID, and APP_STORE_CONNECT_AUTH_KEY_PATH." >&2
  exit 1
fi
if [ ! -f "$APP_STORE_CONNECT_AUTH_KEY_PATH" ]; then
  echo "APP_STORE_CONNECT_AUTH_KEY_PATH does not point to a file." >&2
  exit 1
fi
if [ "$UPLOAD" -eq 1 ] && [ -z "$BUILD_GIVEN" ] && [ -z "${APP_STORE_CONNECT_APP_ID:-}" ]; then
  echo "Set APP_STORE_CONNECT_APP_ID so --upload can look up the next build number, or set CURRENT_PROJECT_VERSION." >&2
  exit 1
fi

check_source_entitlements

# Apple refuses a build number it already has, and the one in project.yml stays the same.
if [ "$UPLOAD" -eq 1 ] && [ -z "$BUILD_GIVEN" ]; then
  log "Looking up the next build number…"
  CURRENT_PROJECT_VERSION="$(MARKETING_VERSION="$MARKETING_VERSION" \
    python3 scripts/next-testflight-build.py --fallback "$CURRENT_PROJECT_VERSION")"
fi

export APP_STORE_TEAM="$TEAM"

log "Generating Xcode project…"
xcodegen generate >/dev/null

mkdir -p build
ARCHIVE_PATH="$ROOT/build/LeaveABite.xcarchive"
EXPORT_DIR="$ROOT/build/export"
UPLOAD_DIR="$ROOT/build/export-upload"
EXPORT_PLIST="$ROOT/build/ExportOptions.plist"
ARCHIVE_LOG="$ROOT/build/archive-testflight.log"
EXPORT_LOG="$ROOT/build/export-testflight.log"
UPLOAD_LOG="$ROOT/build/upload-testflight.log"

rm -rf "$ARCHIVE_PATH" "$EXPORT_DIR" "$UPLOAD_DIR"

log "Archiving LeaveABite $MARKETING_VERSION ($CURRENT_PROJECT_VERSION) unsigned…"
# Unsigned archive: do not pass CODE_SIGN_IDENTITY. A global identity breaks the
# local SwiftPM package BiteKit. sign_with_entitlements adds the entitlements below.
# BUNDLE_PREFIX has to be on the command line: the xcconfig files win over the environment.
if ! xcodebuild archive \
  -project LeaveABite.xcodeproj \
  -scheme LeaveABite \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "$ARCHIVE_PATH" \
  -derivedDataPath "$ROOT/build/DerivedData-archive" \
  MARKETING_VERSION="$MARKETING_VERSION" \
  CURRENT_PROJECT_VERSION="$CURRENT_PROJECT_VERSION" \
  BUNDLE_PREFIX="$PREFIX" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  >"$ARCHIVE_LOG" 2>&1
then
  echo "Archive failed. Last lines of $ARCHIVE_LOG:" >&2
  tail -40 "$ARCHIVE_LOG" >&2
  exit 1
fi

APP_ARCHIVE="$ARCHIVE_PATH/Products/Applications/LeaveABite.app"
WIDGET_ARCHIVE="$APP_ARCHIVE/PlugIns/LeaveABiteWidgets.appex"
if [ ! -d "$APP_ARCHIVE" ] || [ ! -d "$WIDGET_ARCHIVE" ]; then
  echo "Archive is missing LeaveABite.app or LeaveABiteWidgets.appex." >&2
  exit 1
fi

assert_versions "$APP_ARCHIVE/Info.plist" "$MARKETING_VERSION" "$CURRENT_PROJECT_VERSION" "LeaveABite archive"
assert_versions "$WIDGET_ARCHIVE/Info.plist" "$MARKETING_VERSION" "$CURRENT_PROJECT_VERSION" "LeaveABiteWidgets archive"

assert_info_group "$APP_ARCHIVE/Info.plist" "$EXPECTED_GROUP" "LeaveABite archive"
assert_info_group "$WIDGET_ARCHIVE/Info.plist" "$EXPECTED_GROUP" "LeaveABiteWidgets archive"

log "Adding entitlements to the unsigned archive…"
# The widget goes first: signing the app seals what is inside it.
sign_with_entitlements "$WIDGET_ARCHIVE" Widgets/Widgets.entitlements
sign_with_entitlements "$APP_ARCHIVE" App/App.entitlements

log "Exporting signed IPA…"
run_export export "$EXPORT_DIR" "$EXPORT_LOG"

IPA=""
for candidate in "$EXPORT_DIR"/*.ipa; do
  if [ -f "$candidate" ]; then
    IPA="$candidate"
    break
  fi
done
if [ -z "$IPA" ] || [ ! -f "$IPA" ]; then
  echo "Export finished but no IPA was written to $EXPORT_DIR." >&2
  exit 1
fi

UNPACK="$ROOT/build/ipa-check"
rm -rf "$UNPACK"
mkdir -p "$UNPACK"
unzip -q "$IPA" -d "$UNPACK"
EXPORTED_APP="$UNPACK/Payload/LeaveABite.app"
EXPORTED_WIDGET="$EXPORTED_APP/PlugIns/LeaveABiteWidgets.appex"
if [ ! -d "$EXPORTED_APP" ] || [ ! -d "$EXPORTED_WIDGET" ]; then
  echo "Exported IPA is missing the app or widget." >&2
  exit 1
fi

assert_versions "$EXPORTED_APP/Info.plist" "$MARKETING_VERSION" "$CURRENT_PROJECT_VERSION" "LeaveABite IPA"
assert_versions "$EXPORTED_WIDGET/Info.plist" "$MARKETING_VERSION" "$CURRENT_PROJECT_VERSION" "LeaveABiteWidgets IPA"

APP_ENTS="$ROOT/build/LeaveABite.entitlements.plist"
WIDGET_ENTS="$ROOT/build/LeaveABiteWidgets.entitlements.plist"
dump_entitlements() {
  local bundle="$1" out="$2"
  if codesign -d --entitlements :- --xml "$bundle" >"$out" 2>/dev/null; then
    :
  else
    codesign -d --entitlements :- "$bundle" >"$out" 2>/dev/null
  fi
  if ! python3 -c 'import plistlib,sys; plistlib.load(open(sys.argv[1],"rb"))' "$out" >/dev/null 2>&1; then
    plutil -convert xml1 "$out" >/dev/null
  fi
}
dump_entitlements "$EXPORTED_APP" "$APP_ENTS"
dump_entitlements "$EXPORTED_WIDGET" "$WIDGET_ENTS"
assert_group "$APP_ENTS" "$EXPECTED_GROUP" "LeaveABite IPA"
assert_group "$WIDGET_ENTS" "$EXPECTED_GROUP" "LeaveABiteWidgets IPA"
log "App Group $EXPECTED_GROUP is present on the app and widget after re-signing."

if [ "$UPLOAD" -eq 1 ]; then
  log "Re-exporting with destination=upload for TestFlight processing…"
  run_export upload "$UPLOAD_DIR" "$UPLOAD_LOG"
  log "Upload submitted to App Store Connect. TestFlight processing continues on Apple's side."
  log "This script does not submit for App Store review or change testers or groups."
fi

echo "$IPA"
