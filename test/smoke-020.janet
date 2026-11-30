# smoke-020.janet - Layer 1: the module loads, the public surface is the 29
# documented names, and one call of each entry point succeeds. Run from the
# package root. Licence: AGPL-3.0.
(import ../jennystats/json)

(defn assert-eq [a b msg]
  (unless (deep= a b) (errorf "FAIL %s: %q != %q" msg a b)))

(def PUBLIC
  ["parse" "encode-tree" "decode" "encode"
   "refusal?" "refusal-kind" "refusal-path" "refusal-offset"
   "refusal-offset-first" "refusal-text" "refusal-message"
   "node?" "node-kind" "node-path" "node-offset" "node-members"
   "node-items" "node-string" "node-number"
   "number-node" "string-node" "object-node" "array-node"
   "true-node" "false-node" "null-node"
   "member-key" "member-key-offset" "member-value"])
(assert (= 29 (length PUBLIC)) "the documented set is 29 names")

(def mod (require "./jennystats/json.janet"))
(each name PUBLIC
  (def binding (get mod (symbol name)))
  (assert (function? (get binding :value)) (string "missing export " name)))

(def parsed (json/parse "{\"a\":[1,2.5],\"b\":null}"))
(assert (= :value (get parsed 0)) "parse returns a value outcome")
(def tree (get parsed 1))
(assert (json/node? tree) "parse returns a tree")

(assert-eq (json/encode-tree tree) "{\"a\":[1,2.5],\"b\":null}" "encode-tree")
(assert-eq (json/decode "{\"a\":[1,2.5],\"b\":null}")
           @{"a" @[1 2.5] "b" :null} "decode")
(assert-eq (json/encode @{"a" @[1 2.5] "b" :null})
           "{\"a\":[1,2.5],\"b\":null}" "encode")

(print "json 0.2.0 smoke ok")
(print "END-MARKER-SMOKE-020")
