# canonical-fixpoint.janet - encode-tree
# emits each fixture's canonical bytes, the canonicalisation is a fixpoint,
# members are never sorted or deduplicated and number lexemes are never
# rewritten. Run from the package root. Licence: AGPL-3.0.
(import ../jennystats/json)

(defn caught [thunk]
  (var res nil)
  (try (thunk) ([e] (set res e)))
  res)

(defn tree-of [bytes]
  (get (json/parse bytes) 1))

(def DIR "tests/fixtures/valid")
(def NAMES ["array-mixed" "boolean-null" "empty-array" "empty-object"
            "negative-zero" "number-boundary" "number-spellings"
            "object-nested" "string-escapes" "top-level-number"
            "top-level-string" "whitespace-heavy"])

# twelve pairs exist and each encodes to its canonical bytes
(each name NAMES
  (def jpath (string DIR "/" name ".json"))
  (def cpath (string DIR "/" name ".canon"))
  (assert (not (nil? (os/stat jpath))) (string "missing " jpath))
  (assert (not (nil? (os/stat cpath))) (string "missing " cpath))
  (def bytes (string (slurp jpath)))
  (def canon (string (slurp cpath)))
  (def out (json/encode-tree (tree-of bytes)))
  (assert (= out canon) (string name " canon mismatch: " out))
  # encode-tree after parse is a fixpoint
  (def once (json/encode-tree (tree-of out)))
  (def twice (json/encode-tree (tree-of once)))
  (assert (= twice once) (string name " is not a fixpoint")))

# a non-sorted member order survives
(def nested
  (json/encode-tree (tree-of (string (slurp (string DIR "/object-nested.json"))))))
(assert (= nested
           "{\"z\":[1,{\"b\":2,\"a\":1}],\"a\":{\"nested\":{\"deep\":true}},\"m\":null}")
        "member order at every depth")

# no deduplication and no lexeme rewrite
(def dup (json/encode-tree (tree-of "{\"a\":1,\"a\":2}")))
(assert (= dup "{\"a\":1,\"a\":2}") "encode-tree never deduplicates")
(def nums
  (json/encode-tree (tree-of (string (slurp (string DIR "/number-spellings.json"))))))
(assert (= nums "{\"a\":1.0,\"b\":1e2,\"c\":-0.5,\"d\":1E+10,\"e\":0.0001,\"f\":10}")
        "number lexemes are never rewritten")

# the escape fixture is accepted; the solidus is never emitted
(def esc
  (json/encode-tree (tree-of (string (slurp (string DIR "/string-escapes.json"))))))
(assert (not (nil? (string/find "solidus/" esc))) "solidus is not escaped")
(assert (nil? (string/find "solidus\\/" esc)) "no solidus escape emitted")
(assert (not (nil? (string/find "\\u0001" esc))) "control char is written as \\u")
(assert (not (nil? (string/find "emoji😀" esc))) "non-ASCII text is raw UTF-8")

# no insignificant whitespace
(assert (nil? (string/find " " (json/encode-tree (tree-of " [ 1 , 2 ] "))))
        "no insignificant whitespace")

# encode-tree takes a tree only
(def bad (caught (fn [] (json/encode-tree 5))))
(assert (= :invalid-argument (json/refusal-kind bad)) "encode-tree on a number refuses")
(assert (nil? (json/refusal-path bad)) "invalid-argument path is nil")
(assert (nil? (json/refusal-offset bad)) "invalid-argument offset is nil")

(print "END-MARKER-CANONICAL-FIXPOINT")
