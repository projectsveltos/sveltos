#!/usr/bin/env bash
# Adds <meta name="robots" content="noindex"> to every page of the documentation
# versions that should not show up in search results.
#
# Kept indexable: main, and the version that carries the "latest" alias (the pages
# under /latest/ declare that version as their canonical, so it must stay indexable).
# Every other version is a near copy of the same pages, which Google reports as
# duplicates.
#
# The script is idempotent: pages that already have a robots meta tag are skipped.
#
# Usage: noindex-old-versions.sh <directory holding the gh-pages content>

set -euo pipefail

site_dir="${1:?usage: $0 <directory holding the gh-pages content>}"
cd "${site_dir}"

indexed_versions=$(jq -r '.[]
  | select(.version == "main" or ((.aliases // []) | index("latest")))
  | .version' versions.json)

for version in $(jq -r '.[].version' versions.json); do
  if echo "${indexed_versions}" | grep -qx "${version}"; then
    echo "Keep indexable: ${version}"
    continue
  fi

  if [ ! -d "${version}" ]; then
    echo "Skip ${version}: no such directory"
    continue
  fi

  # The count is only informational. grep -L exit codes differ between BSD and GNU grep,
  # so make sure they cannot abort the script.
  pages_to_change=$({ grep -rL --include='*.html' 'name="robots"' "${version}" || true; } | wc -l | tr -d ' ')
  echo "Noindex ${version}: ${pages_to_change} pages"

  find "${version}" -name '*.html' -type f -exec \
    perl -0pi -e 's|<head>|<head>\n    <meta name="robots" content="noindex">| unless /name="robots"/' {} +
done
