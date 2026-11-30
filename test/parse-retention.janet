# parse-retention.janet - the number-lexeme retention law: member order,
# duplicate retention with both key offsets, the empty member name, the escape
# fixture and verbatim lexemes. Run from the package root. Licence: AGPL-3.0.
(import ../jennystats/json)

(defn assert-eq [a b msg]
  (unless (deep= a b) (errorf "FAIL %s: %q != %q" msg a b)))

(defn tree-of [bytes]
  (def out (json/parse bytes))
  (assert (= :value (get out 0)) "parse returns a value outcome")
  (get out 1))

# -- duplicate retention with both key offsets -----------------------
(def dup (tree-of "{\"a\":1,\"a\":2}"))
(def members (json/node-members dup))
(assert-eq (length members) 2 "both members retained")
(assert-eq (json/member-key (get members 0)) "a" "first key")
(assert-eq (json/member-key (get members 1)) "a" "second key")
(assert-eq (json/member-key-offset (get members 0)) 1 "first key offset")
(assert-eq (json/member-key-offset (get members 1)) 7 "second key offset")
(assert-eq (json/node-number (json/member-value (get members 0))) "1" "first value")
(assert-eq (json/node-number (json/member-value (get members 1))) "2" "second value")
(def p0 (json/node-path (json/member-value (get members 0))))
(def p1 (json/node-path (json/member-value (get members 1))))
(assert (not= p0 p1) "per-occurrence paths differ for a duplicate name")
(assert-eq p0
           (json/node-path (json/member-value
                             (get (json/node-members (tree-of "{\"a\":1,\"a\":2}")) 0)))
           "paths are stable across parses")

# -- member order at every depth -------------------------------------
(def fx (string (slurp "tests/fixtures/valid/object-nested.json")))
(def t (tree-of fx))
(def keys0 (map json/member-key (json/node-members t)))
(assert-eq (tuple ;keys0) ["z" "a" "m"] "top-level tree order")
(def z-value (json/member-value (get (json/node-members t) 0)))
(def z-item1 (get (json/node-items z-value) 1))
(def keys1 (map json/member-key (json/node-members z-item1)))
(assert-eq (tuple ;keys1) ["b" "a"] "nested tree order")

# -- the empty member name ------------------------------------------
(def empty-key (tree-of "{\"\":1}"))
(def ek (get (json/node-members empty-key) 0))
(assert-eq (json/member-key ek) "" "empty member name retained")
(assert-eq (json/member-key-offset ek) 1 "empty key offset")

# -- every legal escape accepted ------------------------------------
(def esc (tree-of (string (slurp "tests/fixtures/valid/string-escapes.json"))))
(def esc-value (json/node-string esc))
(def want (string "quote\" backslash\\ solidus/ backspace\b formfeed\f newline\n "
                  "return\r tab\t AA e-acuteé control" (string/from-bytes 1)
                  " hexupperé emoji😀"))
(assert-eq esc-value want "every legal escape decodes, solidus accepted")

# -- number lexemes verbatim -----------------------------------------------
(def nums (tree-of (string (slurp "tests/fixtures/valid/number-spellings.json"))))
(def lexemes (map |(json/node-number (json/member-value $)) (json/node-members nums)))
(assert-eq (tuple ;lexemes) ["1.0" "1e2" "-0.5" "1E+10" "0.0001" "10"]
           "number lexemes retained verbatim")

# -- RFC 8259 literal spellings --------------------------------------------
(assert-eq (json/node-kind (tree-of "true")) :true "true literal")
(assert-eq (json/node-kind (tree-of "false")) :false "false literal")
(assert-eq (json/node-kind (tree-of "null")) :null "null literal")
(assert-eq (length (json/node-items (tree-of "[]"))) 0 "empty array")
(assert-eq (length (json/node-members (tree-of "{}"))) 0 "empty object")

(print "END-MARKER-PARSE-RETENTION")
