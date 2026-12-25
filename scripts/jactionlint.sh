#!/usr/bin/env bash
# Run jactionlint, the workflow linter, at the version pinned in
# scripts/jactionlint-pin.txt: download the release archive for this platform
# into a cache outside the repository, check its sha256 against the pin, extract,
# and exec the binary offline with the given arguments. `mise run lint-workflows`
# and CI's lint-workflows job run this.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
pin=$here/jactionlint-pin.txt
read_pin() {
  local v
  v=$(sed -n -E "s/^$1 = \"($2)\"\$/\\1/p" "$pin")
  [[ $(printf '%s\n' "$v" | grep -c .) == 1 ]] || { echo "jactionlint: no single '$1' in $pin" >&2; exit 1; }
  printf '%s\n' "$v"
}

version=$(read_pin version '[0-9]+\.[0-9]+\.[0-9]+')
case "$(uname -s)/$(uname -m)" in
  Linux/x86_64) platform=linux_amd64 ;;
  Darwin/arm64) platform=darwin_arm64 ;;
  *) echo "jactionlint: no pinned release for $(uname -s)/$(uname -m) (see $pin)" >&2; exit 1 ;;
esac
want=$(read_pin "$platform" '[0-9a-f]{64}')

dir=${XDG_CACHE_HOME:-$HOME/.cache}/lexime-trie/jactionlint/$version/$platform
bin=$dir/jactionlint

if [[ ! -x $bin ]]; then
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
  archive=jactionlint_${version}_${platform}.tar.gz
  curl --fail --silent --show-error --location --retry 3 --output "$tmp/$archive" \
    "https://github.com/jdx/jactionlint/releases/download/v${version}/${archive}"
  if command -v sha256sum >/dev/null 2>&1; then got=$(sha256sum "$tmp/$archive"); else got=$(shasum -a 256 "$tmp/$archive"); fi
  got=${got%% *}
  if [[ $got != "$want" ]]; then
    echo "jactionlint: $archive sha256 is $got, the pin says $want" >&2
    exit 1
  fi
  mkdir "$tmp/x"
  tar -xzf "$tmp/$archive" -C "$tmp/x" jactionlint
  mkdir -p "$dir"
  mv "$tmp/x/jactionlint" "$bin.$$"
  mv "$bin.$$" "$bin"   # atomic: a concurrent run never sees a half-written binary
  # Here, not left to the trap: the exec below replaces the shell without
  # running it.
  rm -rf "$tmp"
  trap - EXIT
fi

exec "$bin" --no-online "$@"
