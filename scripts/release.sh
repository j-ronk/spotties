#!/bin/bash
# Usage: scripts/release.sh <version> [--publish]      e.g. scripts/release.sh 0.1.0 --publish
# Builds a Developer ID-signed, notarised, stapled build/release/<App>-<version>.dmg. Without --publish it prints the
# gh release command; with it, it pushes main (and nothing else) and creates the GitHub release, creating the public
# repository named by SPOTTIES_GITHUB_REPO first if there is no origin remote yet. Needs a "Developer ID
# Application" certificate for the team in Config/Signing.local.xcconfig and a notarytool keychain profile (default
# boostgauge-notary, or set SPOTTIES_NOTARY_PROFILE), created once with `xcrun notarytool store-credentials <name>`.
# Updates: the DMG is signed with the Sparkle EdDSA key in the login Keychain and build/release/appcast.xml goes up
# with it, since the app's feed is the latest release's appcast. The first run creates that key.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(pwd)

fail() { echo "release: $*" >&2; exit 1; }

usage() { echo "usage: scripts/release.sh <version> [--publish]" >&2; exit 2; }
version="" publish=0
for arg in "$@"; do
  case "$arg" in
    --publish) publish=1 ;;
    -*) usage ;;
    *) [ -z "$version" ] || usage; version=$arg ;;
  esac
done
[ -n "$version" ] || usage
printf '%s' "$version" | grep -Eqx '[0-9]+\.[0-9]+(\.[0-9]+)?' || fail "version must look like 1.0.0, got '$version'"

. scripts/config.sh
repo=$(setting SPOTTIES_GITHUB_REPO)
printf '%s' "$repo" | grep -Eqx '[A-Za-z0-9-]+/[A-Za-z0-9._-]+' \
  || fail "SPOTTIES_GITHUB_REPO in Config/Signing.xcconfig must look like owner/name, got '$repo'"
