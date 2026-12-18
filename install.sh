#!/bin/zsh
# t3-usage-card: builds T3 Code's web frontend with the usage card for the version
# of the desktop app you have installed, then installs it as a custom frontend.
#
#   ./install.sh                       install, or update after a T3 Code update
#   ./install.sh --force               rebuild even if already up to date
#   ./install.sh --auto-update         also rebuild automatically on each new T3 Code version
#   ./install.sh --remove-auto-update  stop the automatic rebuilds
#
# Environment (optional):
#   T3_APP                path to the T3 Code app (default: Nightly, then stable, in /Applications)
#   T3_USAGE_CARD_HOME    working folder (default: ~/.t3-usage-card)
set -euo pipefail
export PATH="$HOME/.local/share/vite-plus/bin:$HOME/.vite-plus/bin:$PATH"

# LaunchAgents do not inherit an interactive shell's nvm selection. Prefer the
# newest working nvm runtime, and avoid a broken Homebrew Node shadowing it.
for node_bin in "$HOME"/.nvm/versions/node/v*/bin(NOn); do
  if "$node_bin/node" --version >/dev/null 2>&1; then
    export PATH="$node_bin:$PATH"
    break
  fi
done

REPO_DIR="${0:A:h}"
SCRIPT="${0:A}"
WORK="${T3_USAGE_CARD_HOME:-$HOME/.t3-usage-card}"
SRC="$WORK/src"            # disposable checkout of T3 Code, managed by this script
FRONT="$WORK/frontend"     # the folder T3 Code loads
WEB="$SRC/apps/web"
UPSTREAM="${T3_USAGE_CARD_UPSTREAM:-https://github.com/pingdotgg/t3code.git}"
PATCH="$REPO_DIR/patches/usage-card.patch"
I18N_KEYS="$REPO_DIR/patches/usage-card-i18n.json"
I18N_FILES=(apps/web/src/i18n/translations/en.json apps/web/src/i18n/translations/fr.json)
AUTO="${T3_USAGE_CARD_AUTO:-0}"
LABEL="dev.t3-usage-card.update"
AGENT_PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
T3_STATE="$HOME/.t3/userdata"

log() { echo "$(date '+%F %T') $1"; }
notify() {
  /usr/bin/osascript -e "display notification \"$1\" with title \"T3 usage card\"" >/dev/null 2>&1 || true
}
# In automatic mode, notify once per version instead of once per hourly retry.
fail() {
  log "✗ $1"
  if [[ "$AUTO" == "1" ]]; then
    local marker="$WORK/.failed-${VERSION:-unknown}"
    [[ -e "$marker" ]] || { notify "$1"; touch "$marker"; }
  fi
  exit 1
}

find_app() {
  if [[ -n "${T3_APP:-}" ]]; then echo "$T3_APP"; return; fi
  local app
  for app in "/Applications/T3 Code (Nightly).app" "/Applications/T3 Code (Beta).app" "/Applications/T3 Code.app" \
             "$HOME/Applications/T3 Code (Nightly).app" "$HOME/Applications/T3 Code (Beta).app" "$HOME/Applications/T3 Code.app"; do
    [[ -d "$app" ]] && { echo "$app"; return; }
  done
}
APP="$(find_app)"

xml_escape() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' <<<"$1"; }

install_agent() {
  [[ -n "$APP" ]] || fail "T3 Code app not found. Set T3_APP to its path."
  mkdir -p "$WORK" "${AGENT_PLIST:h}"
  local work_abs="${WORK:A}"
  local agent_script="$work_abs/install.sh"
  if [[ "$SCRIPT" != "$agent_script" ]]; then
    cp "$SCRIPT" "$agent_script"
    chmod +x "$agent_script"
  fi
  if [[ "$REPO_DIR/patches" != "$work_abs/patches" ]]; then
    rm -rf "$work_abs/patches"
    cp -R "$REPO_DIR/patches" "$work_abs/patches"
  fi
  cat >"$AGENT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/zsh</string><string>$(xml_escape "$agent_script")</string></array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>T3_USAGE_CARD_AUTO</key><string>1</string>
    <key>T3_USAGE_CARD_HOME</key><string>$(xml_escape "$work_abs")</string>
    <key>T3_APP</key><string>$(xml_escape "$APP")</string>
  </dict>
  <key>WatchPaths</key>
  <array>
    <string>$(xml_escape "$APP")/Contents/Info.plist</string>
    <string>$(xml_escape "$T3_STATE")/desktop-last-started-version</string>
  </array>
  <key>StartInterval</key><integer>3600</integer>
  <key>RunAtLoad</key><true/>
  <key>LowPriorityIO</key><true/>
  <key>Nice</key><integer>10</integer>
  <key>StandardOutPath</key><string>$(xml_escape "$work_abs")/update.log</string>
  <key>StandardErrorPath</key><string>$(xml_escape "$work_abs")/update.log</string>
</dict>
</plist>
EOF
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$AGENT_PLIST"
  log "✓ Automatic updates on. Log: $work_abs/update.log"
}

remove_agent() {
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  rm -f "$AGENT_PLIST"
  log "✓ Automatic updates off."
}

WANT_AGENT=0
FORCE=0
for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    --auto-update) WANT_AGENT=1 ;;
    --remove-auto-update) remove_agent; exit 0 ;;
    -h|--help) sed -n '2,12p' "$SCRIPT" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $arg"; exit 2 ;;
  esac
done

if [[ -n "$APP" && -f "$APP/Contents/Info.plist" ]]; then
  VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist" 2>/dev/null || true)
