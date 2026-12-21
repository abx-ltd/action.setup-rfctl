#!/usr/bin/env bash
# Set up rfci on a GitHub Actions runner. Run by action.yml; see README.md.
#
#   1. Download the rfctl tarball of a release for this runner's platform, and its .sha256.
#   2. Check the tarball against it.
#   3. Put the binaries `tools` names (rfci by default) on PATH, for the steps after this one.
#
# Inputs arrive as SETUP_RFCTL_* variables (not RFCTL_*, which rfctl and rfci read).

set -euo pipefail

fail() {
  echo "::error title=$1::$2"
  exit 1
}

token=${SETUP_RFCTL_TOKEN:-}
version=${SETUP_RFCTL_VERSION:-latest}
tools=${SETUP_RFCTL_TOOLS:-rfci}
repository=${SETUP_RFCTL_REPOSITORY:-}
require_checksum=${SETUP_RFCTL_REQUIRE_CHECKSUM:-true}

case "$require_checksum" in
  true | false) ;;
  *) fail "Not true or false" "require-checksum is \`$require_checksum\`: write true or false." ;;
esac
tools=${tools//,/ }
read -ra tools <<<"$tools"
[ ${#tools[@]} -gt 0 ] || fail "No tools" "tools is empty: name rfci, rfctl, or both."
for tool in "${tools[@]}"; do
  case "$tool" in
    rfci | rfctl) ;;
    *) fail "Not a tool" "\`$tool\` in tools is not rfci or rfctl." ;;
  esac
done
[ -n "$repository" ] || fail "repository is empty" "Set the repository input to the GitHub repository whose releases hold the rfctl tarballs."
[ -n "$token" ] || fail "token is not set" "Pass a token that can read the releases of $repository."
: "${RUNNER_TEMP:?RUNNER_TEMP is not set: this script runs on a GitHub Actions runner}"
: "${GITHUB_PATH:?GITHUB_PATH is not set: this script runs on a GitHub Actions runner}"
: "${GITHUB_OUTPUT:?GITHUB_OUTPUT is not set: this script runs on a GitHub Actions runner}"
command -v gh >/dev/null || fail "gh is not installed" "The action downloads the release with the GitHub CLI, which GitHub-hosted runners have. Install gh on this runner."

home="$RUNNER_TEMP/setup-rfctl"
mkdir -p "$home/bin" "$home/download"

# --- the platform --------------------------------------------------------------------

# rfctl names a release tarball rfctl-<version>-<arch>-<os>.tar.gz.
case "$(uname -s)" in
  Linux) os=linux ;;
  Darwin) os=darwin ;;
  *) fail "Unsupported runner" "rfctl runs on Linux and macOS; this runner is $(uname -s)." ;;
esac
case "$(uname -m)" in
  x86_64 | amd64) arch=x86_64 ;;
  aarch64 | arm64) arch=aarch64 ;;
  *) fail "Unsupported runner" "rfctl is built for x86_64 and aarch64; this runner is $(uname -m)." ;;
esac
triple="$arch-$os"

# --- the version -----------------------------------------------------------------------

if [ "$version" = latest ]; then
  tag=$(GH_TOKEN=$token gh release view --repo "$repository" --json tagName --jq .tagName) ||
    fail "No latest release" "Cannot read the latest release of $repository. Check that the token can read it."
  version=$tag
fi
version=${version#release/rfctl/}
version=${version#v}
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] ||
  fail "Not a version" "\`$version\` is not an rfctl version. Use one such as 1.0.0, or latest."
# rfci is in the tarball from 1.0.0 on (its release candidates too).
if [ "${version%%.*}" -lt 1 ]; then
  fail "No rfci in $version" "rfctl $version has no rfci: it is in releases from 1.0.0 on."
fi
tag="release/rfctl/$version"

# --- the tarball -----------------------------------------------------------------------

asset="rfctl-$version-$triple.tar.gz"
if ! GH_TOKEN=$token gh release download "$tag" --repo "$repository" \
  --pattern "$asset" --dir "$home/download" --clobber; then
  attached=$(GH_TOKEN=$token gh release view "$tag" --repo "$repository" \
    --json assets --jq '[.assets[].name] | join(", ")' 2>/dev/null) ||
    fail "No release $version" "Cannot read the release $tag of $repository. Check the version, and that the token can read the repository."
  fail "No $triple build of $version" "The release $tag of $repository has no $asset. It holds: ${attached:-nothing}."
fi

# The checksum the release publishes beside it (`<asset>.sha256`): the tarball is installed
# only when it matches. A release with no checksum is refused unless require-checksum is false.
sum="$asset.sha256"
if GH_TOKEN=$token gh release download "$tag" --repo "$repository" \
  --pattern "$sum" --dir "$home/download" --clobber 2>/dev/null; then
  expected=$(awk '{print tolower($1); exit}' "$home/download/$sum" 2>/dev/null) || expected=""
  [[ "$expected" =~ ^[0-9a-f]{64}$ ]] ||
    fail "Unreadable checksum" "The release $tag has $sum, but it does not start with a sha256 (64 hex digits), so $asset cannot be verified. Nothing was installed."
  if command -v sha256sum >/dev/null; then
    actual=$(sha256sum "$home/download/$asset" | awk '{print $1}')
  else
    actual=$(shasum -a 256 "$home/download/$asset" | awk '{print $1}')
  fi
  [ "$expected" = "$actual" ] ||
    fail "Checksum mismatch" "$asset has sha256 $actual; the release's $sum says $expected. Nothing was installed."
else
  attached=$(GH_TOKEN=$token gh release view "$tag" --repo "$repository" \
    --json assets --jq '.assets[].name' 2>/dev/null) ||
    fail "Unreadable checksum" "Cannot download $sum from the release $tag of $repository, nor list its assets, so $asset cannot be verified. Nothing was installed."
  if grep -qxF -- "$sum" <<<"$attached"; then
    fail "Unreadable checksum" "The release $tag has $sum, but it could not be downloaded, so $asset cannot be verified. Nothing was installed."
  elif [ "$require_checksum" = true ]; then
    fail "No checksum" "The release $tag of $repository has no $sum, so $asset cannot be verified. Nothing was installed. require-checksum false installs it unverified."
  fi
  echo "::warning title=No checksum::The release $tag has no $sum: $asset is installed unverified."
fi

# --- the binaries ------------------------------------------------------------------------

# Only the binaries named, whatever else the tarball holds.
for tool in "${tools[@]}"; do
  tar -xzf "$home/download/$asset" -C "$home/bin" "$tool" ||
    fail "No $tool in the tarball" "$asset does not hold $tool at its top."
  chmod +x "$home/bin/$tool"
done
rm -rf "$home/download"

echo "$home/bin" >>"$GITHUB_PATH"
echo "version=$version" >>"$GITHUB_OUTPUT"
for tool in "${tools[@]}"; do
  "$home/bin/$tool" --version ||
    fail "$tool does not run" "$home/bin/$tool --version failed on this runner. A Linux build needs the glibc of the machine that built it, or newer."
done
