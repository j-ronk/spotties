#!/bin/bash
# Usage: Tests/Scripts/release-tests.sh
# The appcast generator against a fixture, and release.sh's early checks against stub Sparkle tools in a scratch copy
# of the repo. Nothing here reads the Keychain or the network: each stub generate_keys keeps its "key" in a file.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$(pwd)
here=Tests/Scripts
passed=0 failed=0
pass() { passed=$((passed + 1)); }
flunk() { failed=$((failed + 1)); echo "  FAILED $*"; }

work=$(mktemp -d)
trap '/bin/rm -rf "$work"' EXIT

# --- appcast.py
args=(--title Spotties --version 1.2.0 --build 321 --min-system 26.0 --length 4815162
      --signature 'c2lnbmF0dXJlK2Zvci90ZXN0cw=='
      --url https://github.com/example/spotties/releases/download/v1.2.0/Spotties-1.2.0.dmg
      --notes-url https://github.com/example/spotties/releases/tag/v1.2.0 --date 1797379200)
/usr/bin/python3 scripts/appcast.py "${args[@]}" > "$work/appcast.xml"
if diff -u "$here/appcast-expected.xml" "$work/appcast.xml"; then pass; else flunk "appcast differs from fixture"; fi
if xmllint --noout "$work/appcast.xml" 2>/dev/null; then pass; else flunk "appcast is not well-formed"; fi

# An arm64-only build tells Sparkle so; without --hardware there's no requirement at all.
/usr/bin/python3 scripts/appcast.py "${args[@]}" --hardware arm64 > "$work/arm.xml"
if grep -qx '      <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>' "$work/arm.xml" \
  && xmllint --noout "$work/arm.xml" 2>/dev/null && ! grep -q hardware "$work/appcast.xml"; then pass
else flunk "appcast hardware requirement"; fi

# Characters XML reserves are escaped, in text and in attributes.
/usr/bin/python3 scripts/appcast.py --title 'A&B' --version 1.0 --build 1 --min-system 26.0 --length 1 --signature 'a"b' \
  --url 'https://example.com/x?a=1&b=2' --notes-url 'https://example.com/<n>' --date 0 > "$work/escaped.xml"
if xmllint --noout "$work/escaped.xml" 2>/dev/null \
  && grep -q 'url="https://example.com/x?a=1&amp;b=2"' "$work/escaped.xml" \
  && grep -q '<title>A&amp;B</title>' "$work/escaped.xml" \
  && grep -q '&lt;n&gt;' "$work/escaped.xml"; then pass; else flunk "appcast escaping"; fi

if /usr/bin/python3 scripts/appcast.py --title T --version 1.0 --build 1 --min-system 26.0 --length 0 --signature x \
     --url u --notes-url n >/dev/null 2>&1; then flunk "appcast accepted a zero length"; else pass; fi

# --- release.sh early checks, in a scratch repo so a key the script writes never touches the real config.
# fresh <configured key>: a new scratch repo whose Config/Signing.xcconfig has that public key. Prints its path.
n=0
fresh() {
  n=$((n + 1))
  local dir="$work/repo$n"
  mkdir -p "$dir/scripts" "$dir/Config"
  cp scripts/release.sh scripts/config.sh scripts/appcast.py "$dir/scripts/"
  sed -E 's|^(SPOTTIES_UPDATE_PUBLIC_KEY =).*$|\1 '"$1"'|' Config/Signing.xcconfig > "$dir/Config/Signing.xcconfig"
  echo "$dir"
}

# stub <name> [key]: Sparkle tools whose generate_keys holds key (none if left out) and makes "NEW//key=" on demand.
stub() {
  local dir="$work/bin-$1"
  mkdir -p "$dir"
  printf '#!/bin/bash\nexit 0\n' > "$dir/sign_update"
  cat > "$dir/generate_keys" <<'STUB'
#!/bin/bash
store="$(dirname "$0")/key"
[ "$1" = --account ] && [ "$2" = spotties ] || { echo "stub: wrong account '$2'" >&2; exit 3; }
if [ "${3:-}" = -p ]; then
  [ -s "$store" ] || { echo "ERROR: No existing signing key found!"; exit 1; }
  cat "$store"
else
  echo 'NEW//key=' > "$store"
fi
STUB
  if [ $# -gt 1 ]; then printf '%s\n' "$2" > "$dir/key"; fi
  chmod +x "$dir/sign_update" "$dir/generate_keys"
  echo "$dir"
}

# expect_one_line_failure <name> <repo> <bin> <expected text>
expect_one_line_failure() {
  local name=$1 repo=$2 bin=$3 want=$4 status=0 err
  err=$(SPOTTIES_SPARKLE_BIN="$bin" "$repo/scripts/release.sh" 9.9.9 2>&1 >/dev/null) || status=$?
  if [ $status -ne 1 ]; then flunk "$name: exit $status, expected 1 ($err)"; return 1; fi
  if [ "$(printf '%s\n' "$err" | wc -l | tr -d ' ')" != 1 ]; then flunk "$name: more than one line: $err"; return 1; fi
  if ! grep -qF -- "$want" <<<"$err"; then flunk "$name: '$err' lacks '$want'"; return 1; fi
  pass
}

mkdir -p "$work/empty"
expect_one_line_failure "missing tools" "$(fresh abc=)" "$work/empty" "sign_update and generate_keys not found" || true
# A Keychain key that isn't the one the build is configured with.
expect_one_line_failure "key mismatch" "$(fresh abc=)" "$(stub mismatch 'not-the-configured-key')" \
  "SPOTTIES_UPDATE_PUBLIC_KEY" || true
# A configured key whose private half is gone must never be silently replaced: installed copies would reject updates.
repo=$(fresh abc=)
if expect_one_line_failure "lost key" "$repo" "$(stub lost)" "restore it from your backup"; then
  if grep -qx 'SPOTTIES_UPDATE_PUBLIC_KEY = abc=' "$repo/Config/Signing.xcconfig"; then pass; else flunk "lost key: config changed"; fi
fi
# First run: no key anywhere, so the script makes one and writes it, // escaped, into the committed config.
repo=$(fresh '')
bin=$(stub first)
if expect_one_line_failure "first run" "$repo" "$bin" "made Sparkle update key 'spotties'"; then
  if grep -qx 'SPOTTIES_UPDATE_PUBLIC_KEY = NEW/$()/key=' "$repo/Config/Signing.xcconfig"; then pass
  else flunk "first run: config has $(grep UPDATE_PUBLIC_KEY "$repo/Config/Signing.xcconfig")"; fi
  # The rerun gets past the key check: the next failure is about the missing local config.
  expect_one_line_failure "after first run" "$repo" "$bin" "Signing.local.xcconfig is missing" || true
fi

# A Keychain that can't be read (locked, or a denied prompt) must never lead to a new key.
repo=$(fresh '')
bin=$(stub locked)
printf '#!/bin/bash\necho "ERROR: User interaction is not allowed." >&2\nexit 1\n' > "$bin/generate_keys"
if expect_one_line_failure "locked keychain" "$repo" "$bin" "generate_keys --account spotties -p failed"; then
  if grep -Eqx 'SPOTTIES_UPDATE_PUBLIC_KEY = ?' "$repo/Config/Signing.xcconfig"; then pass; else flunk "locked keychain: config changed"; fi
fi

# A local config overrides the committed one, and /$()/ reads back as //.
repo=$(fresh 'base=')
printf 'SPOTTIES_UPDATE_PUBLIC_KEY = lo/$()/cal=\n' > "$repo/Config/Signing.local.xcconfig"
got=$(cd "$repo" && . scripts/config.sh && setting SPOTTIES_UPDATE_PUBLIC_KEY)
if [ "$got" = 'lo//cal=' ]; then pass; else flunk "setting read '$got'"; fi

# A name that can't be a file name stops everything.
repo=$(fresh abc=)
sed -i '' 's|^SPOTTIES_APP_NAME = .*|SPOTTIES_APP_NAME = ../x|' "$repo/Config/Signing.xcconfig"
expect_one_line_failure "bad name" "$repo" "$(stub name abc=)" "SPOTTIES_APP_NAME" || true

# Publishing pushes main and nothing else, and both ways of publishing upload the appcast with the DMG; without it
# the app's feed URL is a 404.
if grep -q '^  git push -u origin refs/heads/main:refs/heads/main$' scripts/release.sh \
  && [ "$(grep -c 'git push' scripts/release.sh)" = 1 ] \
  && ! grep -q -- '--push' scripts/release.sh; then pass; else flunk "publish pushes something other than main"; fi
if grep -q '^  gh release create "v$version" "$dmg" "$out/appcast.xml" ' scripts/release.sh \
  && grep -q "^echo \"gh release create v\$version 'build/release/\$file_name-\$version.dmg' build/release/appcast.xml " scripts/release.sh
then pass; else flunk "a gh release create line does not upload appcast.xml"; fi

echo "release script tests: $passed passed, $failed failed"
[ $failed -eq 0 ]
