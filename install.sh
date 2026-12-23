#!/bin/sh
# Installs the hexcal command line tool on a Mac with Apple silicon, without sudo.
#
#   curl -fsSL https://raw.githubusercontent.com/hexcal-official/hexcal-cli-releases/main/install.sh | sh
#
# Options: --no-modify-path (print the PATH line instead of adding it), --require-signature.
# Environment: HEXCAL_VERSION=0.1.0 (default: the latest release), HEXCAL_INSTALL_DIR
# (default: ~/.local/bin), HEXCAL_REQUIRE_SIGNATURE=1 (same as --require-signature).
#
# Every download is checked before anything is installed: the binary's sha256 against the
# release's SHA256SUMS, the binary's Apple code signature against the certificate below, and
# SHA256SUMS's minisign signature against the key below when minisign or OpenSSL 3+ is present.
set -eu

BASE_URL="https://github.com/hexcal-official/hexcal-cli-releases"
PUBKEY="RWSeOxPSZmFbgffXMxhDlewcWKR4JavqN0fTjZ7ud4BMBSwzL8kroWnp"
CODESIGN_REQUIREMENT='anchor apple generic and certificate leaf = H"bb38f115b08b5ed4efec03eca437958bf64e3742"'
TARGET="darwin-aarch64"
MARK_BEGIN="# >>> hexcal cli >>>"
MARK_END="# <<< hexcal cli <<<"

say() { printf '%s\n' "$*"; }
die() { printf 'hexcal install: %s\n' "$*" >&2; exit 1; }

modify_path=1
case "${HEXCAL_REQUIRE_SIGNATURE:-0}" in
  0|1) require_sig="${HEXCAL_REQUIRE_SIGNATURE:-0}" ;;
  *) die "HEXCAL_REQUIRE_SIGNATURE must be 0 or 1" ;;
esac
for arg in "$@"; do
  case "$arg" in
    --no-modify-path) modify_path=0 ;;
    --require-signature) require_sig=1 ;;
    *) die "unknown option: $arg" ;;
  esac
done

[ "$(uname -s)" = Darwin ] || die "this script installs the macOS build; on Windows use install.ps1"
arch="$(uname -m)"
if [ "$arch" != arm64 ] && [ "$(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0)" != 1 ]; then
  die "hexcal is released for Apple silicon Macs only"
fi

