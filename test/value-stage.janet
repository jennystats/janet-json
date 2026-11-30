# value-stage.janet - the retained value shapes, the decode-over-bytes half,
# the duplicate refusal's fields, number conversion, subtree independence, the
# bytes family and construction-recorded paths. Run from the package root.
# Licence: AGPL-3.0.
(import ../jennystats/json)

(defn caught [thunk]
  (var res nil)
  (try (thunk) ([e] (set res e)))
  res)

(defn tree-of [bytes] (get (json/parse bytes) 1))
(defn assert-eq [a b msg]
  (unless (deep= a b) (errorf "FAIL %s: %q != %q" msg a b)))

(defn non-finite? [x]
  (and (number? x) (or (not= x x) (not (< (math/abs x) math/inf)))))

# -- the retained value shapes ---------------------------------------
(assert-eq (json/decode "{\"a\":[1,2.5],\"b\":null,\"c\":true}")
           @{"a" @[1 2.5] "b" :null "c" true} "object to table, shapes")
(assert (table? (json/decode "{}")) "object decodes to a table")
(assert (array? (json/decode "[]")) "array decodes to an array")
(assert (string? (json/decode "\"s\"")) "string decodes to a string")
(assert-eq (json/decode "123") 123 "number to double")
(assert-eq (json/decode "null") :null "null to :null")

# -- the duplicate refusal's fields ---------------------------------
(def input "{\"x\":{\"a\":1,\"a\":2}}")
(def inner (get (json/node-members (get (json/node-members (tree-of input)) 0)) 0))
(def outer-obj (json/member-value (get (json/node-members (tree-of input)) 0)))
(def inner-members (json/node-members outer-obj))
(def m0 (get inner-members 0))
(def m1 (get inner-members 1))
(def r (caught (fn [] (json/decode input))))
(assert (= :duplicate-member (json/refusal-kind r)) "kind")
(assert (= "a" (json/refusal-text r)) "text is the member name")
(assert (= (json/member-key-offset m1) (json/refusal-offset r))
        "repeated key offset")
(assert (= (json/member-key-offset m0) (json/refusal-offset-first r))
        "first key offset")
(assert (= (json/node-path (json/member-value m1)) (json/refusal-path r))
        "path names the repeated member")
(assert (not (empty? (json/refusal-path r))) "the path is absolute")

# the refusal is stable across calls
(assert (= (json/refusal-path (caught (fn [] (json/decode input))))
           (json/refusal-path r)) "the same call yields the same path")

# -- numbers, range and negative zero -------------------------------
(assert-eq (json/decode "-2.5") -2.5 "negative fraction")
(assert-eq (json/decode "1e3") 1000 "exponent")
(def range-r (caught (fn [] (json/decode "1e400"))))
(assert (= :number-out-of-range (json/refusal-kind range-r)) "out of range kind")
(assert (= 0 (json/refusal-offset range-r)) "offset is the lexeme's first byte")
(assert (= "1e400" (json/refusal-text range-r)) "text is the lexeme")
(def nested-range (caught (fn [] (json/decode "[0,1e400]"))))
(assert (= 3 (json/refusal-offset nested-range)) "nested offset")
(assert-eq (/ 1 (json/decode "-0")) (- math/inf) "-0 is a negative zero")
(assert-eq (/ 1 (json/decode "-0.0")) (- math/inf) "-0.0 is a negative zero")

# -- no infinity or NaN from finite JSON text -----------------------
(each t ["1e400" "-1e400" "123e456" "1.79769313486232e+308"]
  (def rr (caught (fn [] (json/decode t))))
  (assert (= :number-out-of-range (json/refusal-kind rr)) (string "" t))
  (assert (not (non-finite? (caught (fn [] (json/decode t))))) "no infinity"))

# -- a subtree decode is independent of its siblings ----------------
(def t (tree-of "[1,{\"a\":1,\"a\":2},1e400]"))
(def items (json/node-items t))
(assert-eq (json/decode (get items 0)) 1 "a clean subtree decodes")
(assert (= :duplicate-member
           (json/refusal-kind (caught (fn [] (json/decode (get items 1))))))
        "the duplicate sibling is its own refusal")
(assert (= :number-out-of-range
           (json/refusal-kind (caught (fn [] (json/decode (get items 2))))))
        "the range sibling is its own refusal")

# -- a subtree refusal reports the subtree root's path --------------
(def inner-tree (get (json/node-items t) 1))
(def rr (caught (fn [] (json/decode inner-tree))))
(assert (not (empty? (json/node-path inner-tree)))
        "the subtree root carries its path")
(assert (not (empty? (json/refusal-path rr))) "the member path stays absolute")

