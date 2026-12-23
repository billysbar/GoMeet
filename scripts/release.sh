#!/usr/bin/env bash
# Build an ad-hoc signed, universal GoMeet release zip in dist/, plus the
# Homebrew cask (dist/gomeet.rb) for it.
#
# Usage: scripts/release.sh [--skip-tests]
#
# Requires a clean tracked tree with HEAD tagged v<MARKETING_VERSION>.
# This does not publish anything; it prints the `gh release create`
# command to run once you've tested the zip, then the steps for copying the
# cask to the tap.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

RUN_TESTS=1
for arg in "$@"; do
  case "$arg" in
    --skip-tests) RUN_TESTS=0 ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

die() { echo "error: $*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }

# write_cask <version> <sha256> <output file>
# The heredoc is quoted because #{version} and {{appdir}} are for Homebrew;
# only the @...@ placeholders are filled in here.
write_cask() {
  local version="$1" sha="$2" out="$3"
  [[ "$version" =~ ^[0-9]+(\.[0-9]+)*$ ]] || die "unexpected version for the cask: $version"
  [[ "$sha" =~ ^[0-9a-f]{64}$ ]] || die "unexpected SHA-256 for the cask: $sha"
  sed -e "s/@VERSION@/$version/" -e "s/@SHA256@/$sha/" > "$out" <<'CASK'
cask "gomeet" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/billysbar/GoMeet/releases/download/v#{version}/GoMeet-#{version}.zip"
  name "GoMeet"
  desc "Menu bar app for today's meetings, with alerts before each one"
  homepage "https://github.com/billysbar/GoMeet"

  depends_on macos: :sequoia

  app "GoMeet.app"

  # The app is ad-hoc signed and not notarised, so macOS would block it.
  postflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}/GoMeet.app"]
  end

  uninstall quit: "dev.gomeet.GoMeet"

  zap trash: "~/Library/Application Support/GoMeet"
end
CASK
  ruby -c "$out" >/dev/null || die "generated cask isn't valid Ruby: $out"
}

command -v xcodebuild >/dev/null || die "xcodebuild not found (install Xcode)."
command -v xcodegen  >/dev/null || die "xcodegen not found (brew install xcodegen)."

VERSION="$(sed -n 's/^ *MARKETING_VERSION: *"\(.*\)"/\1/p' project.yml | head -1)"
[[ -n "$VERSION" ]] || die "couldn't read MARKETING_VERSION from project.yml."
TAG="v$VERSION"

git diff --quiet HEAD || die "tracked files have uncommitted changes; commit first."
[[ "$(git rev-parse -q --verify "refs/tags/$TAG^{commit}" || true)" == "$(git rev-parse HEAD)" ]] \
  || die "HEAD isn't tagged $TAG. Run: git tag $TAG"

BUILT="$REPO_ROOT/build/Build/Products/Release/GoMeet.app"
ZIP="$REPO_ROOT/dist/GoMeet-$VERSION.zip"
CASK="$REPO_ROOT/dist/gomeet.rb"

step "Generating Xcode project"
xcodegen generate --quiet

if [[ $RUN_TESTS -eq 1 ]]; then
  step "Running tests"
  xcodebuild -scheme GoMeet -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath build test -quiet \
    || die "tests failed; nothing built."
fi

step "Building Release (arm64 + x86_64, ad-hoc signed)"
rm -rf "$BUILT"
xcodebuild -scheme GoMeet -configuration Release -destination "generic/platform=macOS" \
  -derivedDataPath build ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build -quiet
[[ -d "$BUILT" ]] || die "build product not found at $BUILT"

step "Verifying"
codesign --verify --deep --strict "$BUILT" || die "built app failed signature verification."
archs="$(lipo -archs "$BUILT/Contents/MacOS/GoMeet")"
[[ "$archs" == *arm64* && "$archs" == *x86_64* ]] || die "expected a universal binary, got: $archs"
built_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$BUILT/Contents/Info.plist")"
[[ "$built_version" == "$VERSION" ]] || die "app reports version $built_version, expected $VERSION."
echo "Version $built_version, architectures: $archs"

step "Packaging"
mkdir -p dist
rm -f "$ZIP" "$ZIP.sha256" "$CASK"
ditto -c -k --keepParent "$BUILT" "$ZIP"
(cd dist && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")
cat "$ZIP.sha256"
SHA="$(cut -d ' ' -f 1 "$ZIP.sha256")"
write_cask "$VERSION" "$SHA" "$CASK"

cat <<MSG

Built $ZIP
and   $CASK

Before publishing, test it as a user would: copy the zip to another Mac (or
download it from a draft release), unzip, move to /Applications, and follow
the README's install steps. A downloaded file carries the quarantine flag; a
locally built one doesn't.

Then publish (after pushing the tag):
  git push origin $TAG
  gh release create $TAG "$ZIP" "$ZIP.sha256" --title "GoMeet $VERSION" --notes-file <notes.md> --prerelease

Once the release is published (not a draft), update the Homebrew tap. The cask
only works with this exact zip, so if you rebuild, use the new cask too.

1. Check the published zip; this must print $SHA:
  curl -fsSL "https://github.com/billysbar/GoMeet/releases/download/$TAG/GoMeet-$VERSION.zip" | shasum -a 256

2. Copy the cask into a fresh clone of the tap and check it:
  TAP="\$(mktemp -d)/homebrew-tap"
  git clone https://github.com/billysbar/homebrew-tap.git "\$TAP"
  mkdir -p "\$TAP/Casks"
  cp "$CASK" "\$TAP/Casks/gomeet.rb"
  brew style "\$TAP/Casks/gomeet.rb"
  git -C "\$TAP" diff

3. Commit and push. The tap is public, so use the noreply address:
  git -C "\$TAP" config user.email 6805060+billysbar@users.noreply.github.com
  git -C "\$TAP" add Casks/gomeet.rb
  git -C "\$TAP" commit -m "gomeet $VERSION"
  git -C "\$TAP" push origin main
MSG
