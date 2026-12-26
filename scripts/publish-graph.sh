#!/usr/bin/env bash
# Put a packed contract graph (`make graph-pack`) on the repo's GitHub releases
# and print the two settings the hosted copy needs to fetch it. Every graph gets
# a release of its own, so a host that still names an older one keeps working.
#
# The graph holds public records only: no amounts, phones, emails or addresses
# (vindor-server/priv/graph/schema.sql).
set -euo pipefail

file=${1:?which file? run make graph-publish}
[[ -f "$file" ]] || { echo "publish-graph: no $file; run make graph-pack first" >&2; exit 1; }
command -v gh >/dev/null || { echo "publish-graph: install gh and run gh auth login" >&2; exit 1; }

sum=$(sha256sum "$file" | cut -d' ' -f1)
tag="graph-$(date -u +%Y-%m-%d)-${sum:0:8}"
repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner)

if gh release view "$tag" >/dev/null 2>&1; then
  echo "publish-graph: $tag is already there"
else
  # A pre-release, so it never shows as the latest version of Vindor.
  gh release create "$tag" "$file" --prerelease --title "Contract graph $(date -u +%Y-%m-%d)" \
    --notes "Who won and subcontracted what, from USAspending and SBA public files. No amounts. Built by \`make graph\`. sha256: $sum"
fi

cat <<TEXT

Now tell the host where it is. This restarts the site:

  fly secrets set -a vindor-site \\
    VINDOR_GRAPH_URL=https://github.com/$repo/releases/download/$tag/$(basename "$file") \\
    VINDOR_GRAPH_SHA256=$sum
TEXT