# -- the bytes family at the top level ------------------------------
(def forms [ "{\"a\":1}" @"{\"a\":1}" (keyword "{\"a\":1}") (symbol "{\"a\":1}") ])
(each f forms
  (assert-eq (json/decode f) @{"a" 1} "every bytes form decodes alike"))
(assert-eq (json/decode @"[1]") @[1] "buffer")
(assert-eq (json/decode (symbol "123")) 123 "symbol")
(assert-eq (json/decode :null) :null "keyword")

# decode over bytes runs the parse stage and carries the same offsets
(def u8 (caught (fn []
                  (json/decode (string "{\"a\":\""
                                       (string/from-bytes 0xC3) "\"}")))))
(assert (= :invalid-utf8 (json/refusal-kind u8)) "decode over bytes invalid utf8")
(assert (= 6 (json/refusal-offset u8)) "the lead byte offset")
(def mix (caught (fn []
                   (json/decode (string "{\"a\" 1,\"b\":\""
                                        (string/from-bytes 0xC3) "\"}")))))
(assert (= :json-syntax (json/refusal-kind mix))
        "mixed document refuses json-syntax")
(assert (= 5 (json/refusal-offset mix)) "the grammar offset")

# -- the argument domain ---------------------------------------------------
(def bad (caught (fn [] (json/decode 42))))
(assert (= :invalid-argument (json/refusal-kind bad)) "decode on a number refuses")
(assert (nil? (json/refusal-path bad)) "invalid-argument path is nil")
(assert (nil? (json/refusal-offset bad)) "invalid-argument offset is nil")

# -- hand-built duplicates refuse -------------------------------------------
# A duplicated object never decodes, at any depth, whatever its provenance.
# The built refusal carries the empty path and no offsets.
(def built-dup
  (json/object-node
    (tuple {:key "a" :key-offset nil :value (json/number-node "1")}
           {:key "a" :key-offset nil :value (json/number-node "2")})))
(def bd (caught (fn [] (json/decode built-dup))))
(assert (= :duplicate-member (json/refusal-kind bd)) "built dup refuses")
(assert (= "" (json/refusal-path bd)) "built dup path is empty")
(assert (nil? (json/refusal-offset bd)) "built dup offset is nil")
(assert (nil? (json/refusal-offset-first bd))
        "built dup offset-first is nil")
(def built-dup-nested
  (json/object-node
    (tuple {:key "x" :key-offset nil
            :value (json/object-node
                     (tuple {:key "a" :key-offset nil
                             :value (json/number-node "1")}
                            {:key "a" :key-offset nil
                             :value (json/number-node "2")}))})))
(assert (= :duplicate-member
           (json/refusal-kind (caught (fn [] (json/decode built-dup-nested)))))
        "built nested dup refuses")

# -- the forged condition's own refusal shape --------------------------------
# The malformed node's condition refuses invalid-argument when no
# higher-ranked condition holds, and reports the node's construction-recorded
# provenance - the empty path and no offset for a hand-built node.
(def forged-only
  (struct :type :object :path "" :offset nil
          :members (tuple {:key "a" :key-offset nil :value 5})))
(def fo (caught (fn [] (json/decode forged-only))))
(assert (= :invalid-argument (json/refusal-kind fo))
        "the forged condition alone refuses invalid-argument")
(assert (= "" (json/refusal-path fo)) "forged path is the empty path")
(assert (nil? (json/refusal-offset fo)) "forged offset is nil")

# -- the value stage's same-stage pairs --------------------------------------
# The order is unconditional, so the forged condition selects over the
# duplicate and over the bound wherever both are detectable in one tree.
(defn wrap-node [node n]
  (var t node)
  (for _ 0 n (set t (json/array-node (tuple t))))
  t)

(def pair-dup
  (json/array-node
    (tuple
      (struct :type :object :path "" :offset nil
              :members (tuple {:key "k" :key-offset nil :value 5}))
      (json/object-node
        (tuple {:key "a" :key-offset nil :value (json/number-node "1")}
               {:key "a" :key-offset nil :value (json/number-node "2")})))))
(assert (= :invalid-argument
           (json/refusal-kind (caught (fn [] (json/decode pair-dup)))))
        "invalid-argument beats duplicate-member at the value stage")

(def pair-deep
  (json/array-node
    (tuple
      (struct :type :object :path "" :offset nil
              :members (tuple {:key "k" :key-offset nil :value 5}))
      (wrap-node (json/number-node "1") 1024))))
(assert (= :invalid-argument
           (json/refusal-kind (caught (fn [] (json/decode pair-deep)))))
        "invalid-argument beats max-depth at the value stage")

(print "END-MARKER-VALUE-STAGE")
