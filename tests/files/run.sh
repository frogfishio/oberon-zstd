#!/bin/sh
# run.sh PROGRAM FOLDER [SEED [part]]: compare the library with the zstd program of this system. PROGRAM is tests/files, built; FOLDER
# is an empty folder for the files. The parts are low, middle, high, other, damage and write; without one it does all of them.
set -eu
program=${1:?the program}; folder=${2:?an empty folder}; seed=${3:-1}; part=${4:-all}
command -v zstd >/dev/null || { echo "not available here: zstd" >&2; exit 2; }
case $program in */*) ;; *) program=./$program;; esac
[ -d "$folder" ] && [ -z "$(ls -A "$folder")" ] || { echo "$folder is not an empty folder" >&2; exit 2; }
mkdir "$folder/plain"; count=$("$program" make "$folder/plain" "$seed"); total=0

try() {   # the options of zstd
  mkdir "$folder/packed"; zstd -q "$@" --output-dir-flat "$folder/packed" "$folder"/plain/*
  printf '%s: ' "$*"; "$program" check "$folder/plain" "$folder/packed" "$seed"; total=$((total + count)); rm -r "$folder/packed"
}

piped() { # the options of zstd; the size of the data is unknown to it
  mkdir "$folder/packed"; for f in "$folder"/plain/*; do zstd -q "$@" <"$f" >"$folder/packed/$(basename "$f").zst"; done
  printf 'piped %s: ' "$*"; "$program" check "$folder/plain" "$folder/packed" "$seed"; total=$((total + count)); rm -r "$folder/packed"
}

case $part in low|all) for level in 1 2 3 4 5 6 7 8 9 10; do try -$level; done;; esac
case $part in middle|all) for level in 11 12 13 14 15 16; do try -$level; done;; esac
case $part in high|all) for level in 17 18 19; do try -$level; done; for level in 20 21 22; do try --ultra -$level; done;; esac
case $part in other|all)
  try --fast; try --fast=7; try --fast=100; try --no-check; try -19 --no-check --no-content-size; try -5 --long=23; try -3 --rsyncable -T2
  piped -3; piped -1 --no-check; piped -9 --long=23;; esac

damaged() { # the options of zstd
  mkdir "$folder/packed" "$folder/damaged"; accepted=0; refused=0; stricter=0; looser=0; larger=0
  zstd -q "$@" --output-dir-flat "$folder/packed" "$folder"/plain/*
  "$program" damage "$folder/packed" "$folder/damaged" "$seed" >"$folder/ours"
  zstd -t -q "$folder"/damaged/*.zst 2>"$folder/theirs" || true   # it names each file that it refuses
  while read -r number status at; do
    name=$(printf '%04d.zst' "$number"); theirs=accepts; grep -q "$name" "$folder/theirs" && theirs=refuses
    case "$status $theirs" in
      '10 accepts') accepted=$((accepted + 1));;
      '10 refuses') # its command takes no window over 128 MiB unless it is asked to
        if grep "$name" "$folder/theirs" | grep -q 'too much memory'; then larger=$((larger + 1)); else looser=$((looser + 1)); echo "only zstd refuses $name"; fi;;
      *' refuses') refused=$((refused + 1));;
      *) stricter=$((stricter + 1)); echo "only we refuse $name: status $status at $at"
         if [ -n "${KEEP:-}" ]; then cp "$folder/damaged/$name" "$KEEP/$(echo "$*" | tr -d ' ')$name"; fi;;
    esac
  done <"$folder/ours"
  echo "damaged, $*: both unpack $accepted, both refuse $refused, only we refuse $stricter, only zstd refuses $looser, for its window limit $larger"
  rm -r "$folder/packed" "$folder/damaged"; [ $looser -eq 0 ]
}

case $part in damage|all) damaged -7; damaged -7 --no-check; damaged -19 --no-check --no-content-size;; esac
case $part in write|all)
  mkdir "$folder/packed"; "$program" pack "$folder/plain" "$folder/packed" "$seed"; read=0
  for f in "$folder"/plain/*; do zstd -q -d -c "$folder/packed/$(basename "$f").zst" | cmp - "$f" && read=$((read + 1)); done
  echo "packed here and read by zstd: $read of $count"; rm -r "$folder/packed"; [ "$read" -eq "$count" ];; esac
[ $total -eq 0 ] || echo "files unpacked: $total"
