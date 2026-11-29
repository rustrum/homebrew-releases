#!/usr/bin/env bash
#
# bump-formula.sh - update a single Homebrew formula to the newest release.
#
# For a given formula (*.rb) this script:
#   1. reads its `homepage` (a GitHub repo) and current `version`
#   2. asks the GitHub API for the latest release tag
#   3. if the release is newer, rewrites `version` and recomputes the
#      `sha256` of every `url` in the formula (arch blocks included)
#   4. leaves the file untouched when there is nothing to bump
#
# It relies only on curl, jq and sha256sum (all present on ubuntu-latest).
#
# Usage:
#   ./bump-formula.sh Formula/apate.rb
#
# Environment:
#   GITHUB_TOKEN   optional, raises the GitHub API rate limit
#   DRY_RUN=1      print what would change without writing the file
#
set -euo pipefail

FORMULA="${1:-}"
if [[ -z "$FORMULA" || ! -f "$FORMULA" ]]; then
    echo "usage: $0 <path-to-formula.rb>" >&2
    exit 2
fi

log() { printf '%s\n' "$*" >&2; }
die() { log "error: $*"; exit 1; }

# --- read static fields from the formula -------------------------------------

homepage="$(grep -oE '^[[:space:]]*homepage[[:space:]]+"[^"]+"' "$FORMULA" | head -n1 | sed -E 's/.*"([^"]+)".*/\1/')"
current="$(grep -oE '^[[:space:]]*version[[:space:]]+"[^"]+"' "$FORMULA" | head -n1 | sed -E 's/.*"([^"]+)".*/\1/')"

[[ -n "$homepage" ]] || die "no homepage found in $FORMULA"
[[ -n "$current" ]]  || die "no version found in $FORMULA"

# homepage is expected to be a GitHub repository, e.g. https://github.com/owner/repo
repo="$(printf '%s' "$homepage" | sed -E 's#^https?://(www\.)?github\.com/##; s#/$##; s#\.git$##')"
[[ "$repo" == */* ]] || die "homepage '$homepage' is not a GitHub repository"

log "formula:  $FORMULA"
log "repo:     $repo"
log "current:  $current"

# --- ask GitHub for the latest release ---------------------------------------

api="https://api.github.com/repos/$repo/releases/latest"
curl_args=(-sSL -H "Accept: application/vnd.github+json")
[[ -n "${GITHUB_TOKEN:-}" ]] && curl_args+=(-H "Authorization: Bearer $GITHUB_TOKEN")

release="$(curl "${curl_args[@]}" "$api")" || die "failed to query $api"

tag="$(printf '%s' "$release" | jq -r '.tag_name // empty')"
[[ -n "$tag" ]] || die "could not read latest tag from $api (response: $(printf '%s' "$release" | jq -rc '.message // .'))"

latest="${tag#v}"          # strip a leading 'v' (v0.3.0 -> 0.3.0)
log "latest:   $latest (tag: $tag)"

if [[ "$latest" == "$current" ]]; then
    log "already up to date"
    exit 0
fi

# compare version tokens numerically; quit if the release is not newer
is_newer() { # $1 = latest, $2 = current
    [[ "$1" == "$2" ]] && return 1
    verl="$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n1)"
    [[ "$verl" == "$1" ]]
}
is_newer "$latest" "$current" || { log "latest ($latest) is not newer than ($current); skipping"; exit 0; }

# --- compute new sha256 for every url and rewrite the formula ----------------

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
cp "$FORMULA" "$tmp"

changed_any=0
pending_url=""     # a url seen, waiting for its matching sha256 line
sha=""             # sha256 computed for the pending url

while IFS= read -r line; do

    if [[ "$line" =~ ^[[:space:]]*url[[:space:]]+\"([^\"]+)\" ]]; then
        raw="${BASH_REMATCH[1]}"
        # keep #{version} in the formula (idiomatic Homebrew); only resolve it
        # to a concrete URL for downloading the artifact
        url="${raw//\#\{version\}/$latest}"
        log "downloading $url"
        sha="$(curl -sSL "$url" | sha256sum | awk '{print $1}')" \
            || die "failed to download $url"
        [[ -n "$sha" ]] || die "empty sha256 for $url"
        pending_url="$url"
        printf '%s\n' "$line" >>"$tmp.new"
        continue
    fi

    if [[ -n "$pending_url" && "$line" =~ ^([[:space:]]*sha256[[:space:]]+\")([^\"]+)(\".*) ]]; then
        newline="${BASH_REMATCH[1]}${sha}${BASH_REMATCH[3]}"
        if [[ "$newline" != "$line" ]]; then changed_any=1; fi
        printf '%s\n' "$newline" >>"$tmp.new"
        pending_url=""
        continue
    fi

    printf '%s\n' "$line" >>"$tmp.new"
done <"$tmp"

# bump the version line (portable: no GNU-only sed -E backrefs)
if grep -qE "^[[:space:]]*version[[:space:]]+\"$current\"" "$tmp.new"; then
    awk -v new="$latest" '
        !done && $0 ~ /^[[:space:]]*version[[:space:]]+"/ {
            sub(/"[^"]*"/, "\"" new "\"")
            done = 1
        }
        { print }
    ' "$tmp.new" > "$tmp.new.ver" && mv "$tmp.new.ver" "$tmp.new"
    changed_any=1
fi

if [[ "$changed_any" -eq 0 ]]; then
    log "nothing changed"
    exit 0
fi

if [[ "${DRY_RUN:-}" == "1" ]]; then
    log "DRY_RUN: would update $FORMULA to $latest"
    diff -u "$FORMULA" "$tmp.new" >&2 || true
    exit 0
fi

mv "$tmp.new" "$FORMULA"
log "updated $FORMULA: $current -> $latest"