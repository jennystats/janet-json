# bench-tree.janet - the decode value path (before) and the tree path (after)
# on the twelve canonical fixtures under tests/fixtures/valid/. Run from the
# package root: janet test/bench-tree.janet before|after. The 0.1.4 baseline
# is measured by running the before mode against the v0.1.4 tag in a worktree;
# the shipped module is 0.2.0.
# Method: read each fixture once, time a minimum of five runs and keep each
# run at or above 40 ms (test/bench-encode.janet's method). Reports
# milliseconds and megabytes per second. Licence: AGPL-3.0.
(import ../jennystats/json)

(def mode (or (get (dyn *args*) 1) "before"))
(def dir "tests/fixtures/valid")

(defn- fixture-names []
  (def names @[])
  (each name (os/dir dir)
    (when (string/has-suffix? ".json" name) (array/push names name)))
  (sort names))

(defn- time-min5 [f]
  # one timed run = enough calls to last >= 40ms; report the min of 5
  (def t0 (os/clock))
  (f)
  (def per-call (max (- (os/clock) t0) 1e-7))
  (def reps (max 1 (math/floor (/ 0.04 per-call))))
  (var best math/inf)
  (loop [_ :range [0 5]]
    (def start (os/clock))
    (loop [_ :range [0 reps]] (f))
    (set best (min best (/ (- (os/clock) start) reps))))
  best)

(defn- mbps [bytes secs]
  (if (zero? secs) 0 (/ (/ bytes 1048576) secs)))

(defn- report [measure name bytes secs]
  (printf "%-9s %-22s %8d %10.3fms %8.2f MB/s"
          measure name bytes (* 1000 secs) (mbps bytes secs)))

(def names (fixture-names))
(unless (= 12 (length names))
  (errorf "bench-tree: expected 12 fixtures, found %d" (length names)))

(printf "mode=%s runtime=%s fixtures=%d" mode janet/version (length names))
(printf "%-9s %-22s %8s %11s %10s" "measure" "fixture" "bytes" "time" "rate")

(each name names
  (def raw (string (slurp (string dir "/" name))))
  (def nbytes (length raw))
  (case mode
    "before"
    (report "decode" name nbytes (time-min5 (fn [] (json/decode raw))))
    "after"
    (do
      (def tree (get (json/parse raw) 1))
      (report "parse" name nbytes (time-min5 (fn [] (json/parse raw))))
      (report "decode" name nbytes (time-min5 (fn [] (json/decode raw))))
      (report "encode-tree" name nbytes (time-min5 (fn [] (json/encode-tree tree))))
      (report "parse+enc" name nbytes
              (time-min5 (fn [] (json/encode-tree (get (json/parse raw) 1))))))
    (errorf "bench-tree: unknown mode %q" mode)))

(print "END-MARKER-BENCH-TREE")
