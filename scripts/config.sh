# Sourced by run.sh and release.sh. setting NAME prints NAME's value from Config/Signing.xcconfig, with
# Config/Signing.local.xcconfig read last so it wins, as in Xcode. An xcconfig reads // as a comment, so a value with
# // in it is written /$()/ there; this turns it back.
setting() {
  local f
  for f in Config/Signing.xcconfig Config/Signing.local.xcconfig; do [ ! -f "$f" ] || cat "$f"; done \
    | sed -nE 's/^[[:space:]]*'"$1"'[[:space:]]*=[[:space:]]*(.*[^[:space:]])?[[:space:]]*$/\1/p' \
    | sed 's|/[$]()/|//|g' | tail -n 1
}

# The product name, which names the .app, its executable and the DMG.
app_name=$(setting SPOTTIES_APP_NAME)
printf '%s' "$app_name" | grep -Eqx '[A-Za-z0-9][A-Za-z0-9 ._-]*' \
  || { echo "SPOTTIES_APP_NAME in Config/Signing.xcconfig must be a plain name, got '$app_name'" >&2; exit 1; }
