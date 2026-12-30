#!/usr/bin/env bash
set -euo pipefail

# Automated Over-the-Air (OTA) iOS build, version bump, and Tailscale Serve script.
# Builds ./build/ota/export/{<AppName>.ipa,manifest.plist,index.html} and serves /ota over HTTPS.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

NO_BUMP=false
DRY_RUN=false
BACKGROUND_SERVE=false
SERVE_ONLY=false
STOP_SERVE=false
SKIP_HTTPS_CHECK=false
OVERRIDE_METHOD=""
OVERRIDE_SCHEME=""
CONFIGURATION="Release"
OTA_PORT="8787"

usage() {
  cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Automated OTA iOS archive, export, build-number bump, and Tailscale HTTPS serve.

Options:
  --no-bump                 Skip incrementing CURRENT_PROJECT_VERSION / CFBundleVersion
  --dry-run                 Inspect project, signing, build number, and Tailscale without modifying files
  --bg                      Run local server and 'tailscale serve' in the background
  --serve-only              Skip version bump, archive, and export; serve existing ./build/ota/export/
  --stop                    Stop background OTA server and clear Tailscale Serve /ota route
  --port <port>             Localhost HTTP port behind Tailscale Serve (default: 8787)
  --method <development|ad-hoc>
                            Override auto-detected ExportOptions signing method
  --scheme <name>           Override auto-detected Xcode scheme
  --configuration <cfg>     Build configuration (default: Release)
  --skip-https-check        Proceed even if Tailscale CertDomains appears empty
  -h, --help                Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-bump)
      NO_BUMP=true
      shift
      ;;
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    --bg)
      BACKGROUND_SERVE=true
      shift
      ;;
    --serve-only)
      SERVE_ONLY=true
      shift
      ;;
    --stop)
      STOP_SERVE=true
      shift
      ;;
    --port)
      [[ $# -ge 2 ]] || { echo "Error: --port requires a port number" >&2; exit 1; }
      [[ "$2" =~ ^[0-9]+$ ]] || { echo "Error: --port must be numeric (got '$2')" >&2; exit 1; }
      OTA_PORT="$2"
      shift 2
      ;;
    --skip-https-check)
      SKIP_HTTPS_CHECK=true
      shift
      ;;
    --method)
      [[ $# -ge 2 ]] || { echo "Error: --method requires an argument (development or ad-hoc)" >&2; exit 1; }
      OVERRIDE_METHOD="$2"
      if [[ "$OVERRIDE_METHOD" != "development" && "$OVERRIDE_METHOD" != "ad-hoc" ]]; then
        echo "Error: --method must be 'development' or 'ad-hoc' (got '$OVERRIDE_METHOD')" >&2
        exit 1
      fi
      shift 2
      ;;
    --scheme)
      [[ $# -ge 2 ]] || { echo "Error: --scheme requires an argument" >&2; exit 1; }
      OVERRIDE_SCHEME="$2"
      shift 2
      ;;
    --configuration)
      [[ $# -ge 2 ]] || { echo "Error: --configuration requires an argument" >&2; exit 1; }
      CONFIGURATION="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: Unknown option '$1'" >&2
      usage >&2
      exit 1
      ;;
  esac
done

# Ensure Xcode developer directory is used if CommandLineTools is active
if [[ -z "${DEVELOPER_DIR:-}" ]]; then
  ACTIVE_DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
  if [[ "$ACTIVE_DEV_DIR" == *"CommandLineTools"* ]] && [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
  fi
fi

for tool in xcodebuild plutil python3 tailscale security; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "Error: Required tool '$tool' not found on PATH." >&2
    exit 1
  fi
done
if [[ ! -x /usr/libexec/PlistBuddy ]]; then
  echo "Error: /usr/libexec/PlistBuddy not found." >&2
  exit 1
fi

cd "$REPO_ROOT"

OTA_BUILD_DIR="$REPO_ROOT/build/ota"
SERVER_PID_FILE="$OTA_BUILD_DIR/server.pid"
SERVER_LOG_FILE="$OTA_BUILD_DIR/server.log"

stop_existing_server() {
  if [[ -f "$SERVER_PID_FILE" ]]; then
    local old_pid
    old_pid="$(tr -d '[:space:]' < "$SERVER_PID_FILE" || true)"
    if [[ "$old_pid" =~ ^[0-9]+$ ]] && kill -0 "$old_pid" >/dev/null 2>&1; then
      kill "$old_pid" >/dev/null 2>&1 || true
      for _ in 1 2 3 4 5; do
        kill -0 "$old_pid" >/dev/null 2>&1 || break
        sleep 0.2
      done
      kill -9 "$old_pid" >/dev/null 2>&1 || true
      echo "Stopped local OTA HTTP server (PID $old_pid)."
    fi
    rm -f "$SERVER_PID_FILE"
  fi
}

if [[ "$STOP_SERVE" == true ]]; then
  stop_existing_server
  tailscale serve --https=443 --set-path /ota off >/dev/null 2>&1 || tailscale serve reset >/dev/null 2>&1 || true
  echo "Tailscale Serve OTA stopped."
  exit 0
fi

# 1. Locate .xcworkspace or .xcodeproj in root directory
WORKSPACE_PATH="$(find "$REPO_ROOT" -maxdepth 1 -name "*.xcworkspace" ! -name "*.xcodeproj" | head -n 1 || true)"
PROJECT_PATH="$(find "$REPO_ROOT" -maxdepth 1 -name "*.xcodeproj" | head -n 1 || true)"

if [[ -n "$WORKSPACE_PATH" ]]; then
  XCODE_FLAG="-workspace"
  XCODE_CONTAINER="$WORKSPACE_PATH"
  CONTAINER_BASENAME="$(basename "$WORKSPACE_PATH" .xcworkspace)"
elif [[ -n "$PROJECT_PATH" ]]; then
  XCODE_FLAG="-project"
  XCODE_CONTAINER="$PROJECT_PATH"
  CONTAINER_BASENAME="$(basename "$PROJECT_PATH" .xcodeproj)"
else
  echo "Error: No .xcworkspace or .xcodeproj found in $REPO_ROOT" >&2
  exit 1
fi

PBXPROJ_PATH="${PROJECT_PATH:+$PROJECT_PATH/project.pbxproj}"

# Detect primary iOS scheme
if [[ -n "$OVERRIDE_SCHEME" ]]; then
  SCHEME="$OVERRIDE_SCHEME"
else
  SCHEME="$(python3 - "$XCODE_FLAG" "$XCODE_CONTAINER" "$CONTAINER_BASENAME" <<'PY'
import json, subprocess, sys
flag, container, preferred = sys.argv[1:4]
res = subprocess.run(
    ["xcodebuild", flag, container, "-list", "-json"],
    capture_output=True, text=True, check=True
)
data = json.loads(res.stdout)
schemes = (data.get("workspace") or data.get("project") or {}).get("schemes", [])
if preferred in schemes:
    print(preferred)
elif schemes:
    non_ext = [s for s in schemes if "widget" not in s.lower() and "extension" not in s.lower()]
    print(non_ext[0] if non_ext else schemes[0])
PY
)"
fi

if [[ -z "$SCHEME" ]]; then
  echo "Error: Could not determine Xcode scheme." >&2
  exit 1
fi

# Extract build settings cleanly
BUILD_SETTINGS="$(xcodebuild "$XCODE_FLAG" "$XCODE_CONTAINER" -scheme "$SCHEME" -configuration "$CONFIGURATION" -showBuildSettings 2>/dev/null)"

extract_setting() {
  local key="$1"
  printf '%s\n' "$BUILD_SETTINGS" | awk -F ' = ' -v k="$key" '$1 ~ "^[[:space:]]*" k "$" { sub(/^[[:space:]]+/, "", $2); print $2; exit }'
}

APP_NAME="$(extract_setting PRODUCT_NAME)"
APP_NAME="${APP_NAME:-$SCHEME}"
BUNDLE_ID="$(extract_setting PRODUCT_BUNDLE_IDENTIFIER)"
MARKETING_VERSION="$(extract_setting MARKETING_VERSION)"
MARKETING_VERSION="${MARKETING_VERSION:-1.0}"
PBX_BUILD_NUMBER="$(extract_setting CURRENT_PROJECT_VERSION)"
TEAM_ID="$(extract_setting DEVELOPMENT_TEAM)"
GEN_INFOPLIST="$(extract_setting GENERATE_INFOPLIST_FILE)"
PRIMARY_INFOPLIST_REL="$(extract_setting INFOPLIST_FILE)"

# Discover all Info.plist files referenced by targets in project.pbxproj
INFOPLISTS=()
if [[ -n "$PBXPROJ_PATH" && -f "$PBXPROJ_PATH" ]]; then
  while IFS= read -r plist_rel; do
    [[ -n "$plist_rel" && -f "$REPO_ROOT/$plist_rel" ]] && INFOPLISTS+=("$REPO_ROOT/$plist_rel")
  done < <(python3 - "$PBXPROJ_PATH" <<'PY'
import re, sys
text = open(sys.argv[1], encoding="utf-8").read()
seen = set()
for m in re.finditer(r'INFOPLIST_FILE\s*=\s*"?([^";\n]+)"?;', text):
    p = m.group(1).strip()
    if p and p not in seen:
        seen.add(p)
        print(p)
PY
)
fi

PRIMARY_INFOPLIST=""
if [[ -n "$PRIMARY_INFOPLIST_REL" && -f "$REPO_ROOT/$PRIMARY_INFOPLIST_REL" ]]; then
  PRIMARY_INFOPLIST="$REPO_ROOT/$PRIMARY_INFOPLIST_REL"
fi

DISPLAY_NAME="$APP_NAME"
PLIST_BUILD_NUMBER=""
PLIST_HAS_HARDCODED_VERSION=false
if [[ -n "$PRIMARY_INFOPLIST" ]]; then
  RAW_DISPLAY="$(/usr/libexec/PlistBuddy -c "Print :CFBundleDisplayName" "$PRIMARY_INFOPLIST" 2>/dev/null || true)"
  if [[ -n "$RAW_DISPLAY" && "$RAW_DISPLAY" != *'$('* ]]; then
    DISPLAY_NAME="$RAW_DISPLAY"
  fi
  RAW_PLIST_VER="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$PRIMARY_INFOPLIST" 2>/dev/null || true)"
  if [[ -n "$RAW_PLIST_VER" && "$RAW_PLIST_VER" != *'$('* ]]; then
    PLIST_HAS_HARDCODED_VERSION=true
    if [[ "$RAW_PLIST_VER" =~ ^[0-9]+$ ]]; then
      PLIST_BUILD_NUMBER="$RAW_PLIST_VER"
    fi
  fi
fi

# Resolve effective current build number (numeric, defaulting to 1)
CURRENT_BUILD=""
if [[ "$PBX_BUILD_NUMBER" =~ ^[0-9]+$ ]] && [[ "$PLIST_BUILD_NUMBER" =~ ^[0-9]+$ ]]; then
  if (( PLIST_BUILD_NUMBER > PBX_BUILD_NUMBER )); then
    CURRENT_BUILD="$PLIST_BUILD_NUMBER"
  else
    CURRENT_BUILD="$PBX_BUILD_NUMBER"
  fi
elif [[ "$PLIST_BUILD_NUMBER" =~ ^[0-9]+$ ]]; then
  CURRENT_BUILD="$PLIST_BUILD_NUMBER"
elif [[ "$PBX_BUILD_NUMBER" =~ ^[0-9]+$ ]]; then
  CURRENT_BUILD="$PBX_BUILD_NUMBER"
else
  CURRENT_BUILD="1"
fi

if [[ "$NO_BUMP" == true ]]; then
  NEW_BUILD="$CURRENT_BUILD"
else
  NEW_BUILD="$((CURRENT_BUILD + 1))"
fi

# 2. Check code signing identities & provisioning profiles
IDENTITIES_OUT="$(security find-identity -v -p codesigning 2>/dev/null || true)"
HAS_DIST_CERT=false
HAS_DEV_CERT=false
if printf '%s\n' "$IDENTITIES_OUT" | grep -qE "Apple Distribution|iOS Distribution"; then
  HAS_DIST_CERT=true
fi
if printf '%s\n' "$IDENTITIES_OUT" | grep -qE "Apple Development|iOS Development"; then
  HAS_DEV_CERT=true
fi

if [[ -n "$OVERRIDE_METHOD" ]]; then
  EXPORT_METHOD="$OVERRIDE_METHOD"
elif [[ "$HAS_DIST_CERT" == true ]]; then
  EXPORT_METHOD="ad-hoc"
else
  EXPORT_METHOD="development"
fi

# Fallback Team ID from signing identity if not present in build settings
if [[ -z "$TEAM_ID" ]]; then
  TEAM_ID="$(printf '%s\n' "$IDENTITIES_OUT" | sed -nE 's/.*\(([A-Z0-9]{10})\).*/\1/p' | head -n 1 || true)"
fi
if [[ -z "$TEAM_ID" ]]; then
  echo "Error: Could not determine DEVELOPMENT_TEAM." >&2
  exit 1
fi

PROFILE_DIRS=(
  "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
  "$HOME/Library/MobileDevice/Provisioning Profiles"
)
PROFILE_COUNT=0
for pdir in "${PROFILE_DIRS[@]}"; do
  if [[ -d "$pdir" ]]; then
    cnt="$(find "$pdir" -maxdepth 1 -name "*.mobileprovision" 2>/dev/null | wc -l | tr -d ' ')"
    PROFILE_COUNT=$((PROFILE_COUNT + cnt))
  fi
done

# 3. Detect Tailscale MagicDNS hostname and HTTPS certificate status
TS_STATUS_JSON="$(tailscale status --json)"
read -r TS_BACKEND TS_DNS_NAME TS_HTTPS_ENABLED <<EOF
$(python3 - "$TS_STATUS_JSON" <<'PY'
import json, sys
d = json.loads(sys.argv[1])
backend = d.get("BackendState") or "Unknown"
dns = (d.get("Self") or {}).get("DNSName") or ""
dns = dns.rstrip(".")
certs = d.get("CertDomains") or []
https_ok = "true" if certs else "false"
print(f"{backend} {dns or 'NONE'} {https_ok}")
PY
)
EOF

if [[ "$TS_DNS_NAME" == "NONE" || -z "$TS_DNS_NAME" ]]; then
  echo "Error: Could not extract MagicDNS hostname from 'tailscale status --json' (BackendState=$TS_BACKEND)." >&2
  echo "Ensure Tailscale is signed in and MagicDNS is enabled in the Tailscale Admin Console." >&2
  exit 1
fi

BASE_OTA_URL="https://${TS_DNS_NAME}/ota"
MANIFEST_URL="${BASE_OTA_URL}/manifest.plist"
IPA_URL="${BASE_OTA_URL}/${APP_NAME}.ipa"

print_https_warning() {
  cat >&2 <<EOF

⚠️  WARNING: Tailscale HTTPS Certificates are NOT enabled for ${TS_DNS_NAME} (CertDomains is empty).
   iOS OTA installs (itms-services://) strictly require trusted HTTPS.
   Enable HTTPS Certificates in the Tailscale Admin Console:
     1. Visit https://login.tailscale.com/admin/dns
     2. Ensure MagicDNS is enabled
     3. Under "HTTPS Certificates", click "Enable HTTPS"

EOF
}

VERSIONING_MODE="project.pbxproj CURRENT_PROJECT_VERSION"
if [[ "$GEN_INFOPLIST" != "YES" && "$PLIST_HAS_HARDCODED_VERSION" == true ]]; then
  VERSIONING_MODE="CURRENT_PROJECT_VERSION + hardcoded CFBundleVersion in Info.plist (${#INFOPLISTS[@]} plists)"
fi

if [[ "$DRY_RUN" == true ]]; then
  cat <<EOF
=== Tailscale OTA Dry Run ===
Container:          $(basename "$XCODE_CONTAINER")
Scheme:             $SCHEME ($CONFIGURATION)
App Display Name:   $DISPLAY_NAME
Product / IPA Name: ${APP_NAME}.ipa
Bundle ID:          $BUNDLE_ID
Marketing Version:  $MARKETING_VERSION
Current Build:      $CURRENT_BUILD
Target Build:       $NEW_BUILD $(if [[ "$NO_BUMP" == true ]]; then echo "(unchanged: --no-bump)"; else echo "(auto-increment +1, NOT modified in dry-run)"; fi)
Versioning Mode:    $VERSIONING_MODE
Team ID:            $TEAM_ID
Export Method:      $EXPORT_METHOD (Dist cert: $HAS_DIST_CERT, Dev cert: $HAS_DEV_CERT)
Cached Profiles:    $PROFILE_COUNT (.mobileprovision files found)
Tailscale State:    $TS_BACKEND
Tailscale MagicDNS: $TS_DNS_NAME
Tailscale HTTPS:    $(if [[ "$TS_HTTPS_ENABLED" == true ]]; then echo "ENABLED"; else echo "NOT ENABLED"; fi)
OTA Landing URL:    ${BASE_OTA_URL}/
OTA Manifest URL:   ${MANIFEST_URL}
OTA IPA URL:        ${IPA_URL}
=============================
EOF
  if [[ "$TS_HTTPS_ENABLED" != true ]]; then
    print_https_warning
  fi
  exit 0
fi

if [[ "$TS_HTTPS_ENABLED" != true && "$SKIP_HTTPS_CHECK" != true ]]; then
  print_https_warning
  echo "Aborting before build. Enable HTTPS Certificates in Tailscale Admin Console or pass --skip-https-check." >&2
  exit 1
fi

ARCHIVE_PATH="$OTA_BUILD_DIR/${APP_NAME}.xcarchive"
EXPORT_DIR="$OTA_BUILD_DIR/export"
EXPORT_OPTIONS_PLIST="$OTA_BUILD_DIR/ExportOptions.plist"
MANIFEST_PATH="$EXPORT_DIR/manifest.plist"

if [[ "$SERVE_ONLY" == true ]]; then
  if [[ ! -f "$EXPORT_DIR/${APP_NAME}.ipa" || ! -f "$MANIFEST_PATH" || ! -f "$EXPORT_DIR/index.html" ]]; then
    echo "Error: --serve-only requires existing OTA artifacts in $EXPORT_DIR" >&2
    exit 1
  fi
  EXISTING_MANIFEST_VER="$(/usr/libexec/PlistBuddy -c "Print :items:0:metadata:bundle-version" "$MANIFEST_PATH" 2>/dev/null || true)"
  if [[ -n "$EXISTING_MANIFEST_VER" ]]; then
    NEW_BUILD="$EXISTING_MANIFEST_VER"
  fi
  echo "Using existing OTA export in $EXPORT_DIR (--serve-only, build $NEW_BUILD)."
else
# 4. Auto-increment build number in project.pbxproj and hardcoded Info.plist files
if [[ "$NO_BUMP" == true ]]; then
  echo "Keeping build number: $CURRENT_BUILD (--no-bump)"
else
  echo "Bumping build number: $CURRENT_BUILD -> $NEW_BUILD"

  if [[ -n "$PBXPROJ_PATH" && -f "$PBXPROJ_PATH" ]]; then
    python3 - "$PBXPROJ_PATH" "$NEW_BUILD" <<'PY'
import re, sys
path, new_ver = sys.argv[1], sys.argv[2]
text = open(path, encoding="utf-8").read()
updated, count = re.subn(
    r'(CURRENT_PROJECT_VERSION\s*=\s*)[^;]+;',
    rf'\g<1>{new_ver};',
    text
)
if count == 0:
    print("Warning: No CURRENT_PROJECT_VERSION entries updated in project.pbxproj", file=sys.stderr)
with open(path, "w", encoding="utf-8") as f:
    f.write(updated)
PY
  fi

  for plist_path in "${INFOPLISTS[@]}"; do
    cur_val="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$plist_path" 2>/dev/null || true)"
    if [[ -n "$cur_val" && "$cur_val" != *'$('* ]]; then
      /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $NEW_BUILD" "$plist_path"
      plutil -lint "$plist_path" >/dev/null
    fi
  done
fi

# 5. Clean, archive, and export .ipa
rm -rf "$ARCHIVE_PATH" "$EXPORT_DIR"
mkdir -p "$EXPORT_DIR"

echo "Archiving $SCHEME ($CONFIGURATION) -> $ARCHIVE_PATH"
xcodebuild \
  "$XCODE_FLAG" "$XCODE_CONTAINER" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE_PATH" \
  clean archive

XCODE_EXPORT_METHOD="$EXPORT_METHOD"
if [[ "$EXPORT_METHOD" == "development" ]]; then
  XCODE_EXPORT_METHOD="debugging"
elif [[ "$EXPORT_METHOD" == "ad-hoc" ]]; then
  XCODE_EXPORT_METHOD="release-testing"
fi

cat > "$EXPORT_OPTIONS_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key>
  <string>${XCODE_EXPORT_METHOD}</string>
  <key>teamID</key>
  <string>${TEAM_ID}</string>
  <key>signingStyle</key>
  <string>automatic</string>
</dict>
</plist>
EOF
plutil -lint "$EXPORT_OPTIONS_PLIST" >/dev/null

echo "Exporting signed IPA (${EXPORT_METHOD} / ${XCODE_EXPORT_METHOD}) -> $EXPORT_DIR"
if ! xcodebuild -exportArchive \
  -archivePath "$ARCHIVE_PATH" \
  -exportPath "$EXPORT_DIR" \
  -exportOptionsPlist "$EXPORT_OPTIONS_PLIST" \
  -allowProvisioningUpdates; then
  echo "Retrying export using locally cached provisioning profiles..."
  xcodebuild -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportPath "$EXPORT_DIR" \
    -exportOptionsPlist "$EXPORT_OPTIONS_PLIST"
fi

EXPORTED_IPA="$(find "$EXPORT_DIR" -maxdepth 1 -name "*.ipa" | head -n 1 || true)"
if [[ -z "$EXPORTED_IPA" ]]; then
  echo "Error: No .ipa produced in $EXPORT_DIR" >&2
  exit 1
fi
if [[ "$(basename "$EXPORTED_IPA")" != "${APP_NAME}.ipa" ]]; then
  mv "$EXPORTED_IPA" "$EXPORT_DIR/${APP_NAME}.ipa"
fi

# 6. Generate OTA manifest.plist
cat > "$MANIFEST_PATH" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>items</key>
  <array>
    <dict>
      <key>assets</key>
      <array>
        <dict>
          <key>kind</key>
          <string>software-package</string>
          <key>url</key>
          <string>${IPA_URL}</string>
        </dict>
      </array>
      <key>metadata</key>
      <dict>
        <key>bundle-identifier</key>
        <string>${BUNDLE_ID}</string>
        <key>bundle-version</key>
        <string>${NEW_BUILD}</string>
        <key>kind</key>
        <string>software</string>
        <key>title</key>
        <string>${DISPLAY_NAME}</string>
      </dict>
    </dict>
  </array>
</dict>
</plist>
EOF
plutil -lint "$MANIFEST_PATH" >/dev/null

# 7. Generate mobile-friendly index.html landing page
BUILD_TIMESTAMP="$(date "+%Y-%m-%d %H:%M:%S %Z")"
ITMS_LINK="itms-services://?action=download-manifest&url=${MANIFEST_URL}"

cat > "$EXPORT_DIR/index.html" <<EOF
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>${DISPLAY_NAME} — Tailscale OTA</title>
  <style>
    :root {
      color-scheme: dark;
      --bg: #0f172a;
      --card: #1e293b;
      --border: #334155;
      --text: #f8fafc;
      --muted: #94a3b8;
      --accent: #f97316;
      --accent-active: #ea580c;
      --ok: #22c55e;
    }
    * { box-sizing: border-box; }
    body {
      margin: 0;
      min-height: 100vh;
      font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", sans-serif;
      background: radial-gradient(circle at top, #1e293b 0%, var(--bg) 60%);
      color: var(--text);
      display: flex;
      align-items: center;
      justify-content: center;
      padding: 20px;
    }
    .card {
      width: 100%;
      max-width: 440px;
      background: var(--card);
      border: 1px solid var(--border);
      border-radius: 20px;
      padding: 28px 24px;
      box-shadow: 0 20px 50px rgba(0, 0, 0, 0.45);
    }
    .badge {
      display: inline-block;
      font-size: 12px;
      font-weight: 700;
      letter-spacing: 0.04em;
      text-transform: uppercase;
      padding: 4px 10px;
      border-radius: 999px;
      background: rgba(34, 197, 94, 0.16);
      color: var(--ok);
      margin-bottom: 12px;
    }
    h1 { margin: 0 0 8px; font-size: 24px; line-height: 1.2; }
    .meta { margin: 0 0 22px; font-size: 14px; color: var(--muted); line-height: 1.6; }
    .install-btn {
      display: block;
      width: 100%;
      text-align: center;
      text-decoration: none;
      background: var(--accent);
      color: #fff;
      font-size: 17px;
      font-weight: 700;
      padding: 16px 20px;
      border-radius: 14px;
      margin-bottom: 18px;
    }
    .install-btn:active { background: var(--accent-active); }
    .note { margin: 0; font-size: 13px; color: var(--muted); line-height: 1.5; }
    code {
      background: rgba(15, 23, 42, 0.85);
      padding: 2px 6px;
      border-radius: 6px;
      color: var(--text);
      font-size: 12px;
    }
  </style>
</head>
<body>
  <main class="card">
    <span class="badge">Tailscale OTA Build</span>
    <h1>${DISPLAY_NAME}</h1>
    <p class="meta">
      Version: <code>${MARKETING_VERSION} (${NEW_BUILD})</code><br />
      Bundle ID: <code>${BUNDLE_ID}</code><br />
      Export: <code>${EXPORT_METHOD}</code><br />
      Built: <code>${BUILD_TIMESTAMP}</code>
    </p>
    <a class="install-btn" href="${ITMS_LINK}">
      Install on iPhone
    </a>
    <p class="note">
      Open this page in <strong>Safari</strong> on your iPhone over Tailscale and tap
      <strong>Install on iPhone</strong>.
    </p>
  </main>
</body>
</html>
EOF
fi

# 8. Start localhost HTTP server and proxy /ota over Tailscale Serve
start_local_http_server() {
  stop_existing_server
  mkdir -p "$OTA_BUILD_DIR"

  local server_py="$OTA_BUILD_DIR/ota_http_server.py"
  cat > "$server_py" <<'PY'
import functools
import http.server
import os
import sys

export_dir = os.path.abspath(sys.argv[1])
port = int(sys.argv[2])

class OtaHandler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        ".plist": "application/xml",
        ".ipa": "application/octet-stream",
        ".html": "text/html; charset=utf-8",
    }

    def _normalize_path(self):
        if self.path == "/ota":
            self.path = "/"
        elif self.path.startswith("/ota/"):
            self.path = self.path[4:]

    def do_GET(self):
        self._normalize_path()
        super().do_GET()

    def do_HEAD(self):
        self._normalize_path()
        super().do_HEAD()

    def end_headers(self):
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()

handler = functools.partial(OtaHandler, directory=export_dir)
httpd = http.server.ThreadingHTTPServer(("127.0.0.1", port), handler)
httpd.serve_forever()
PY

  python3 - "$server_py" "$EXPORT_DIR" "$OTA_PORT" "$SERVER_PID_FILE" "$SERVER_LOG_FILE" <<'PY'
import subprocess, sys, time, urllib.request
server_py, export_dir, port, pid_file, log_file = sys.argv[1:6]
with open(log_file, "ab") as log:
    proc = subprocess.Popen(
        [sys.executable, server_py, export_dir, port],
        start_new_session=True,
        stdin=subprocess.DEVNULL,
        stdout=log,
        stderr=subprocess.STDOUT,
    )
with open(pid_file, "w", encoding="utf-8") as f:
    f.write(str(proc.pid))

url = f"http://127.0.0.1:{port}/manifest.plist"
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
for _ in range(25):
    if proc.poll() is not None:
        raise SystemExit(f"Error: Local OTA HTTP server exited early (code {proc.returncode}); see {log_file}")
    try:
        with opener.open(url, timeout=1) as resp:
            if resp.status == 200:
                raise SystemExit(0)
    except Exception:
        time.sleep(0.2)
raise SystemExit(f"Error: Timed out waiting for local OTA HTTP server on {url}")
PY
}

start_local_http_server

echo ""
echo "=================================================="
echo "OTA Ready: ${DISPLAY_NAME} v${MARKETING_VERSION} (${NEW_BUILD})"
echo "Open in iPhone Safari: ${BASE_OTA_URL}/"
echo "Manifest URL:          ${MANIFEST_URL}"
echo "Local HTTP backend:    http://127.0.0.1:${OTA_PORT}/"
echo "=================================================="

if command -v qrencode >/dev/null 2>&1; then
  echo ""
  qrencode -t ANSIUTF8 "${BASE_OTA_URL}/"
elif python3 -c "import qrcode" >/dev/null 2>&1; then
  echo ""
  python3 - "${BASE_OTA_URL}/" <<'PY'
import qrcode, sys
qr = qrcode.QRCode(border=1)
qr.add_data(sys.argv[1])
qr.print_ascii(invert=True)
PY
else
  echo ""
  echo "+--------------------------------------------------------------+"
  printf "| URL: %-55s |\n" "${BASE_OTA_URL}/"
  echo "+--------------------------------------------------------------+"
  echo "(Tip: run 'brew install qrencode' to display a scannable QR code)"
fi
echo ""

if [[ "$BACKGROUND_SERVE" == true ]]; then
  echo "Starting Tailscale Serve in background at ${BASE_OTA_URL}/ -> http://127.0.0.1:${OTA_PORT} ..."
  tailscale serve --bg --yes --https=443 --set-path /ota "http://127.0.0.1:${OTA_PORT}"
  echo "Active. Stop later with: ./scripts/push-ota.sh --stop"
else
  cleanup() {
    echo ""
    echo "Stopping Tailscale Serve (/ota) and local OTA HTTP server..."
    tailscale serve --https=443 --set-path /ota off >/dev/null 2>&1 || tailscale serve reset >/dev/null 2>&1 || true
    stop_existing_server
  }
  trap cleanup INT TERM EXIT
  echo "Serving ${EXPORT_DIR} via http://127.0.0.1:${OTA_PORT} at ${BASE_OTA_URL}/ (Ctrl+C to stop)..."
  tailscale serve --yes --https=443 --set-path /ota "http://127.0.0.1:${OTA_PORT}"
fi
