#!/bin/sh
# Local development only: copies extensions straight into a Senpwai data
# directory, bypassing repositories. Users install through
# Settings → Extensions instead.
# Usage: ./install.sh [extension...]   (defaults to every extension)
# SENPWAI_DATA overrides the target data directory (defaults to the macOS app's).
set -eu
cd "$(dirname "$0")"
data="${SENPWAI_DATA:-$HOME/Library/Containers/com.senpwai.app/Data/Library/Application Support/com.senpwai.app/SenpwaiData}"
if [ $# -eq 0 ]; then
  for manifest in */manifest.json; do set -- "$@" "${manifest%/manifest.json}"; done
fi
for id in "$@"; do
  [ -f "$id/manifest.json" ] || { echo "No extension named $id" >&2; exit 1; }
  rm -rf "$data/extensions/$id"
  mkdir -p "$data/extensions/$id"
  # Everything the index would ship: plain files, no dotfiles.
  find "$id" -maxdepth 1 -type f ! -name '.*' -exec cp {} "$data/extensions/$id/" \;
  echo "Installed $id into $data/extensions/$id"
done
