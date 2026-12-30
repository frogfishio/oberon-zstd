#!/bin/sh
# stream.sh PROGRAM FOLDER: PROGRAM is examples/stream, built. It packs itself for the zstd program and unpacks what that wrote, and
# after a damaged file there is no output.
set -eu
program=${1:?the program}; folder=${2:?a folder for the files}
case $program in */*) ;; *) program=./$program;; esac
command -v zstd >/dev/null || { echo "not available here: zstd" >&2; exit 2; }
"$program" pack "$program" "$folder/ours.zst"; zstd -q -d -c "$folder/ours.zst" | cmp - "$program"
"$program" unpack "$folder/ours.zst" "$folder/a"; cmp "$folder/a" "$program"
zstd -q -c -7 "$program" >"$folder/theirs.zst"; "$program" unpack "$folder/theirs.zst" "$folder/b"; cmp "$folder/b" "$program"
head -c 1000 "$folder/theirs.zst" >"$folder/short.zst"
if "$program" unpack "$folder/short.zst" "$folder/c" 2>"$folder/said"; then echo "a file that was cut is accepted"; exit 1; fi
[ ! -e "$folder/c" ] && grep -q short.zst "$folder/said"
echo "packed and unpacked $(wc -c <"$program") bytes; a file that was cut leaves nothing behind"