account=$(setting SPOTTIES_UPDATE_KEY_ACCOUNT)
[ -n "$account" ] || fail "SPOTTIES_UPDATE_KEY_ACCOUNT is empty in Config/Signing.xcconfig"
profile=${SPOTTIES_NOTARY_PROFILE:-boostgauge-notary}
local_config=Config/Signing.local.xcconfig
file_name=${app_name// /}   # GitHub turns spaces in asset names into dots, so file names have none

# --- Early checks: each stops with one line before anything slow runs.
command -v xcodegen >/dev/null || fail "xcodegen not found (brew install xcodegen)"
# Sparkle's tools ship in its package. SPOTTIES_SPARKLE_BIN can point at another copy of its bin folder.
packages="$root/build/SourcePackages"
sparkle_bin=${SPOTTIES_SPARKLE_BIN:-$packages/artifacts/sparkle/Sparkle/bin}
if [ -z "${SPOTTIES_SPARKLE_BIN:-}" ] && [ ! -x "$sparkle_bin/sign_update" ]; then
  xcodegen generate --quiet
  if ! said=$(xcodebuild -resolvePackageDependencies -project Spotties.xcodeproj -scheme Spotties \
      -clonedSourcePackagesDirPath "$packages" -quiet 2>&1); then
    echo "$said" | tail -n 5 >&2
    fail "could not fetch the Sparkle package"
  fi
fi
{ [ -x "$sparkle_bin/sign_update" ] && [ -x "$sparkle_bin/generate_keys" ]; } \
  || fail "Sparkle's sign_update and generate_keys not found in $sparkle_bin"
configured_key=$(setting SPOTTIES_UPDATE_PUBLIC_KEY)
if ! update_key=$("$sparkle_bin/generate_keys" --account "$account" -p 2>/dev/null) || [ -z "$update_key" ]; then
  # Only a key that is plainly not there gets made; a locked Keychain or a denied prompt stops here instead.
  said=$("$sparkle_bin/generate_keys" --account "$account" -p 2>&1 || true)
  grep -q 'No existing signing key found' <<<"$said" \
    || fail "generate_keys --account $account -p failed: $(printf '%s' "$said" | tr '\n' ' ')"
  # First run: make the key (the private half stays in the login Keychain) and put the public half in the committed
  # config. Only when no key is configured yet: a configured key with no private half means the Keychain lost it.
  [ -z "$configured_key" ] \
    || fail "no Sparkle signing key '$account' in the login Keychain, but Config/Signing.xcconfig expects one; restore it from your backup with: $sparkle_bin/generate_keys --account $account -f <file>"
  said=$("$sparkle_bin/generate_keys" --account "$account" 2>&1) || { echo "$said" >&2; fail "generate_keys could not create the key"; }
  update_key=$("$sparkle_bin/generate_keys" --account "$account" -p 2>/dev/null) && [ -n "$update_key" ] \
    || fail "generate_keys made a key but can't read it back"
  escaped=$(printf '%s' "$update_key" | sed 's|//|/$()/|g; s/[|&\\]/\\&/g')
  sed -i '' -E 's|^([[:space:]]*SPOTTIES_UPDATE_PUBLIC_KEY[[:space:]]*=).*$|\1 '"$escaped"'|' Config/Signing.xcconfig
  [ "$(setting SPOTTIES_UPDATE_PUBLIC_KEY)" = "$update_key" ] \
    || fail "made Sparkle key '$account' but could not write it into Config/Signing.xcconfig; set SPOTTIES_UPDATE_PUBLIC_KEY to $update_key"
  fail "made Sparkle update key '$account' and wrote its public key into Config/Signing.xcconfig; back it up (generate_keys --account $account -x <file>), commit Config/Signing.xcconfig, then rerun"
fi
[ "$configured_key" = "$update_key" ] \
  || fail "set SPOTTIES_UPDATE_PUBLIC_KEY in Config/Signing.xcconfig to the Keychain's Sparkle public key, any // written /\$()/: $update_key"
[ -f "$local_config" ] || fail "$local_config is missing; create it with DEVELOPMENT_TEAM and SPOTTIES_BUNDLE_PREFIX (see BUILDING.md)"
team=$(sed -nE 's/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*([A-Z0-9]{10})[[:space:]]*$/\1/p' "$local_config" | tail -n 1)
[ -n "$team" ] || fail "no 10-character DEVELOPMENT_TEAM in $local_config"
identity=$(security find-identity -v -p codesigning \
  | sed -nE 's/^[[:space:]]*[0-9]+\) [0-9A-F]{40} "(Developer ID Application: .* \('"$team"'\))"$/\1/p' | head -n 1)
[ -n "$identity" ] || fail "no 'Developer ID Application' identity for team $team in the keychain; create one in Xcode > Settings > Accounts > Manage Certificates"
xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 \
  || fail "notary keychain profile '$profile' not found or not working; run: xcrun notarytool store-credentials $profile"
[ -z "$(git status --porcelain)" ] || fail "git tree is dirty; commit or stash first so the release matches a commit"
create_repo=0
if [ $publish -eq 1 ]; then
  command -v gh >/dev/null || fail "gh not found (brew install gh)"
  gh auth status >/dev/null 2>&1 || fail "gh is not logged in; run: gh auth login"
  # Only main is published; any other local branch (old history, experiments) stays local.
  [ "$(git symbolic-ref -q --short HEAD || true)" = main ] || fail "check out main to publish; only main is pushed"
  # The public repo gets main's whole history, so it must hold no private notes and no personal author email.
  [ -z "$(git log --format= --name-only main -- NOTES.md docs/superpowers)" ] \
    || fail "main's history contains NOTES.md or docs/superpowers; publish a fresh history (see BUILDING.md)"
  bad_email=$(git log --format='%ae%n%ce' main | grep -v '@users\.noreply\.github\.com$' | head -n 1 || true)
  [ -z "$bad_email" ] || fail "main has a commit by $bad_email; the public repo shows author emails, so use your GitHub noreply address"
  if origin=$(git remote get-url origin 2>/dev/null); then
    case "$origin" in
      "https://github.com/$repo" | "https://github.com/$repo.git" | "git@github.com:$repo" | "git@github.com:$repo.git") ;;
      *) fail "origin is $origin, not github.com/$repo (SPOTTIES_GITHUB_REPO)" ;;
    esac
    if gh release view "v$version" -R "$repo" >/dev/null 2>&1; then fail "release v$version already exists on GitHub"; fi
  else
    if said=$(gh api "repos/$repo" 2>&1); then
      fail "github.com/$repo already exists but there is no origin remote; run: git remote add origin https://github.com/$repo.git"
    fi
    grep -q 'HTTP 404' <<<"$said" || fail "could not check whether github.com/$repo exists: $(printf '%s' "$said" | tr '\n' ' ')"
    create_repo=1
  fi
