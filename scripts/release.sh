#!/usr/bin/env bash
# Cut a release for the version in Info.plist: test, build, smoke-test, zip.
# Prints the tag/push/gh commands; runs them only with --publish.
set -euo pipefail

cd "$(dirname "$0")/.."

PUBLISH=0
case "${1:-}" in
    "") ;;
    --publish) PUBLISH=1 ;;
    *) echo "usage: $0 [--publish]" >&2; exit 2 ;;
esac

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)"
TAG="v${VERSION}"
ZIP="WhisperDictate.zip"

fail() { echo "error: $*" >&2; exit 1; }

[[ -z "$(git status --porcelain)" ]] || fail "working tree is dirty"
git fetch --quiet --no-tags origin
upstream="$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null)" \
    || fail "branch has no upstream"
read -r behind ahead < <(git rev-list --left-right --count "${upstream}...HEAD")
[[ "${behind}" -eq 0 && "${ahead}" -eq 0 ]] \
    || fail "branch is ${ahead} ahead and ${behind} behind ${upstream}"
! git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null || fail "tag ${TAG} already exists locally"
! git ls-remote --exit-code --tags origin "refs/tags/${TAG}" >/dev/null || fail "tag ${TAG} already exists on origin"

echo "==> releasing ${TAG}"
./scripts/test.sh
./build.sh
./scripts/smoke-runtime.sh WhisperDictate.app
rm -f "${ZIP}"
ditto -c -k --sequesterRsrc --keepParent WhisperDictate.app "${ZIP}"
echo "==> packaged ${ZIP}"

commands=(
    "git tag -a ${TAG} -m ${TAG}"
    "git push origin ${TAG}"
    "gh release create ${TAG} ${ZIP} --title ${TAG} --generate-notes"
)
if [[ "${PUBLISH}" -eq 0 ]]; then
    echo "Dry run. To publish, rerun with --publish, which runs:"
    printf '    %s\n' "${commands[@]}"
    exit 0
fi

git tag -a "${TAG}" -m "${TAG}"
git push origin "${TAG}"
gh release create "${TAG}" "${ZIP}" --title "${TAG}" --generate-notes
