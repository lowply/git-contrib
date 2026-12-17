#!/bin/bash
set -euo pipefail

script_dir=$(cd -- "$(dirname -- "$0")" && pwd)
cd "$(git rev-parse --show-toplevel)"
upstream=${GIT_CONTRIB_UPSTREAM:-https://github.com/git/git.git}
stable_ref='^refs/tags/v[0-9]+\.[0-9]+\.[0-9]+$'
publish=false

case "$#:${1:-}" in
    0:) ;;
    1:--publish) publish=true ;;
    *) echo "Usage: $0 [--publish]" >&2; exit 1 ;;
esac

if $publish; then
    mirror_refs=$(git ls-remote --tags --refs --sort=version:refname origin 'refs/tags/v*')
else
    mirror_refs=$(git for-each-ref --sort=version:refname \
        --format='%(objectname)%09%(refname)' 'refs/tags/v*')
fi

current=
while IFS=$'\t' read -r _ ref; do
    if [[ $ref =~ $stable_ref ]]; then
        current=$ref
    fi
done <<< "$mirror_refs"
if [[ -z $current ]]; then
    echo "No current stable mirror tag; bootstrap with sync.sh ${1:+$1 }TAG" >&2
    exit 1
fi
echo "Current version: ${current#refs/tags/}"

upstream_refs=$(git ls-remote --tags --refs --sort=version:refname -- "$upstream" 'refs/tags/v*')
found_current=false
while IFS=$'\t' read -r _ ref; do
    [[ $ref =~ $stable_ref ]] || continue
    if $found_current; then
        tag=${ref#refs/tags/}
        echo "Processing tag: $tag"
        "$script_dir/sync.sh" "$@" "$tag"
    elif [[ $ref == "$current" ]]; then
        found_current=true
    fi
done <<< "$upstream_refs"

if ! $found_current; then
    echo "Current mirror tag ${current#refs/tags/} was not found upstream" >&2
    exit 1
fi