dir="${HEXCAL_INSTALL_DIR:-$HOME/.local/bin}"
case "$dir" in
  /*) ;;
  *) die "HEXCAL_INSTALL_DIR must be an absolute path" ;;
esac
case "$dir" in
  *[\"\$\`\\:]*|*"
"*) die "HEXCAL_INSTALL_DIR must not contain quotes, \$, \`, \\, : or a line break" ;;
esac

work="$(mktemp -d "${TMPDIR:-/tmp}/hexcal-install.XXXXXX")"
trap 'rm -rf "$work"' EXIT
trap 'rm -rf "$work"; exit 1' INT TERM

version="${HEXCAL_VERSION:-}"
if [ -n "$version" ]; then
  case "$version" in
    *[!0-9.]*|.*|*.|*..*) die "HEXCAL_VERSION must look like 0.1.0" ;;
  esac
  printf '%s\n' "$version" | grep -Eqx '(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)' \
    || die "HEXCAL_VERSION must look like 0.1.0"
  release="$BASE_URL/releases/download/v$version"
else
  release="$BASE_URL/releases/latest/download"
fi

fetch() { # $1 = URL, $2 = output file
  /usr/bin/curl --disable --fail --silent --show-error --location --proto =https --proto-redir =https \
    --tlsv1.2 --connect-timeout 20 --max-time 600 --max-filesize 67108864 \
    --output "$2" -- "$1" || die "could not download $1"
}

fetch "$release/SHA256SUMS" "$work/SHA256SUMS"
fetch "$release/SHA256SUMS.sig" "$work/SHA256SUMS.sig"

line="$(grep -E "^[0-9a-f]{64}  hexcal-(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)-$TARGET\$" "$work/SHA256SUMS" || true)"
[ -n "$line" ] && [ "$(printf '%s\n' "$line" | wc -l | tr -d ' ')" = 1 ] \
  || die "SHA256SUMS does not list exactly one hexcal build for $TARGET"
want_sha="${line%%  *}"
asset="${line#*  }"
found="${asset#hexcal-}"
found="${found%-"$TARGET"}"
if [ -n "$version" ] && [ "$found" != "$version" ]; then
  die "the v$version release lists hexcal $found"
fi

# --- minisign signature of SHA256SUMS -------------------------------------------------------

hex() { od -An -tx1 "$@" | tr -d ' \n'; }

openssl_ok() { # OpenSSL 3 or newer (not LibreSSL) can check Ed25519 over a BLAKE2b-512 hash.
  command -v openssl >/dev/null 2>&1 || return 1
  case "$(openssl version 2>/dev/null)" in
    "OpenSSL "[3-9].*|"OpenSSL "[1-9][0-9]*) ;;
    *) return 1 ;;
  esac
  openssl dgst -blake2b512 </dev/null >/dev/null 2>&1
}

# $1 = file, $2 = minisign text, $3 = the name its signed trusted comment must carry.
verify_openssl() {
  d="$work/ossl"
  mkdir -p "$d"
  printf '%s' "$PUBKEY" | openssl base64 -d -A >"$d/pk" 2>/dev/null || return 1
  [ "$(wc -c <"$d/pk" | tr -d ' ')" = 42 ] && [ "$(head -c 2 "$d/pk")" = Ed ] || return 1
  sed -n 2p "$2" | openssl base64 -d -A >"$d/sig" 2>/dev/null || return 1
  [ "$(wc -c <"$d/sig" | tr -d ' ')" = 74 ] && [ "$(head -c 2 "$d/sig")" = ED ] || return 1
  [ "$(hex -j2 -N8 "$d/sig")" = "$(hex -j2 -N8 "$d/pk")" ] || return 1
  tc="$(sed -n 3p "$2")"
  case "$tc" in "trusted comment: "*) tc="${tc#trusted comment: }" ;; *) return 1 ;; esac
  printf '\t%s\t' "$tc" | grep -qF "	file:$3	" || return 1
  tail -c 64 "$d/sig" >"$d/ed"
  { printf '\060\052\060\005\006\003\053\145\160\003\041\000'; tail -c 32 "$d/pk"; } >"$d/pk.der"
  openssl dgst -blake2b512 -binary "$1" >"$d/msg" || return 1
  openssl pkeyutl -verify -pubin -inkey "$d/pk.der" -keyform DER -rawin \
    -in "$d/msg" -sigfile "$d/ed" >/dev/null 2>&1 || return 1
  sed -n 4p "$2" | openssl base64 -d -A >"$d/global" 2>/dev/null || return 1
  [ "$(wc -c <"$d/global" | tr -d ' ')" = 64 ] || return 1
  { cat "$d/ed"; printf '%s' "$tc"; } >"$d/global.msg"
  openssl pkeyutl -verify -pubin -inkey "$d/pk.der" -keyform DER -rawin \
    -in "$d/global.msg" -sigfile "$d/global" >/dev/null 2>&1
}

verify_minisign() { # same arguments as verify_openssl
  tc="$(sed -n 3p "$2")"
  printf '\t%s\t' "${tc#trusted comment: }" | grep -qF "	file:$3	" || return 1
  minisign -Vq -P "$PUBKEY" -m "$1" -x "$2" >/dev/null 2>&1
}

openssl base64 -d -A <"$work/SHA256SUMS.sig" >"$work/SHA256SUMS.minisig" 2>/dev/null \
  || base64 -D -i "$work/SHA256SUMS.sig" -o "$work/SHA256SUMS.minisig" 2>/dev/null \
  || die "SHA256SUMS.sig is not readable"
if command -v minisign >/dev/null 2>&1; then
  verify_minisign "$work/SHA256SUMS" "$work/SHA256SUMS.minisig" SHA256SUMS \
    || die "SHA256SUMS's signature does not verify; nothing was installed"
  sig_note="minisign signature of SHA256SUMS: verified (minisign)"
elif openssl_ok; then
  verify_openssl "$work/SHA256SUMS" "$work/SHA256SUMS.minisig" SHA256SUMS \
    || die "SHA256SUMS's signature does not verify; nothing was installed"
  sig_note="minisign signature of SHA256SUMS: verified (OpenSSL)"
elif [ "$require_sig" = 1 ]; then
  die "neither minisign nor OpenSSL 3 is installed to check the signature (brew install minisign)"
else
  sig_note="minisign signature of SHA256SUMS: not checked (needs minisign or OpenSSL 3)"
fi

# --- the binary -------------------------------------------------------------------------------

fetch "$release/$asset" "$work/hexcal"
got_sha="$(/usr/bin/shasum -a 256 "$work/hexcal" | cut -d ' ' -f 1)"
[ "$got_sha" = "$want_sha" ] || die "$asset does not match its sha256 in SHA256SUMS; nothing was installed"
/usr/bin/codesign --verify --strict -R="$CODESIGN_REQUIREMENT" "$work/hexcal" 2>/dev/null \
  || die "$asset is not signed with Hexcal's certificate; nothing was installed"
chmod 755 "$work/hexcal"
[ "$("$work/hexcal" --version 2>/dev/null)" = "hexcal $found" ] \
  || die "$asset does not run on this Mac or is not version $found"

mkdir -p "$dir" || die "cannot create $dir"
asked="$dir"
dir="$(cd "$dir" && pwd -P)" || die "cannot use $dir"
case "$dir" in
  *[\"\$\`\\:]*|*"
"*) die "$dir (where HEXCAL_INSTALL_DIR leads) must not contain quotes, \$, \`, \\, : or a line break" ;;
esac
staged="$(mktemp "$dir/.hexcal-install.XXXXXX")" || die "cannot write in $dir"
if ! { cp "$work/hexcal" "$staged" && chmod 755 "$staged" && mv -f "$staged" "$dir/hexcal"; }; then
  rm -f "$staged"
  die "cannot write $dir/hexcal"
fi

say "Installed hexcal $found to $dir/hexcal."
say "  sha256: verified"
say "  Apple code signature: verified"
say "  $sig_note"

# --- PATH -------------------------------------------------------------------------------------

case ":$PATH:" in
  *":$dir:"*|*":$asked:"*) path_done=1 ;;
  *) path_done=0 ;;
esac
if [ "$dir" = "$(cd "$HOME" && pwd -P)/.local/bin" ]; then
  # shellcheck disable=SC2016 # written to the start-up file unexpanded on purpose
  path_line='export PATH="$HOME/.local/bin:$PATH"'
else
  path_line="export PATH=\"$dir:\$PATH\""
fi
case "$(basename "${SHELL:-}")" in
  zsh) rc="$HOME/.zshrc" ;;
  bash) rc="$HOME/.bash_profile" ;;
  *) rc="" ;;
esac
if [ "$path_done" = 1 ]; then
  :
elif [ "$modify_path" = 0 ] || [ -z "$rc" ]; then
  say "Add hexcal to your PATH by adding this line to your shell's start-up file:"
  say "  $path_line"
elif [ -f "$rc" ] && grep -qxF "$path_line" "$rc"; then
  say "$rc already adds $dir to PATH."
elif [ -f "$rc" ] && grep -qxF "$MARK_BEGIN" "$rc"; then
  say "$rc already has hexcal PATH lines for another folder; add this line yourself:"
  say "  $path_line"
else
  if [ -s "$rc" ] && [ -n "$(tail -c 1 "$rc")" ]; then printf '\n' >>"$rc"; fi
  printf '%s\n%s\n%s\n' "$MARK_BEGIN" "$path_line" "$MARK_END" >>"$rc" \
    || die "cannot write $rc; add this line yourself: $path_line"
  say "Added hexcal to PATH in $rc; open a new terminal to use it."
fi
say "Next: run \`hexcal doctor\` to check the connection to the Hexcal app."