fi

commit=$(git rev-parse HEAD)
build_number=$(git rev-list --count HEAD)
out="$root/build/release"
derived="$out/DerivedData"
app="$derived/Build/Products/Release/$app_name.app"
zip="$out/$file_name-$version.zip"   # scratch upload for the app notarisation
dmg="$out/$file_name-$version.dmg"

hdiutil detach -force -quiet "$out/mnt" >/dev/null 2>&1 || true   # leftover from an interrupted run
rm -rf "$out"
mkdir -p "$out"

# --- Build. Command-line settings override project.yml for every target, including the embedded framework. Base
# entitlements are off because notarisation rejects get-task-allow.
echo "Building $app_name $version ($build_number)..."
xcodegen generate --quiet
xcodebuild build \
  -scheme Spotties \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "$derived" \
  -clonedSourcePackagesDirPath "$packages" \
  -quiet \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="$identity" \
  DEVELOPMENT_TEAM="$team" \
  OTHER_CODE_SIGN_FLAGS=--timestamp \
  CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
  ENABLE_HARDENED_RUNTIME=YES \
  MARKETING_VERSION="$version" \
  CURRENT_PROJECT_VERSION="$build_number"
[ -d "$app" ] || fail "build finished but $app is missing"

# --- Sparkle's package ships its helpers ad hoc signed, and a build (unlike an Xcode archive export) leaves them
# that way. Notarisation needs Developer ID on every executable, so sign them inside out as Sparkle's docs do, which
# also drops their ad hoc entitlements, then the framework and the app again so each seal covers the new signatures.
sparkle_helpers=(Versions/B/XPCServices/Installer.xpc Versions/B/XPCServices/Downloader.xpc
                 Versions/B/Autoupdate Versions/B/Updater.app)
resign() {
  local said
  said=$(codesign --force --timestamp --options runtime --sign "$identity" "$@" 2>&1) \
    || { echo "$said" >&2; fail "could not sign ${*: -1}"; }
}
for helper in "${sparkle_helpers[@]}"; do resign "$app/Contents/Frameworks/Sparkle.framework/$helper"; done
resign "$app/Contents/Frameworks/Sparkle.framework"
resign --preserve-metadata=entitlements "$app"

# --- Verify the signature before spending time on notarisation.
shown=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
[ "$shown" = "$version" ] || fail "built app says version $shown, expected $version"
plist_key=$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$app/Contents/Info.plist" 2>/dev/null || true)
[ "$plist_key" = "$update_key" ] || fail "built app's SUPublicEDKey '$plist_key' is not the Keychain's Sparkle key"
feed=$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$app/Contents/Info.plist" 2>/dev/null || true)
releases="https://github.com/$repo/releases"
[ "$feed" = "$releases/latest/download/appcast.xml" ] || fail "SUFeedURL '$feed' should be $releases/latest/download/appcast.xml"
if ! verify=$(codesign --verify --deep --strict --verbose=2 "$app" 2>&1); then
  echo "$verify" >&2
  fail "codesign --verify --deep --strict failed"
