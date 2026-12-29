#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

bump_patch() {
    local version="${1#v}"
    local major minor patch
    IFS=. read -r major minor patch <<< "$version"
    if [[ -z "${major:-}" || -z "${minor:-}" || -z "${patch:-}" ]]; then
        echo "4.0.0"
        return
    fi
    echo "${major}.${minor}.$((patch + 1))"
}

resolve_version() {
    if [[ -n "${1:-}" ]]; then
        echo "${1#v}"
        return
    fi
    if [[ -n "${LOCAL_BUILD_VERSION:-}" ]]; then
        echo "${LOCAL_BUILD_VERSION#v}"
        return
    fi

    local latest_tag changelog_version
    latest_tag="$(git tag --list 'v*' --sort=-version:refname | head -n 1 || true)"
    changelog_version="$(grep -m1 -E '^## [0-9]+\.[0-9]+\.[0-9]+' CHANGELOG.md 2>/dev/null | sed -E 's/^## ([0-9]+\.[0-9]+\.[0-9]+).*/\1/' || true)"

    if [[ -z "$latest_tag" ]]; then
        echo "${changelog_version:-4.0.0}"
    elif [[ -z "$changelog_version" ]]; then
        bump_patch "$latest_tag"
    else
        local newest
        newest="$(printf '%s\n%s\n' "${latest_tag#v}" "$changelog_version" | sort -V | tail -n 1)"
        if [[ "$changelog_version" == "$newest" && "$changelog_version" != "${latest_tag#v}" ]]; then
            echo "$changelog_version"
        else
            bump_patch "$latest_tag"
        fi
    fi
}

VERSION="$(resolve_version "${1:-}")"
BUILD_NUMBER="${LOCAL_BUILD_NUMBER:-$(git rev-list --count HEAD)}"
DERIVED_DATA="$ROOT/.build/DerivedData"
OUT_DIR="$ROOT/.build/local"
BUILD_LOG="$OUT_DIR/build.log"

mkdir -p "$OUT_DIR"

echo "==> Building TomatoBar ${VERSION} (build ${BUILD_NUMBER}) for local testing..."
echo "    Commit: $(git rev-parse --short HEAD)$(git diff --quiet || echo ' (working tree has uncommitted changes)')"

set +e
SWIFTC_DISABLE_SANDBOX=1 xcodebuild \
    -project TomatoBar.xcodeproj \
    -scheme TomatoBar \
    -configuration Release \
    -destination 'platform=macOS' \
    -derivedDataPath "$DERIVED_DATA" \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    CODE_SIGN_STYLE=Manual \
    CODE_SIGN_IDENTITY="-" \
    DEVELOPMENT_TEAM="" \
    ARCHS=arm64 \
    OTHER_SWIFT_FLAGS='$(inherited) -disable-sandbox' \
    build > "$BUILD_LOG" 2>&1
BUILD_STATUS=$?
set -e

if [[ $BUILD_STATUS -ne 0 ]]; then
    echo "Local build failed. Log: $BUILD_LOG" >&2
    grep -nE 'error:|BUILD FAILED' "$BUILD_LOG" | tail -n 20 >&2 || tail -n 30 "$BUILD_LOG" >&2
    exit "$BUILD_STATUS"
fi

APP="$DERIVED_DATA/Build/Products/Release/TomatoBar.app"
HELPER="$APP/Contents/Library/LoginItems/LaunchAtLoginHelper.app"
test -d "$APP"

xattr -cr "$APP"
if [[ -d "$HELPER" ]]; then
    codesign --force --sign - --timestamp=none "$HELPER"
fi
codesign --force --sign - --timestamp=none \
    --entitlements "$ROOT/TomatoBar/TomatoBar.entitlements" "$APP"
codesign --verify --deep --strict "$APP"

OUT_APP="$OUT_DIR/TomatoBar.app"
OUT_ZIP="$OUT_DIR/TomatoBar-${VERSION}-local.zip"
rm -rf "$OUT_APP"
rm -f "$OUT_ZIP" "$OUT_ZIP.sha256"
ditto "$APP" "$OUT_APP"
codesign --verify --deep --strict "$OUT_APP"
ditto -c -k --sequesterRsrc --keepParent "$OUT_APP" "$OUT_ZIP"
(cd "$OUT_DIR" && shasum -a 256 "$(basename "$OUT_ZIP")" > "$(basename "$OUT_ZIP").sha256")

cat > "$OUT_DIR/build-info.txt" <<EOF
version=${VERSION}
build=${BUILD_NUMBER}
commit=$(git rev-parse HEAD)
dirty=$(git diff --quiet && echo false || echo true)
built_at=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
sha256=$(awk '{print $1}' "$OUT_ZIP.sha256")
EOF

echo "==> Local build ready:"
echo "    App:     $OUT_APP"
echo "    Zip:     $OUT_ZIP"
echo "    Version: ${VERSION} (${BUILD_NUMBER})"
echo "    Open:    open \"$OUT_APP\""
