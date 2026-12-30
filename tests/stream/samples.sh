#!/bin/sh
# samples.sh >src/Samples.ob: how the samples were made, with zstd 1.5.7. The content is the squares of 0, 1, 2 ... as text, each
# followed by a space, and every seventh by its double as well. src/Main.ob builds the same text.
set -eu
text() { awk -v n="$1" 'BEGIN { for (i = 0; i < n; i++) { printf "%d ", i * i; if (i % 7 == 0) printf "%d ", 2 * i * i } }'; }
hex() { od -An -v -tx1 | tr -d ' \n' | fold -w 120 | sed 's/^/    "/; s/$/"/; $!s/$/ +/'; echo; }
echo 'MODULE Samples;'
echo '(* Frames of zstd 1.5.7. *)'
echo 'CONST'
echo '  (* 400 numbers, level 1, with the size and a checksum *)'; echo '  First* ='; text 400 | zstd -q -1 --stream-size=$(text 400 | wc -c | tr -d ' ') | hex | sed '$s/$/;/' | sed '/^;$/d'
echo '  (* 1000 numbers, level 19, from a pipe, so without a size *)'; echo '  Second* ='; text 1000 | zstd -q -19 --no-check | hex | sed '/^$/d; $s/$/;/'
echo 'END Samples.'