fi
echo "$verify" | sed 's/^/  /'

check_signed() {
  local info
  info=$(codesign -dvv "$1" 2>&1) || fail "codesign could not read $1"
  grep -q '^Authority=Developer ID Application: ' <<<"$info" || fail "$1 is not signed with Developer ID Application"
  grep -qx "TeamIdentifier=$team" <<<"$info" || fail "$1 is not signed by team $team"
  grep -q '^Timestamp=' <<<"$info" || fail "$1 has no secure timestamp"
  grep -Eq '^CodeDirectory .*flags=0x[0-9a-f]*\(.*runtime' <<<"$info" || fail "$1 is missing the hardened runtime"
  local ents
  ents=$(codesign -d --entitlements - --xml "$1" 2>/dev/null || true)
  if grep -q 'get-task-allow' <<<"$ents"; then
    fail "$1 has the get-task-allow entitlement, which notarisation rejects"
  fi
  echo "  signed ok: ${1#"$derived/Build/Products/Release/"}"
}
check_signed "$app"
check_signed "$app/Contents/Frameworks/SpottiesKit.framework"
check_signed "$app/Contents/Frameworks/Sparkle.framework"
for helper in "${sparkle_helpers[@]}"; do check_signed "$app/Contents/Frameworks/Sparkle.framework/$helper"; done

