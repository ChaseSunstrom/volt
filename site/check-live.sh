#!/bin/sh
# Checks the published site the way a reader's browser gets it: the pages come, each says it's at
# the address it's at, and everything they load or link to on the site is there. A site made for
# another path (its repository was renamed, or it moved to a domain of its own) builds and deploys
# without an error, and is served with no styles, no scripts and no working links: this fails then.
#
#   site/check-live.sh URL [BUILD]
#
# With BUILD, waits up to five minutes for URL's build.txt to say it (the Pages workflow writes the
# commit there), so what's checked is that deployment and not the one before.
set -eu

url=${1%/}/
build=${2:-}
origin=$(printf '%s\n' "$url" | sed 's|^\([a-z]*://[^/]*\).*|\1|')
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

get() { curl -sS --retry 4 --max-time 30 "$@"; }

if [ -n "$build" ]; then
  tries=30
  # (the query keeps a cache from answering with the last deployment's)
  until [ "$(get -f "${url}build.txt?$build-$tries" 2>/dev/null || true)" = "$build" ]; do
    tries=$((tries - 1))
    if [ $tries -eq 0 ]; then
      echo "${url}build.txt never said $build" >&2
      exit 1
    fi
    sleep 10
  done
fi

failed=0
fail() {
  echo "$1" >&2
  failed=1
}

# a page, its status, and the page it says it is (none for a page that isn't there)
: >"$work/links"
page() {
  code=$(get -o "$work/page" -w '%{http_code}' "$url$1") || code=000
  [ "$code" = "$2" ] || fail "$url$1: $code, not $2"
  canonical=$(sed -n 's/.*<link rel="canonical" href="\([^"]*\)".*/\1/p' "$work/page")
  [ "$canonical" = "$3" ] || fail "$url$1 says it's at '$canonical', not '$3'"
  # what it loads and links to: href and src, and the pictures and addresses in its head
  grep -o '\(href\|src\|content\)="[^"#]*' "$work/page" | sed 's/^[a-z]*="//' | grep -e '^/' -e "^$origin/" >>"$work/links" ||
    fail "$url$1 links to nothing"
}
page "" 200 "$url"
page guide/basics/ 200 "${url}guide/basics/"
page std/vec/ 200 "${url}std/vec/"
page no/such/page/ 404 ""

# (the menu, on each of them, links every page)
sed "s|^/|$origin/|" "$work/links" | sort -u >"$work/targets"
for file in sitemap.xml search.json search.js; do
  echo "$url$file"
done >>"$work/targets"
xargs -P 8 -n 1 curl -sS --retry 4 --max-time 30 -o /dev/null -w '%{http_code} %{url_effective}\n' <"$work/targets" >"$work/codes" || true
grep -v '^200 ' "$work/codes" >"$work/bad" && {
  cat "$work/bad" >&2
  fail "$(wc -l <"$work/bad" | tr -d ' ') of the site's own links don't answer 200"
}

[ $failed -eq 0 ] && echo "$url: $(wc -l <"$work/codes" | tr -d ' ') pages and files, all there"
exit $failed
