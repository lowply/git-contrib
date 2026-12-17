# git-contrib

This repository is a mirror of the contrib directory of [git/git](https://github.com/git/git).

## Syncing

Import a single stable release or catch up on all newer stable releases. Both commands create local commits and tags without pushing. For local imports, configure Git with a public or GitHub noreply email address.

```sh
./script/sync.sh v2.55.0
./script/update.sh
```

The scheduled workflow runs on `main` and publishes each release's branch update and tag together. Releases with identical `contrib` trees reuse the current commit. Catch-up follows stable version order; it skips prereleases and older maintenance releases once the mirror has advanced past their version.

To list upstream tags in version order:

```sh
git ls-remote --tags --refs --sort=version:refname https://github.com/git/git.git 'refs/tags/v*'
```