fi
[[ -n "${VERSION:-}" ]] || VERSION=$(cat "$T3_STATE/desktop-last-started-version" 2>/dev/null || true)
[[ -n "${VERSION:-}" ]] || fail "Can't find the installed T3 Code version. Set T3_APP to the app's path."
TAG="v$VERSION"

mkdir -p "$WORK"
CURRENT=$(cat "$WORK/version" 2>/dev/null || true)
if [[ "$CURRENT" == "$VERSION" && -f "$FRONT/index.html" && "$FORCE" == "0" ]]; then
  log "Already up to date for T3 Code $VERSION."
  [[ "$WANT_AGENT" == "1" ]] && install_agent
  exit 0
fi

command -v vp >/dev/null || fail "Vite+ (vp) is missing. Install it with: curl -fsSL https://vite.plus | bash"
command -v git >/dev/null || fail "git is missing. Install the Xcode command line tools: xcode-select --install"
command -v python3 >/dev/null || fail "python3 is missing. Install the Xcode command line tools: xcode-select --install"

LOCK="$WORK/.running"
if ! mkdir "$LOCK" 2>/dev/null; then
  log "Another update is already running."; exit 0
fi
cleanup() {
  [[ -d "$SRC/.git" ]] && git -C "$SRC" checkout -q -- "${I18N_FILES[@]}" 2>/dev/null || true
  rmdir "$LOCK" 2>/dev/null || true
}
trap cleanup EXIT

log "→ T3 Code $VERSION (card currently built for: ${CURRENT:-none})"

if [[ ! -d "$SRC/.git" ]]; then
  git init -q "$SRC"
  git -C "$SRC" remote add origin "$UPSTREAM"
fi

# Only the release itself is downloaded (no history).
# A nightly's tag can appear a little after the app update: the hourly run retries quietly.
log "→ Downloading T3 Code $VERSION's source"
if ! git -C "$SRC" fetch -q --depth 1 origin tag "$TAG" 2>/dev/null; then
  [[ "$AUTO" == "1" ]] && { log "Tag $TAG isn't published yet, will retry later."; exit 0; }
  fail "No release tag $TAG in T3 Code's repository (local or preview build?)."
fi

# $SRC belongs to this script: start each build from a clean copy of the release.
git -C "$SRC" checkout -q -f --detach "$TAG"
git -C "$SRC" clean -q -fd
if ! git -C "$SRC" apply --3way "$PATCH" 2>/dev/null; then
  git -C "$SRC" checkout -q -f --detach "$TAG"
  git -C "$SRC" clean -q -fd
  fail "The card doesn't apply cleanly to T3 Code $VERSION yet. Your current frontend is unchanged."
fi
git -C "$SRC" add -A
git -C "$SRC" -c user.name=t3-usage-card -c user.email=t3-usage-card@localhost \
  commit -q --no-verify -m "Usage card for $VERSION"

log "→ Installing dependencies"
(cd "$SRC" && vp i \
  --filter '@t3tools/web...' \
  --filter '@t3tools/monorepo' \
  --filter '@t3tools/oxlint-plugin-t3code') \
  || fail "Dependency install failed for $VERSION."

log "→ Adding translations"
python3 - "$SRC" "$I18N_KEYS" <<'PY' || fail "Couldn't add the card's translations."
import json, sys
src, keys_path = sys.argv[1], sys.argv[2]
keys = json.load(open(keys_path, encoding="utf-8"))
for loc, vals in keys.items():
    path = f"{src}/apps/web/src/i18n/translations/{loc}.json"
    raw = open(path, encoding="utf-8").read().rstrip()
    current = json.loads(raw)
    extra = {k: v for k, v in vals.items() if k not in current}
    if not extra:
        continue
    body = ",\n".join(f'  "{k}": {json.dumps(v, ensure_ascii=False)}' for k, v in extra.items())
    raw = raw[:-1].rstrip() + ",\n" + body + "\n}\n"
    json.loads(raw)
    open(path, "w", encoding="utf-8").write(raw)
PY

log "→ Checking the card against this version"
(cd "$SRC" && vp exec effect-tsgo vp check \
  apps/web/src/components/sidebar/SidebarUsageCard.tsx \
  apps/web/src/components/sidebar/SidebarChrome.tsx) \
  || fail "Checks fail on T3 Code $VERSION. Your current frontend is unchanged."

log "→ Building"
(cd "$WEB" && vp build >/dev/null 2>&1) || fail "Build failed on T3 Code $VERSION. Your current frontend is unchanged."

log "→ Installing (T3 Code reloads its window)"
if [[ -f "$FRONT/index.html" ]]; then
  rm -rf "$WORK/frontend.previous"
  cp -R "$FRONT" "$WORK/frontend.previous"
fi
mkdir -p "$FRONT"
# Assets first, index.html last: T3 Code reloads when index.html changes.
rsync -a --exclude index.html "$WEB/dist/" "$FRONT/"
cp "$WEB/dist/index.html" "$FRONT/index.html"
rsync -a --delete "$WEB/dist/" "$FRONT/"
echo "$VERSION" >"$WORK/version"
rm -f "$WORK"/.failed-*(N)
log "✓ Usage card installed for T3 Code $VERSION"
[[ "$AUTO" == "1" ]] && notify "Usage card updated for T3 Code $VERSION."

[[ "$WANT_AGENT" == "1" ]] && install_agent

if ! grep -qF "\"$FRONT\"" "$T3_STATE/desktop-settings.json" 2>/dev/null; then
  cat <<EOF

Last step, once: in T3 Code, open View → Use Custom Frontend…,
paste this folder and choose Trust and Use:

  $FRONT

EOF
fi
exit 0
