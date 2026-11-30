# janet-json

JSON decode/encode in plain Janet - one .janet file, no native module, no
build step. It runs anywhere Janet does, including statically-linked Janet
binaries where the usual native-module route has pitfalls.

Part of [Jenny Stats](https://github.com/jennystats), a home for Janet data
and statistics packages. Jenny is just Janet.

Core stdlib only. Tested on Janet 1.42.1 and 1.43.0.

## Usage

All jenny modules install under a `jennystats/` namespace directory:
`(import jennystats/json)` - collision-proof against bare-name shadowing of
core symbols or other packages, by construction.

```janet
(import jennystats/json :as json)
```

Bytes to a tree, and the tree back to canonical bytes:

```janet
(def parsed (json/parse "{\"b\": [1, 2.5], \"a\": null}"))
(def tree (get parsed 1))       # [:value tree] or [:stop {...}]
(json/encode-tree tree)         # "{\"b\":[1,2.5],\"a\":null}"
```

Bytes or a tree to Janet values:

```janet
(json/decode "{\"a\": [1, 2.5]}")
# -> @{"a" @[1 2.5]}
(json/decode tree)
```

A Janet value to canonical bytes:

```janet
(json/encode {:z 1 :a [true nil]})
# -> "{\"a\":[true,null],\"z\":1}"
```

The tests use the plain import; the `:as` alias gives the same call sites
with the `json/` prefix.

## Install

Clone anywhere, then either:

**Import by path** - zero setup, works everywhere:

```janet
(import "/path/to/janet-json/jennystats/json.janet")
```

**Or make the module importable by name** - if you keep a Janet module
directory, symlink the file into it:

```bash
git clone https://github.com/jennystats/janet-json janet-json
mkdir -p /your/janet/module/dir/jennystats
ln -s "$(pwd)/janet-json/jennystats/json.janet" /your/janet/module/dir/jennystats
```

Then `(import jennystats/json)` works everywhere.

**Or with jpm** - installs into your module path:

```bash
jpm install https://github.com/jennystats/janet-json
```

## What version 0.2.0 gives you

The library checks your data and tells the truth about it. These are
the things it does for you.

### It tells the truth about bad data

The previous version kept the last duplicate value. It said nothing.
`decode` refuses the input. The refusal names the error. It gives
the exact place in the file. You find bad data at once. You never get
a quietly wrong answer.

### Duplicate keys are refused at every depth

An object that repeats a key is an error. It does not matter how deep it
sits. `decode` refuses it. No value is silently dropped. The byte-exact
paths keep both members: `parse` records each one with its own offset,
and `encode-tree` writes them unchanged.

### It always gives the same answer for the same problem

A file can hold more than one error. The library ranks the errors.
The highest-ranked error wins. The same file always produces the same
error. Your programs can depend on this.

### It never crashes on bad input

Every entry gives a good result or a clean refusal. There is no third
state. This holds for data you read from a file. It also holds for
data your program builds by hand. A mistake in hand-built data gets
the same clear refusal.

### It checks the details

Text must be valid UTF-8. `decode` refuses text that is not valid UTF-8
and numbers outside the finite double range; `parse` keeps the exact
lexeme of any JSON number, including one outside that range. The output
has one fixed form. The same data always gives the same bytes. Write the
same file twice, and the bytes match.

### Member order and number spelling are kept

The library keeps the order of object members as it read them. The
spelling of numbers is kept. `1e2` stays `1e2`. Negative zero stays
negative zero. The output form is fixed.

### Refusals carry a precise path

A refusal names the exact value. It gives the array position. It gives
the escaped name. It gives the occurrence number. Your program can
point at the exact value, not just the line.

### Bounded reads with a stop

A program can read part of a large file and stop. A stop returns the
count, path and offset of the value where the walk stopped.

### Edge numbers have decided answers

Values beyond the 64-bit integer range, negative zero and boundary
integers each have a fixed answer. The parser does not guess.

### About speed

This version is slower to decode than the previous version. Most
files take about five times longer. The reason is the additional
checks: the library builds a full map of the file, marks the place of
every value and walks it before it answers. The checks mean fewer
errors in your programs and data you can verify. The times stay small;
the test files decode in well under a millisecond.

## The two paths

The parse path is byte-exact. `parse` retains member order at every depth,
duplicate members with both key offsets and each number's exact text. It
returns `[:value tree]`, or `[:stop {...}]` when a budget callback stops the
walk. `encode-tree` writes members in tree order, number lexemes verbatim,
the minimal escape set and no insignificant whitespace:

- `\"`, `\\`, `\b`, `\f`, `\n`, `\r` and `\t` are written in short form;
  every other escaped character is written as `\u` with four lowercase hex
  digits. The solidus is accepted on input and never emitted.
- A number is never rewritten, so a document canonicalises without touching
  its numbers.

The value path keeps the 0.1.4 shapes: object to table, array to array,
string to string, true/false to boolean, null to `:null`, number to double.
`encode` sorts object keys by raw key value and writes the shortest
round-tripping number form (integers without a fraction). A table that mixes
string and keyword keys sorts by raw key value, so its emitted member names
are not necessarily in sorted order. `encode` does not merge rendered names:
a table carrying both the string key and the keyword of one name emits two
members with that name, and the emitted document is refused by `decode` as
`duplicate-member`. `nil` and `:null` both write `null` ahead of the general
keyword rule, and every other keyword writes its name.

Depth is bounded at 1024 containers. The root is depth 0, and a node at or
beyond the bound is refused as `max-depth` at `parse`, `decode`, `encode-tree`
and `encode`, including a well-formed tree built by hand. A tree built by hand
that bypasses the constructors refuses `invalid-argument` instead, and a
cyclic value refuses `cycle` at any depth: the order below selects the kind.

## Refusals

Every entry point raises a refusal value on invalid input. A refusal is a
struct carrying `:kind` and `:text`, plus `:offset` and `:path` when the
refusal has a position and `:offset-first` only for a duplicate member. Janet
omits a key whose value is nil, so a field that does not apply is absent and
its accessor returns nil. A bad byte at offset 5 in `{"a" 1`:

```janet
{:kind :json-syntax :offset 5 :text "unexpected byte: 1"}
```

`refusal?`, `refusal-kind`, `refusal-path`, `refusal-offset`,
`refusal-offset-first` and `refusal-text` read the fields, and
`refusal-message` renders a human message from them. The message is not
contract; branch on `kind`.

The ten kinds are `json-syntax`, `invalid-utf8`, `non-finite-number`,
`cycle`, `number-out-of-range`, `invalid-argument`, `invalid-key`,
`duplicate-member`, `max-depth` and `unencodable-type`. When one value
satisfies several conditions the first kind in that order is selected, so a
cyclic value refused `cycle` never reports `max-depth` and a grammar error
wins over an invalid byte in one document.

Offsets are 0-based byte offsets into the input as supplied. A refusal with
no document position carries a `nil` offset: the encode stage, a hand-built
node and a node constructor. A `duplicate-member` refusal carries the
repeated key's offset in `:offset` and the first occurrence's key offset in
`:offset-first`.

## The tree

A tree node is an immutable struct with `:type`, `:path` and `:offset`;
`node?` recognises one. `node-kind`, `node-path` and `node-offset` read
them. An object node carries `:members` (read with `node-members`), a tuple
of `{:key :key-offset :value}` structs read with `member-key`,
`member-key-offset` and `member-value`. An array node carries `:items`
(read with `node-items`). A string node carries its decoded value
(`node-string`), a number node its lexeme (`node-number`).

The seven constructors validate their content: `number-node` refuses a
malformed number lexeme, `string-node` refuses invalid UTF-8 and
`object-node` refuses a member name that is not a valid UTF-8 string or a key
that is not a string. `array-node`, `true-node`, `false-node` and `null-node`
complete the set. A hand-built node reports the empty path `""` and a `nil`
offset; a node `parse` produced records its absolute path and byte offset.

A path starts at `""` for the root. An array item appends a slash and the
item index. An object member appends a slash, the member name, `@` and the
0-based count of earlier members with the same name; the name escapes `~` as
`~0`, `/` as `~1` and `@` as `~2`. Every path resolves to one node.

## Bounded read

`parse` takes an optional budget callback. After the parse, the tree is walked
once in document order, and the callback is called once per value node before
that node's children as `(budget count node)`. The count is one-based, so the
root is 1; object member names are not nodes. Return `:continue` to continue;
any other value stops the walk with `[:stop {:count n :path p :offset o}]`.

## Differences from 0.1.4

This release is breaking on the decode surface:

- Refusals are values, raised instead of message strings.
- A repeated member name is refused as `duplicate-member` instead of silently
  keeping the last value.
- The non-JSON number spellings `+1`, `1.`, `01` and `.5`, raw control
  characters in strings and invalid UTF-8 are refused.
- `encode` refuses a string, buffer or keyword name whose bytes are not valid
  UTF-8 instead of emitting bytes its own parser rejects.
- Cyclic values refuse `cycle`, and nesting past 1024 containers refuses
  `max-depth`.

## Why pure Janet?

spork's json is a native module: C, and by default built linked against
`libjanet.so`. On a Janet that itself runs from that shared library, this is
one runtime and everything works as intended. On a statically-linked Janet
binary, though, that build brings in a *second* Janet runtime alongside the
host - separate state and GC - and values crossing between them come out
corrupt.

The same C can also be built without linking `libjanet.so`, so that it binds
to the host's exported API instead; spork's `json.c` built that way decodes
the same documents and, measured on this machine on a 544 KB document, is
about a hundred times faster than this module's decode. It does not
implement this module's tree, refusal or canonical byte contracts.

This module is the other side of that trade-off: plain Janet, core stdlib
only, bundles as source, nothing to build. For utility-scale JSON that is
a good trade-off - and the whole module is short enough to read in one go.

## Alternatives

- **[spork/json](https://github.com/janet-lang/spork)** - the reference C
  module. Fast, but a jpm-built native artifact (see "Why pure Janet?" for
  the static-binary caveat).
- **[janet-json-pure](https://github.com/Techcable/janet-json-pure)**
  (Techcable, unlisted) - a ~100-line PEG-based pure-Janet decoder. Its PEG
  decode measured ~4-5x faster than this module's 0.1.4 decode on a 700KB
  fixture (2026-10-02); against 0.2.0's decode the same document measures
  roughly twenty times slower; the exact ratio depends on the run.
  Its contract is Janet-native rather than spork-compatible (keyword
  keys, `nil` for null). Its encoder is ASCII-only and its errors
  carry no position.
- **[medea](https://github.com/pyrmont/medea)** (pyrmont, unlisted) - a
  PEG-based pure-Janet encoder/decoder with a CLI, by the author of
  testament. Its decode contract is the closest sibling to this module's:
  string keys, arrays, `:null` (spork-compatible shapes). Errors are generic
  ("invalid JSON"). Its encode offers pretty-printing, which this module does
  not.
- **[jayson](https://github.com/CFiggers/jayson)** (CFiggers, unlisted) - a pure-Janet
  encoder/decoder whose stated reason to exist is the same one as this
  module's: `spork/json` is a native module, so its functions cannot be
  marshalled into a `.jimage`. Its `null` contract differs: decodes to
  `:json/null` and accepts that keyword as an encoder input.
- **[janet-json](https://github.com/jennystats/janet-json)** (this module)
  differs from the above in a byte-exact parse tree, deterministic encoding,
  named refusals with byte offsets, full UTF-8 validation and a test suite
  with canonical-byte checks.

## Tests

```bash
./run_tests.sh
```

Runs the suite from the repo root under `strict` when it is installed, and
under plain `janet` otherwise; the runner is printed on the first line. The
tests use module-relative imports and need no setup.

`janet test/bench-tree.janet before|after` measures the value path before and
the tree path after on the twelve fixtures under `tests/fixtures/valid/` (min
of 5 timed runs, each run at or above 40 ms). `janet test/bench-encode.janet`
measures number-encode cost by value class.

## Licence

AGPLv3 - see `LICENSE`.

## AI assistance

The code in this repository was written with the assistance of a large language model and reviewed by its maintainer.
