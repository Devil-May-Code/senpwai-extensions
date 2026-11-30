#!/bin/sh
# Type-checks every extension against extension-api.d.ts. Each index.js is a
# separate script sharing global names, so they are checked one at a time.
# Needs Node (npx); no package.json or install required.
set -eu
cd "$(dirname "$0")/.."
status=0
for script in */index.js; do
  echo "Checking $script"
  npx -y -p typescript@5.6.3 tsc --noEmit --strict --checkJs --allowJs \
    --target es2023 --lib es2023 "$script" extension-api.d.ts || status=1
done
exit $status
