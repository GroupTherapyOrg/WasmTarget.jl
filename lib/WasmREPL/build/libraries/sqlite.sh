#!/usr/bin/env bash
# SQLite 3.55.0 for the page: sqlite.sh <work directory> <out.wasm>, after base.sh. Its files are in its memory (sqlite_files.c). In the public domain.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); work=$(cd "$1" && pwd); out=$2
[ -f "$work/sqlite.tar.gz" ] || curl -fsSL -o "$work/sqlite.tar.gz" https://sqlite.org/2026/sqlite-autoconf-3550000.tar.gz
echo "1d9c4569215c99f8e8e1c4a8aa405a89105de45bb1ce010a6bfba9dfa74049e8  $work/sqlite.tar.gz" | shasum -a 256 -c - >/dev/null
B=$work/sqlite; rm -rf "$B"; mkdir -p "$B/obj"; tar xf "$work/sqlite.tar.gz" -C "$B" --strip-components 1; cd "$B"
# A text given to a statement is copied, also where the caller promises to keep it (SQLITE_STATIC): the page's own copy of it ends with the call
perl -0pi -e 's/(static int bindText\(.*?\)\{\n)/$1  if( xDel==SQLITE_STATIC ) xDel = SQLITE_TRANSIENT;\n/s' sqlite3.c
grep -q 'if( xDel==SQLITE_STATIC ) xDel = SQLITE_TRANSIENT;' sqlite3.c
# as Julia's own is built (Yggdrasil S/SQLite), without threads, shared memory and libraries of its own
"$work/cc" -DSQLITE_ENABLE_COLUMN_METADATA=1 -DSQLITE_ENABLE_DBSTAT_VTAB=1 -DSQLITE_ENABLE_FTS3=1 -DSQLITE_ENABLE_FTS3_TOKENIZER=1 -DSQLITE_ENABLE_FTS3_PARENTHESIS \
  -DSQLITE_ENABLE_FTS4=1 -DSQLITE_ENABLE_FTS5=1 -DSQLITE_ENABLE_RTREE=1 -DSQLITE_SECURE_DELETE -DSQLITE_ENABLE_STMTVTAB -DSQLITE_MAX_VARIABLE_NUMBER=250000 \
  -DSQLITE_MAX_EXPR_DEPTH=10000 -DSQLITE_ENABLE_MATH_FUNCTIONS -DSQLITE_USE_URI -DSQLITE_THREADSAFE=0 -DSQLITE_OS_OTHER=1 -DSQLITE_OMIT_WAL -DSQLITE_TEMP_STORE=3 \
  -DSQLITE_OMIT_LOAD_EXTENSION -DSQLITE_DEFAULT_MEMSTATUS=0 -c sqlite3.c -o obj/sqlite3.o
"$work/cc" -I. -c "$here/sqlite_files.c" -o obj/files.o
grep -ohE 'sqlite3(rtree|_fts5)?_[a-z0-9_]+' sqlite3.h | sort -u > names; echo sqlite3_version >> names
"$here/link.sh" "$work" "$out" names obj/*.o
sed -n '1,/^\*\//p' sqlite3.h > dedication.txt
"$here/notice.sh" "$work" "$out" "SQLite 3.55.0" https://sqlite.org/2026/sqlite-autoconf-3550000.tar.gz "$B/dedication.txt"
