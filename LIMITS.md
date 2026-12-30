# Limits

The most bytes that packed data may unpack to is not in this list. You give it with every call that unpacks, because only you know
what is too much. The same holds for the window of a stream: its length is the most memory that a frame may ask for.

## fixed-by-the-standard
- Value: 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 15, 16, 18, 23, 24, 27, 28, 29, 30, 31, 32, 33, 34, 36, 37, 39, 40, 42, 47, 48, 49, 53, 56, 63, 64, 65, 77, 80, 100, 127, 128, 181, 253, 255, 256, 512, 1024, 2048, 4096, 16384, 32512, 65536, 65539, 65792, 131072, 262144, 1048640, 4194304, 4294967296
- Why: RFC 8878 fixes them: the magic bytes, the widths of the fields, the codes for lengths, offsets and numbers of sequences, the most
  states of a table, codes of at most 11 bits for literals, the three first offsets 1, 4 and 8, and blocks of at most 128 KiB. With any
  other number no other program could read or write the same data. Four Huffman streams need 6 literals or more: that is the verified
  erratum 7297 of 22 August 2024 to RFC 8878, since with fewer the size of the fourth stream would fall below zero. The large primes
  and the 32 bytes of a step are those of XXH64.
- At the limit: data that breaks them is `Corrupt`, or `Unsupported` if the format allows it and this library does not.

## window-for-whole-values
- Value: 134217728, 8388608, 262144
- Why: `Zstd.Decompress` gets no window from you, so it needs one of its own, and a frame may ask for terabytes. 128 MiB is as much as
  the zstd program allows without `--long=31` or `--memory`: whatever it unpacks without a further option can be read here. Smaller
  windows are tried first, because they are not on the heap, which makes them faster: 256 KiB for small values, and 8 MiB, which RFC
  8878 recommends to every reader and writer. If a later frame needs a longer window than the first, unpacking begins again with the
  next of these three, so a value is read at most three times. Packed values of up to 8 MiB are also taken in one piece.
- At the limit: `WindowTooLarge`, unless the frame says that its content is smaller, and also if the heap may not grow by 128 MiB.
  `Zstd.Decoder` takes any window you give it.

## search-for-repeats
- Value: 4, 8, 16, 19, 64, 1000, 32768, 65536, 524288, 506832829, 2971215073
- Why: how hard `Zstd.Compress` looks for earlier data to repeat. It compares the newest 4 places that agree in a hash of 5 bytes (of
  4 for values under 32 KiB), up to 512 KiB (2^19 bytes) back. More places find more, but each one takes time: with 16 source code
  became 3 % smaller, with 2 it became 3 % larger. Any number gives a correct frame. The two large primes spread the hash over
  65536 heads. A repeat of 64 bytes is taken without a look at the next byte; of a very long one only the last 1000 places are
  remembered; and after 256 bytes without a repeat the search looks at each second place, then each third, up to each 16th and round
  again, and remembers all, so that data that cannot be packed costs less time and a repeat behind it is still found.
- At the limit: nothing fails. Data that repeats only further back than 512 KiB is packed as if it did not repeat.

## parts-of-a-block
- Value: 2, 8, 16, 32, 128, 256, 1024, 16384, 32511, 130048
- Why: the encoder does not try what cannot save anything: a code for fewer than 32 literals, or a block within 1024 bytes of its own
  size. Up to 255 literals are one stream, more are four, which are faster to read; so four streams never hold fewer than the 6
  literals that they need. A block ends its search at 32511 repeats, because
  more would need a longer number; the rest are literals.
- At the limit: the literals or the block are stored as they are.

## whole-words
- Value: 2, 3, 4, 5, 7, 8, 16, 24, 26, 32, 45, 56, 64, 256, 512, 65536, 524288, 4294967296, 281474976710656
- Why: the library reads, writes and copies 8 bytes at a time, finds the highest bit of a word by halving it, and one load holds at
  least 56 unread bits. That is enough for five literals of at most 11 bits, for one offset with its up to 31 bits, or for the 26 bits
  of three states. 32 and 64 bytes of room around a block let it load and store whole words at both ends. The other numbers keep the
  parts of an entry in a table apart, and bound a sum so that it cannot overflow: no array has 2^48 bytes.
- At the limit: nothing happens. The result is the same with any other steps, only slower.
