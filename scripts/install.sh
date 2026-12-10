#!/bin/bash
# Also included beside GestureKeys.app in distribution ZIPs as Install-GestureKeys.command.
set -euo pipefail
check_only=false
if [[ ${1:-} == --check ]]; then check_only=true; shift; fi
migrate_legacy=false
if [[ ${1:-} == --migrate-legacy ]]; then migrate_legacy=true; shift; fi
[[ $# -le 2 ]] || { echo 'Usage: install.sh [--check] [--migrate-legacy] [new.app [installation directory]]' >&2; exit 2; }
incoming=${1:-"$(dirname "$0")/GestureKeys.app"}
target_dir=${2:-/Applications}
installed="$target_dir/GestureKeys.app"
app_id='identifier "local.yy.GestureKeys"'
legacy_dr='cdhash H"139f96ad9fe95530abe0ab16fd260c2726a2c500"'
channel_dr="$app_id and certificate root = H\"7126b5adb885fc574d857b0045f184cc04b0db53\""
designated_requirement() {
  codesign -d -r- "$1" 2>&1 | sed -nE 's/^(# )?designated => (.+)$/\2/p'
}
check_install() {
  local candidate=$1 old_dr new_dr
  codesign --verify --strict -R "=$app_id" "$candidate" || return 1
  if [[ -e "$installed" ]]; then
    codesign --verify --strict -R "=$app_id" "$installed" || return 1
    old_dr=$(designated_requirement "$installed") || return 1
    new_dr=$(designated_requirement "$candidate") || return 1
    if "$migrate_legacy"; then
      [[ "$old_dr" == "$legacy_dr" && "$new_dr" == "$channel_dr" ]] || { echo "Legacy migration identity mismatch." >&2; return 1; }
      codesign --verify --strict -R "=$legacy_dr" "$installed" || return 1
      codesign --verify --strict -R "=$channel_dr" "$candidate" || return 1
      return 0
    fi
    if [[ -z "$old_dr" || -z "$new_dr" || "$old_dr" != "$new_dr" ]] ||
       ! codesign --verify --strict -R "=$old_dr" "$candidate"; then
      if [[ "$old_dr" == cdhash\ * && "$old_dr" != "$new_dr" ]]; then
        echo "旧版签名身份绑定当前二进制的 cdhash。改用证书签名版本需要为新版授权一次。后续升级请沿用同一签名身份。" >&2
      fi
      echo "升级已停止：新版签名身份与 $installed 不兼容，无法继承原授权。旧版和配置已保留。" >&2
      return 1
    fi
  elif "$migrate_legacy"; then
    echo "Missing legacy installation: $installed" >&2
    return 1
  fi
}
check_install "$incoming"
if "$check_only"; then echo "Installation preflight passed: $installed"; exit 0; fi
staging=$(mktemp -d "$target_dir/.gesturekeys-install.XXXXXX")
cleanup() {
  if [[ -e "$staging/previous.app" && ! -e "$installed" ]]; then mv "$staging/previous.app" "$installed" || return; fi
  rm -rf "$staging"
}
trap cleanup EXIT
ditto "$incoming" "$staging/GestureKeys.app"
# Serialize the final comparison and replacement, including concurrent SSH installs.
/usr/bin/shlock -p "$$" -f "$target_dir/.gesturekeys-install.lock" || { echo 'Another installation is in progress.' >&2; exit 1; }
trap 'cleanup; rm -f "$target_dir/.gesturekeys-install.lock"' EXIT
check_install "$staging/GestureKeys.app"
if [[ -e "$installed" ]]; then
  # NSRunningApplication sends a normal quit and lets the old process flush its configuration.
  /usr/bin/osascript -l JavaScript - "$installed" <<'JXA'
ObjC.import('AppKit');
function run(argv) {
  const path = ObjC.unwrap($.NSURL.fileURLWithPath(argv[0]).URLByResolvingSymlinksInPath.path);
  const apps = $.NSRunningApplication.runningApplicationsWithBundleIdentifier('local.yy.GestureKeys');
  for (let i = 0; i < Number(apps.count); i++) {
    const app = apps.objectAtIndex(i);
    if (ObjC.unwrap(app.bundleURL.URLByResolvingSymlinksInPath.path) !== path) continue;
    app.terminate;
    const deadline = Date.now() + 5000;
    while (!app.terminated && Date.now() < deadline) $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.1));
    if (!app.terminated) throw new Error('Close GestureKeys before upgrading.');
  }
}
JXA
  if "$migrate_legacy"; then
    support="$HOME/Library/Application Support/GestureKeys"
    mkdir -p "$support/upgrade-backups"
    backup=$(mktemp -d "$support/upgrade-backups/legacy-0.7.9.XXXXXXXX")
    ditto -c -k --keepParent "$installed" "$backup/GestureKeys.app.zip"
    unzip -tq "$backup/GestureKeys.app.zip" >/dev/null
    if [[ -f "$support/config.json" ]]; then cp -p "$support/config.json" "$backup/config.json"; fi
    echo "Legacy backup: $backup"
  fi
  mv "$installed" "$staging/previous.app"
fi
mv "$staging/GestureKeys.app" "$installed"
touch "$installed"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$installed"
echo "Installed: $installed"
