#!/bin/bash
# Copy the script, and everything the server's podcasts read, from this Mac to echo-dash.
# Run it after changing the script, a server podcast's sources folder, USER.md or a context file.
# The server keeps its own state, notes, digests and episodes: this never touches them. See DEPLOYMENT.md.
set -euo pipefail
cd "$(dirname "$0")/.."
read -r HOST ROOT PODCASTS < <(python3 -c '
import json
h = json.load(open("podcast-digest/settings.json"))["audio"]["cloud"]["hub"]
print(h["ssh"], h["root"].rstrip("/"), " ".join(h.get("podcasts", [])))')
DEST=$(dirname "$ROOT")   # /opt/podcast-tool
RS=(rsync -a --chmod=u+rwX,go+rX,go-w)

ssh "$HOST" "mkdir -p $DEST/context $ROOT/logs $(for p in $PODCASTS; do printf '%s ' "$DEST/sources/$p" "$ROOT/podcasts/$p"; done)"
"${RS[@]}" podcast-digest/podcast podcast-digest/artwork.svg "$HOST:$ROOT/"
"${RS[@]}" USER.md "$HOST:$DEST/"
# Context files named in this Mac's settings.json live in other repos: the server reads its copies in context/.
python3 -c '
import json, os
for f in json.load(open("podcast-digest/settings.json")).get("context_files", []):
    print(os.path.expanduser(f))' | while read -r f; do
  if [ -f "$f" ]; then "${RS[@]}" "$f" "$HOST:$DEST/context/"; else echo "Skipped missing context file: $f" >&2; fi
done
for p in $PODCASTS; do
  "${RS[@]}" --delete "sources/$p/" "$HOST:$DEST/sources/$p/"
  # config.json and profile.md are built from the sources folder by /generate-podcast on this Mac
  "${RS[@]}" "podcast-digest/podcasts/$p/config.json" "podcast-digest/podcasts/$p/profile.md" "$HOST:$ROOT/podcasts/$p/"
  ssh "$HOST" "/usr/bin/python3 $ROOT/podcast schedule $p"
done
echo "Pushed to $HOST: script, USER.md, context files and sources for: $PODCASTS"
