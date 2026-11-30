# Changelog

## 0.2.0

### Highlights

- Bad data is refused by name. A refusal names the error kind and the
  exact place in the file. The previous version kept the last
  duplicate value and said nothing.
- Duplicate object keys are refused by `decode` at every depth. No value
  is silently dropped. The byte-exact paths keep both members: `parse`
  records each with its own offset, and `encode-tree` writes them
  unchanged.
- The same file always produces the same refusal. The library ranks
  the errors; the highest-ranked error wins.
- Every entry gives a good result or a clean refusal. This holds for
  data read from a file and for data your program builds by hand.
- Text must be valid UTF-8. `decode` refuses numbers outside the finite
  double range; `parse` keeps the exact lexeme of any JSON number. The
  output has one fixed form: the same data always gives the same bytes.
- Member order and number spelling are kept. `1e2` stays `1e2`.
  Negative zero stays negative zero.
- Refusals carry a precise path: the array position, the escaped name
  and the occurrence number.
- Bounded reads: a program can read part of a large file and stop. A
  stop returns the count, path and offset of the value where the walk
  stopped.
- Edge numbers have decided answers: values beyond the 64-bit integer
  range, negative zero and boundary integers each have a fixed
  answer.

### Compatibility

- Duplicate keys: the previous version kept the last value. `decode`
  refuses the input. A program that relied on last-wins must handle the
  `duplicate-member` refusal instead.
- Speed: decoding takes about four times longer than the previous
  version (2 to 7 times across file shapes). The reason is the
  additional checks: the library builds a full map of the file, marks
  the place of every value and walks it before it answers. The checks
  mean fewer errors and data you can verify. The times stay small; the
  test files decode in well under a millisecond.
