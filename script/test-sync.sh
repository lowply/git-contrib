#!/bin/bash
set -euo pipefail

scripts=$(cd -- "$(dirname -- "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=$GIT_AUTHOR_NAME GIT_COMMITTER_EMAIL=$GIT_AUTHOR_EMAIL

assert_equal() {
    if [[ $1 != "$2" ]]; then
        printf 'Expected %s, got %s\n' "$2" "$1" >&2
        exit 1
    fi
}

commit() {
    git add -A
    git commit -qm "$1"
}

assert_snapshot() {
    local git_dir=$1 tag=$2 actual expected
    actual=$(git --git-dir="$git_dir" rev-parse "$tag:contrib")
    expected=$(git -C "$GIT_CONTRIB_UPSTREAM" rev-parse "$tag:contrib")
    assert_equal "$actual" "$expected"
}

assert_no_tag() {
    if git --git-dir="$1" show-ref --verify --quiet "refs/tags/$2"; then
        echo "Unexpected tag $2 in $1" >&2
        exit 1
    fi
}

export GIT_CONTRIB_UPSTREAM="$tmp/upstream"
origin="$tmp/origin"
git init -q -b main "$GIT_CONTRIB_UPSTREAM"
git init -q -b main --bare "$origin"

cd "$GIT_CONTRIB_UPSTREAM"
mkdir contrib
echo original > contrib/removed
commit base
git tag v2.9.9
echo outside > unrelated
commit unrelated
git tag -am unchanged v2.10.0
git rm -q contrib/removed
mkdir -p contrib
echo added > contrib/added
commit replacement
git tag v2.10.1
echo prerelease > contrib/added
commit prerelease
git tag v2.11.0-rc0
echo stable > contrib/added
commit stable
git tag v2.11.0
echo next > contrib/added
commit next
git tag v2.11.1

git init -q -b main "$tmp/local"
cd "$tmp/local"
echo mirror > mirror-only
commit mirror
"$scripts/sync.sh" v2.9.9
git remote add origin "$origin"
git push -q origin main refs/tags/v2.9.9
baseline=$(git rev-parse HEAD)

"$scripts/sync.sh" v2.10.0
assert_equal "$(git rev-parse 'v2.10.0^{commit}')" "$baseline"
"$scripts/update.sh"
assert_equal "$(git --git-dir="$origin" rev-parse main)" "$baseline"
assert_no_tag "$origin" v2.10.0
assert_no_tag .git v2.11.0-rc0
[[ ! -e contrib/removed && -f mirror-only && ! -e unrelated ]]
assert_snapshot .git v2.10.1
assert_snapshot .git v2.11.0
assert_snapshot .git v2.11.1
assert_equal "$(git rev-parse --is-shallow-repository)" false

git clone -q "$origin" "$tmp/publisher"
cd "$tmp/publisher"
git tag -am unrelated unrelated
git config push.followTags true
cat > "$origin/hooks/update" <<'HOOK'
#!/bin/sh
[ "$1" != refs/tags/v2.10.1 ]
HOOK
chmod +x "$origin/hooks/update"

if "$scripts/update.sh" --publish; then
    echo "Expected the rejected tag push to fail the update" >&2
    exit 1
fi
assert_equal "$(git --git-dir="$origin" rev-parse main)" "$baseline"
assert_snapshot "$origin" v2.10.0
assert_no_tag "$origin" v2.10.1
assert_no_tag .git v2.11.0

rm -- "$origin/hooks/update"
git -C "$GIT_CONTRIB_UPSTREAM" tag v2.9.10 v2.9.9
"$scripts/update.sh" --publish
for tag in v2.10.1 v2.11.0 v2.11.1; do
    assert_snapshot "$origin" "$tag"
done
assert_no_tag "$origin" unrelated
assert_no_tag "$origin" v2.9.10
assert_no_tag "$origin" v2.11.0-rc0
published=$(git --git-dir="$origin" rev-parse 'v2.11.1^{commit}')
assert_equal "$(git --git-dir="$origin" rev-parse main)" "$published"
"$scripts/update.sh" --publish
assert_equal "$(git --git-dir="$origin" rev-parse main)" "$published"
echo "Mirror sync tests passed"
