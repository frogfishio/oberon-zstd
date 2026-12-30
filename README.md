# @oberon/zstd

Reads and writes Zstandard ([RFC 8878](https://www.rfc-editor.org/rfc/rfc8878)), the format of `.zst` files and of the `zstd` command.
One call handles a whole value. A streaming layer does the same in fixed memory, without a heap. Plain Oberon, no C library.

```oberon
MODULE Main;
(* Pack a value, and unpack it again without trusting its size. *)
IMPORT IO, IO.Console, Text, Zstd;

CONST Limit = 1000000;   (* the most bytes we accept, however few the packed ones are *)

PROCEDURE main(): INTEGER;
VAR line, packed, data: BYTES; i, status: INTEGER;
BEGIN
  FOR i := 1 TO 100 DO line := line + Text.Encode("a red wheel, ") END;
  packed := Zstd.Compress(line);
  ASSERT(Console.PrintLine(Text.FromInt(LEN(line)) + (" bytes, packed " + Text.FromInt(LEN(packed)))) = IO.Ok);

  status := Zstd.Decompress(packed, Limit, data);
  ASSERT(Console.PrintLine(Zstd.Describe(status) + (", bytes: " + Text.FromInt(LEN(data)))) = IO.Ok);   (* ok, bytes: 1300 *)

  (* A limit that is too small is refused, and data keeps its value. *)
  status := Zstd.Decompress(packed, 10, data);
  ASSERT((status = Zstd.TooLarge) & (data = line))
RETURN 0 END main;
END Main.
```

Unpacking always takes a limit. A few kilobytes can expand to gigabytes, so choose the most you are willing to hold.

**This library or [@oberon/compress](https://github.com/frogfishio/oberon-compress)?** Often another program decides: take that one for
`.gz` files, HTTP, PNG and ZIP, and this one for `.zst` files. If you are free to choose, try both with your own data.

Two things differ in use: `Gzip.Decompress` reads exactly one member, while
`Zstd.Decompress` reads all frames, one after the other, as `Gzip.DecompressAll` and the `zstd` command do. And `Encoder.Open` takes
the number of bytes that will come, or `Unknown`, instead of a format.

## Install

The commands below use a Unix shell. Gritpack shows you the [Oberon](https://oberonlang.org) compiler licence and asks you to accept it.

```sh
curl -fsSL https://get.gritpack.org/install/gritpack | sh
export PATH="$HOME/.frogfish/gritpack/bin:$PATH"
gritpack install oberon
oberon new demo
cd demo
gritpack add @oberon/zstd 1.0.0
gritpack add @oberon/stdlib 1.0.0
```

Then put the program above in `src/main.ob` and run it with `oberon run`.

## Whole values

```oberon
PROCEDURE Compress*(data: BYTES): BYTES;
PROCEDURE Decompress*(packed: BYTES; limit: INTEGER; VAR data: BYTES): INTEGER;
PROCEDURE Describe*(status: INTEGER): STRING;
```

`Compress` writes one frame with its size and a checksum. There are no levels: one search is used for all data.

`Decompress` reads one or more frames and joins their contents, under one limit for all. It sets `data` only after everything was read
and the checksums agree. On any failure `data` keeps its value. The checksum is optional in this format: the `zstd` command writes one,
many libraries do not, and without one some damage cannot be noticed.

| Status | Meaning |
|---|---|
| Ok | `data` holds the complete result |
| InvalidRange | The limit is negative |
| TooLarge | The result would exceed the limit |
| Truncated | The input ends before the frame does. Also for an empty input |
| Corrupt | The input breaks the format, or a checksum or size does not agree |
| Unsupported | The frame needs a dictionary, was written before zstd 0.8, or uses a reserved bit |
| TrailingData | A complete frame is followed by bytes that begin no other |
| WindowTooLarge | The frame refers back further than 128 MiB, as after `zstd --long=28` |

`limit` has to fit your heap too. A program that was built with a bounded heap (`--heap-size`) and unpacks more than the heap holds
does not get a status: it stops, with a message that says `arena exhausted`. Choose a `limit` well below such a bound.

`Zstd.Describe(status)` says in words what a status means. It takes the statuses of this library only.

## Streams: from file to file

`Zstd.Decoder` works on arrays that you own. It keeps no reference to them and allocates nothing.

A frame refers back to what was unpacked before, sometimes by many megabytes. How far, its **window size**, stands at its start. The
decoder needs that much of its own output, so it unpacks into an array that both of you share: the window. Its length is up to you, and
it is the most memory that a file can ask for. RFC 8878 recommends 8 MiB, and up to level 19 `zstd` asks for at most that, unless told
`--long`.

This is the heart of [examples/stream](examples/stream/src/Main.ob), which unpacks a file of any size:

```oberon
VAR decoder: D.Decoder; packed: ARRAY 65536 OF BYTE; window: ARRAY 8388608 + D.Margin OF BYTE;
```

```oberon
REPEAT
  status := D.Step(decoder, packed, input, window, output);
  IF output.count > 0 THEN ASSERT(F.WriteAllRange(to, window, output, n) = IO.Ok) END
UNTIL status # D.NeedOutput
```

If a file needs a longer window, `WindowNeeded` tells how long, and the user gets a message to act on, such as
`big.zst: this file needs 65 MiB of memory; allowed are 8`:

```oberon
IF status = D.WindowTooLarge THEN
  text := "this file needs " + Text.FromInt((D.WindowNeeded(decoder) + 1048575) DIV 1048576)
    + (" MiB of memory; allowed are " + Text.FromInt(LEN(window) DIV 1048576))
```

`input` is the part of `packed` that is still unread, `output` the part of `window` that this step has filled. Both are a `Bytes.Range`
of the standard library: `start` is an index and `count` a number of bytes.

| Status of `Step` | What to do |
|---|---|
| NeedOutput | `window[output]` holds new data, and more follows. Use it and call again |
| NeedInput | `input` is used up. Offer more, or call `Finish` if there is none |
| Done | Only for the format `Frame`. The frame is complete and verified; `output` can hold its last bytes, and `input` starts after it |
| InvalidRange, InvalidState | A wrong range, a stream that is not open, or another window. Nothing changed |
| Any other | The stream has failed, and stays failed until `Open` |

**Between the first `Step` and `Done` the window belongs to the decoder: pass the same array each time and do not write to it.** Later
data is copied from it. With another or a changed array the result can be wrong, and nothing would say so. Two mistakes are noticed at
each `Step`, with `InvalidState`: an array of another length, and one whose last 8 bytes before the place of writing differ. That
finds most mix-ups but not a change further back; a full check would cost as much as unpacking.

**What the decoder has written is unverified until `Done`.** It may belong to a frame that later fails its checksum. The example
writes to a temporary file, which takes its name only after `Done`.

`Frame` reads exactly one frame and stops behind it. `Frames` reads to the end of the data, so only `Finish` returns `Done` for it,
since another frame could follow. `ErrorAt` is the place of a failure, counted from 0 over all input.

A `Decoder` holds several blocks, so a module variable suits it better than a small stack.

### Writing

`Zstd.Encoder` packs piece by piece, in arrays of yours. `Finish` writes the end:

```oberon
VAR encoder: E.Encoder; data, packed: ARRAY 65536 OF BYTE; input, room: Bytes.Range;
```

```oberon
ASSERT(E.Open(encoder, size) = E.Ok);   (* the number of bytes to come, or E.Unknown *)
```

| Status | What to do |
|---|---|
| NeedInput | `Step` has taken all of `input`. Offer more, or call `Finish` if there is none |
| NeedOutput | `room` is full. Write out what is there, set `room` anew, and call the same procedure again |
| Done | `Finish`: the frame is complete |
| InvalidRange | A wrong range, or not as many bytes as `Open` was told: `Step` takes none that are too many, and `Finish` ends no frame that lacks some. Nothing changed, so you can still go on with the right number |
| InvalidState | `Step` after `Finish`, or an encoder that is not open. Nothing changed |

Say the size if you know it. It is written into the header, so readers can prepare the room; some programs refuse a frame without it.
A frame of ours needs a window of at most 512 KiB from its reader. An `Encoder` holds all that it can repeat, too much for most stacks:
keep it in a module variable.
[examples/stream](examples/stream/src/Main.ob) packs a file as well as it unpacks one.

## Limits and what is not supported

- Every way to unpack takes a limit for the output, and the window is a limit for the memory. The time is proportional to input plus output.
- [LIMITS.md](LIMITS.md) has the reasons for the numbers in the code.
- Dictionaries, and files from zstd before version 0.8, are not supported.
- The library refuses three kinds of wrong data that the `zstd` program reads without a word. A Huffman stream has to end exactly at its
  first bit; RFC 8878, section 4.2.2, calls anything else faulty. And a compressed block of 0 bytes has no room for the two headers that
  section 3.1.1.3 asks for. And a repeat may not reach further back than the window size in the header of its frame, even if the data
  goes back further: that size is the promise by which a reader chooses its memory. We have seen all three only in files that we had
  damaged or made on purpose, never in one that `zstd` had written.

## Running the tests

```sh
git clone https://github.com/frogfishio/oberon-zstd.git
cd oberon-zstd
gritpack sync
oberon run --member tests/stream
```

Exit status 0 means that every test passed. A failure names the line that failed. The frames of this test are made by hand from the
standard, for what the `zstd` program seldom writes, and for each way to break the format.

With the `zstd` program installed, this compares the library with it: levels 1 to 22, `--fast`, `--long`, with and without checksum and
size, damaged files, and files that this library has packed.

```sh
oberon build -O --member tests/files -o files.bin
mkdir files
sh tests/files/run.sh ./files.bin files
```

Checked on macOS arm64 and Linux x86-64, in debug and optimized builds. Oberon 1.2.0 or later is needed.

MIT licensed. Depends on `@oberon/stdlib`.
