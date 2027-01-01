#!/usr/bin/env bash
# zlib 1.3.2, the version Julia 1.14 has, for the page: zlib.sh <work directory> <out.wasm>, after base.sh. Under zlib's licence.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); work=$(cd "$1" && pwd); out=$2
[ -f "$work/zlib.tar.gz" ] || curl -fsSL -o "$work/zlib.tar.gz" https://github.com/madler/zlib/releases/download/v1.3.2/zlib-1.3.2.tar.gz
echo "bb329a0a2cd0274d05519d61c667c062e06990d72e125ee2dfa8de64f0119d16  $work/zlib.tar.gz" | shasum -a 256 -c - >/dev/null
B=$work/zlib; rm -rf "$B"; mkdir -p "$B/obj"; tar xf "$work/zlib.tar.gz" -C "$B" --strip-components 1; cd "$B"
# A stream is the program's own, which each call is given a copy of at another address: the state's pointer back to it is set anew, and not compared
for f in deflate inflate; do
  perl -0pi -e 's/if \((s|state) == Z_NULL \|\| \1->strm != strm \|\|/if ($1 == Z_NULL || ($1->strm = strm, 0) ||/' $f.c; grep -q -- '->strm = strm, 0)' $f.c
done
for f in adler32 compress crc32 deflate infback inffast inflate inftrees trees uncompr zutil; do "$work/cc" -DHAVE_HIDDEN=0 -c $f.c -o obj/$f.o; done
nm obj/*.o | awk '$2 == "T" { print $3 }' | grep -v '^_\|^z\(calloc\|cfree\)$' | sort -u > names
"$here/link.sh" "$work" "$out" names obj/*.o
"$here/notice.sh" "$work" "$out" "zlib 1.3.2" https://github.com/madler/zlib/releases/download/v1.3.2/zlib-1.3.2.tar.gz "$B/LICENSE"
