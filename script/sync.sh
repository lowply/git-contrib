#!/bin/bash
set -euo pipefail

die() {
    echo "$*" >&2
    exit 1
}

publish=false
if [[ ${1:-} == --publish ]]; then
    publish=true
    shift
fi
[[ $# == 1 ]] || die "Usage: $0 [--publish] TAG"
tag=$1
[[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "Not a stable release tag: $tag"
ref="refs/tags/$tag"
upstream=${GIT_CONTRIB_UPSTREAM:-https://github.com/git/git.git}

cd "$(git rev-parse --show-toplevel)"
if $publish; then
    [[ $(git symbolic-ref --quiet HEAD) == refs/heads/main ]] ||
        die "Publishing requires the main branch"
fi

git diff --cached --quiet || die "The index has staged changes"
contrib_status=$(git status --porcelain --untracked-files=all --ignored=matching -- contrib)
[[ -z $contrib_status ]] || die "The contrib directory has local changes"

snapshot=$(mktemp -d)
trap 'rm -rf -- "$snapshot"' EXIT
git init --quiet --bare "$snapshot"
git --git-dir="$snapshot" fetch --depth=1 --no-tags --no-recurse-submodules -- "$upstream" "$ref"
tree=$(git --git-dir="$snapshot" rev-parse --verify FETCH_HEAD:contrib)
[[ $(git --git-dir="$snapshot" cat-file -t "$tree") == tree ]] ||
    die "$tag does not have a contrib tree"

if git show-ref --verify --quiet "$ref"; then
    [[ $(git rev-parse --verify "$ref:contrib") == "$tree" ]] ||
        die "$tag already exists with a different contrib tree"
    if $publish; then
        [[ $(git rev-parse --verify "$ref^{commit}") == "$(git rev-parse HEAD)" ]] ||
            die "$tag does not point to the current branch tip"
    fi
else
    # Transfer only contrib objects, without adding upstream shallow history to the mirror.
    git --git-dir="$snapshot" pack-objects --stdout --revs <<< "$tree" | git unpack-objects -q
    root=$(printf '040000 tree %s\tcontrib\n' "$tree" | git mktree)
    git restore --source="$root" --staged --worktree -- contrib
    [[ $(git write-tree --prefix=contrib/) == "$tree" ]] ||
        die "Staged contrib tree does not match $tag"

    if git diff --cached --quiet -- contrib; then
        echo "No contrib changes for $tag; tagging HEAD"
    else
        git commit -m "Import $tag"
    fi
    git tag -a "$tag" -m "Mirror of https://github.com/git/git/tree/$tag/contrib"
fi

if $publish; then
    git push --atomic --no-follow-tags origin HEAD:refs/heads/main "$ref:$ref"
fi