# --- Notarise and staple. The app is notarised and stapled on its own first so it still passes
# Gatekeeper offline after being dragged out of the DMG; the DMG then gets its own submission.
notarise() {
  local file=$1 json="$out/notary-${1##*.}.json" st id state
  set +e
  xcrun notarytool submit "$file" --keychain-profile "$profile" --wait --timeout 30m --output-format json > "$json"
  st=$?
  set -e
  read -r id state < <(/usr/bin/python3 -c '
import json, sys
try:
    d = json.load(open(sys.argv[1]))
except Exception:
    d = {}
print(d.get("id", "-"), d.get("status", "unknown"))
' "$json")
  if [ "$state" != "Accepted" ]; then
    echo "Notarisation ended as '$state' (notarytool exit $st, submission $id)." >&2
    cat "$json" >&2
    if [ "$id" != "-" ]; then xcrun notarytool log "$id" --keychain-profile "$profile" >&2 || true; fi
    fail "notarisation failed"
  fi
  echo "  notarised ${file##*/}: submission $id (check later with: xcrun notarytool info $id --keychain-profile $profile)"
}
# The ticket can take a minute or two to reach Apple's CDN after Accepted, so retry before failing.
staple() {
  local i=0
  until xcrun stapler staple "$1" >/dev/null 2>&1 || [ $i -ge 8 ]; do sleep 15; i=$((i + 1)); done
  xcrun stapler staple "$1"
  xcrun stapler validate "$1"
}

ditto -c -k --keepParent "$app" "$zip"
echo "Submitting the app to the notary service (can take several minutes)..."
notarise "$zip"
staple "$app"
rm -f "$zip"

# --- Build the DMG: the app plus an Applications shortcut. No Finder layout script, so no
# automation permission prompts.
echo "Building the DMG..."
stage="$out/dmg-stage"
mkdir -p "$stage"
ditto "$app" "$stage/$app_name.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "$app_name" -srcfolder "$stage" -fs HFS+ -format UDZO -ov -quiet "$dmg"
rm -rf "$stage"
codesign --force --timestamp --sign "$identity" "$dmg"
echo "Submitting the DMG to the notary service..."
notarise "$dmg"
staple "$dmg"

# Check what ships: assess the DMG itself, then the app copy inside it.
assessment=$(spctl -a -vv -t open --context context:primary-signature "$dmg" 2>&1) || { echo "$assessment" >&2; fail "spctl rejected the DMG"; }
echo "$assessment" | sed 's/^/  /'
grep -q 'source=Notarized Developer ID' <<<"$assessment" || fail "spctl accepted the DMG but not as Notarized Developer ID"
mnt="$out/mnt"
mkdir -p "$mnt"
detach() { hdiutil detach -quiet "$mnt" 2>/dev/null || hdiutil detach -force -quiet "$mnt" 2>/dev/null || true; }
trap detach EXIT
hdiutil attach -nobrowse -readonly -quiet -mountpoint "$mnt" "$dmg" || fail "could not mount the DMG"
[ -L "$mnt/Applications" ] && [ "$(readlink "$mnt/Applications")" = "/Applications" ] || { detach; fail "DMG has no Applications link"; }
xcrun stapler validate "$mnt/$app_name.app" || { detach; fail "app inside the DMG is not stapled"; }
assessment=$(spctl -a -vv -t exec "$mnt/$app_name.app" 2>&1) || { echo "$assessment" >&2; detach; fail "spctl rejected the app in the DMG"; }
detach
trap - EXIT
echo "$assessment" | sed 's/^/  /'
grep -q 'source=Notarized Developer ID' <<<"$assessment" || fail "spctl accepted the app but not as Notarized Developer ID"
rmdir "$mnt"

# --- Sign the DMG for Sparkle and write the appcast. The DMG isn't changed by this, so its notarisation stands.
echo "Signing the DMG for Sparkle..."
# sign_update reports its errors (a denied Keychain prompt, say) on stdout.
signature=$("$sparkle_bin/sign_update" --account "$account" -p "$dmg" 2>&1) && [ -n "$signature" ] \
  || { echo "$signature" >&2; fail "sign_update could not sign the DMG"; }
said=$("$sparkle_bin/sign_update" --account "$account" --verify "$dmg" "$signature" 2>&1) \
  || { echo "$said" >&2; fail "the DMG's Sparkle signature does not verify"; }
min_system=$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$app/Contents/Info.plist")
/usr/bin/python3 scripts/appcast.py --title "$app_name" --version "$version" --build "$build_number" \
  --min-system "$min_system" --hardware arm64 --url "$releases/download/v$version/$file_name-$version.dmg" \
  --notes-url "$releases/tag/v$version" --length "$(stat -f %z "$dmg")" --signature "$signature" > "$out/appcast.xml"
xmllint --noout "$out/appcast.xml" || fail "appcast.xml is not well-formed"
echo "  wrote build/release/appcast.xml"

# --- Hand over, or publish when asked to with --publish.
sha=$(shasum -a 256 "$dmg" | awk '{print $1}')
notes="Needs macOS ${min_system%%.*} or later on an Apple Silicon MacBook Pro with a Liquid Retina XDR display. Open the DMG and drag $app_name to Applications, then allow it in System Settings > Privacy & Security > Accessibility. SHA-256: $sha"
echo
echo "Built $dmg"
echo "Appcast $out/appcast.xml"
echo "SHA-256: $sha"
echo
if [ $publish -eq 1 ]; then
  if [ $create_repo -eq 1 ]; then
    echo "Creating public repository github.com/$repo..."
    gh repo create "$repo" --public --source . --remote origin
  fi
  git push -u origin refs/heads/main:refs/heads/main
  echo "Publishing v$version..."
  gh release create "v$version" "$dmg" "$out/appcast.xml" -R "$repo" --target "$commit" --title "$app_name $version" --notes "$notes"
  git fetch -q --tags origin
  exit 0
fi
if [ "$(git rev-parse -q --verify refs/heads/main || true)" != "$commit" ]; then
  echo "Built from $commit, which is not main's tip; publish from main."
  exit 0
fi
echo "To publish, rerun on main with --publish, or push main ($commit) and run:"
# Single quotes are safe: version is digits and dots, the name is checked plain, and the notes contain no single quote.
echo "gh release create v$version 'build/release/$file_name-$version.dmg' build/release/appcast.xml -R $repo --target $commit --title '$app_name $version' --notes '$notes'"
