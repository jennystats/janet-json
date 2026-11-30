# tree-contract.janet - the refusal value's field set,
# the node representation, the seven constructors, the accessors and the
# constructor refusals. Run from the package root.
# Licence: AGPL-3.0.
(import ../jennystats/json)

(defn assert-eq [a b msg]
  (unless (deep= a b) (errorf "FAIL %s: %q != %q" msg a b)))

(def KINDS
  [:json-syntax :invalid-utf8 :non-finite-number :cycle
   :number-out-of-range :invalid-argument :invalid-key
   :duplicate-member :max-depth :unencodable-type])

(defn caught [thunk]
  (var res nil)
  (try (thunk) ([e] (set res e)))
  res)

(defn assert-refusal [thunk kind msg]
  (def r (caught thunk))
  (assert (json/refusal? r) (string msg ": must raise a refusal, got " (describe r)))
  (assert (= kind (json/refusal-kind r)) (string msg ": kind"))
  (assert (string? (json/refusal-text r)) (string msg ": text is a string"))
  (assert (not (empty? (json/refusal-text r))) (string msg ": text is non-empty"))
  (assert (nil? (json/refusal-path r)) (string msg ": constructor path is nil"))
  (assert (nil? (json/refusal-offset r)) (string msg ": constructor offset is nil"))
  r)

# -- the node representation ------------------------------------------------
(def s (json/string-node "hi"))
(assert (json/node? s) "string-node is a node")
(assert-eq (json/node-kind s) :string "string node kind")
(assert-eq (json/node-path s) "" "hand-built node path is empty")
(assert (nil? (json/node-offset s)) "hand-built node offset is nil")
(assert-eq (json/node-string s) "hi" "node-string")

(def num (json/number-node "-1.5e2"))
(assert-eq (json/node-kind num) :number "number node kind")
(assert-eq (json/node-number num) "-1.5e2" "number lexeme retained verbatim")

(assert-eq (json/node-kind (json/true-node)) :true "true node")
(assert-eq (json/node-kind (json/false-node)) :false "false node")
(assert-eq (json/node-kind (json/null-node)) :null "null node")

(def m1 {:key "a" :key-offset nil :value num})
(def m2 {:key "" :key-offset nil :value (json/true-node)})
(def obj (json/object-node [m1 m2]))
(assert-eq (json/node-kind obj) :object "object node kind")
(def members (json/node-members obj))
(assert-eq (length members) 2 "object member count")
(assert-eq (json/member-key (get members 0)) "a" "member key")
(assert (nil? (json/member-key-offset (get members 0)))
        "hand-built member key-offset is nil")
(assert-eq (json/member-value (get members 0)) num "member value")

(def arr (json/array-node [(json/null-node) obj]))
(assert-eq (json/node-kind arr) :array "array node kind")
(assert-eq (length (json/node-items arr)) 2 "array item count")
(assert-eq (json/node-kind (get (json/node-items arr) 1)) :object "nested node kind")

(assert (not (json/node? {:type :bogus :path "" :offset nil}))
        "unknown type is not a node")
(assert (not (json/node? 5)) "a number is not a node")
(assert (not (json/refusal? s)) "a node is not a refusal")

# -- every constructor refusal carries the field set -----------------
(def FIELDS [:kind :offset :offset-first :path :text])

(defn assert-fields [r msg]
  (assert (json/refusal? r) (string msg ": is a refusal"))
  (assert (not (nil? (index-of (json/refusal-kind r) KINDS)))
          (string msg ": closed kind"))
  (assert (struct? r) (string msg ": is a struct"))
  # the field list is closed. A nil-valued key does not exist in a
  # Janet struct, so the exact set is asserted over the fields that carry a
  # value: every key is one of the five, and every field carrying a value is
  # present. An added class field carries a value and fails here.
  (def present (tuple ;(sort (filter |(not (nil? (get r $))) FIELDS))))
  (assert (deep= present (tuple ;(sort (keys r))))
          (string msg ": exact field set, got "
                  (string/join (map string (sort (keys r))) " ")))
  (assert (nil? (json/refusal-offset-first r)) (string msg ": offset-first nil")))

# -- the constructors refuse malformed content -----------------------
(each lex ["01" "+1" "1." ".5" "" "1e" "-" "0x10" "1.2.3" " 1" "1 "]
  (def r (assert-refusal (fn [] (json/number-node lex)) :invalid-argument
                         (string "number-node " lex)))
  (assert-fields r (string "number-node " lex)))

(each lex ["0" "-0" "1.5" "1e10" "-1.2E-3" "10" "0.0"]
  (assert-eq (json/node-number (json/number-node lex)) lex (string "valid lexeme " lex)))

(def bad-utf8 (string/from-bytes 0xff 0xfe))
(def r-str (assert-refusal (fn [] (json/string-node bad-utf8)) :invalid-argument
                           "string-node invalid utf8"))
(assert-fields r-str "string-node invalid utf8")

(assert-refusal (fn [] (json/object-node [{:key 1 :key-offset nil :value num}]))
                :invalid-argument "object-node numeric key")
(assert-refusal (fn [] (json/object-node [{:key bad-utf8 :key-offset nil :value num}]))
                :invalid-argument "object-node invalid utf8 key")
(assert-refusal (fn [] (json/object-node [{:key "a" :key-offset nil :value 1}]))
                :invalid-argument "object-node member value not a node")
(assert-fields
  (assert-refusal (fn [] (json/object-node [42])) :invalid-argument
                  "object-node member not a struct")
  "object-node member not a struct")
(assert-fields
  (assert-refusal (fn [] (json/array-node [1])) :invalid-argument
                  "array-node item not a node")
  "array-node item not a node")
(assert-refusal (fn [] (json/array-node "x")) :invalid-argument
                "array-node argument not a tuple")

# -- the entry points carry the same closed field set ---------------
# One refusal per entry point, each through the field-list check.
(each [thunk msg] [[(fn [] (json/parse 42)) "parse non-bytes"]
                   [(fn [] (json/decode 42)) "decode non-value"]
                   [(fn [] (json/encode math/nan)) "encode non-finite"]
                   [(fn [] (json/encode-tree 42)) "encode-tree non-tree"]]
  (assert-fields (caught thunk) msg))

# The full five-field set, where every field carries a value: a parsed
# duplicate refusal carries exactly [:kind :offset :offset-first :path :text].
(def dup-r (caught (fn [] (json/decode "{\"a\":1,\"a\":2}"))))
(assert (= :duplicate-member (json/refusal-kind dup-r))
        "the parsed duplicate refuses duplicate-member")
(assert (deep= [:kind :offset :offset-first :path :text]
               (tuple ;(sort (keys dup-r))))
        "the parsed duplicate carries exactly the five fields")

# -- the refusal message derives from the fields alone ----------------------
(def r (caught (fn [] (json/number-node "01"))))
(def msg (json/refusal-message r))
(assert (string? msg) "refusal-message returns a string")
(assert (not (empty? msg)) "refusal-message is non-empty")
(assert (not (nil? (string/find "invalid-argument" msg))) "message names the kind")
# -- the second mirror half -----------------------------------------
# For each fixture and a crafted tree: parse, encode-tree, parse the
# emitted bytes again, and check every member key of the re-parsed tree. A
# key that is not a valid UTF-8 string cannot exist in the re-parsed tree,
# and a malformed tree is refused before emission.
(defn check-member-keys [node msg]
  (case (json/node-kind node)
    :object
    (each m (json/node-members node)
      (def k (json/member-key m))
      (assert (string? k) (string msg ": a member key is a string"))
      (assert (json/node? (json/string-node k))
              (string msg ": a member key is valid UTF-8"))
      (check-member-keys (json/member-value m) msg))
    :array
    (each item (json/node-items node) (check-member-keys item msg))
    nil))

(var mirrors 0)
(each name (os/dir "tests/fixtures/valid")
  (when (string/has-suffix? ".json" name)
    (++ mirrors)
    (def doc-bytes (slurp (string "tests/fixtures/valid/" name)))
    (def tree (get (json/parse doc-bytes) 1))
    (def emitted (json/encode-tree tree))
    (def again (get (json/parse emitted) 1))
    (check-member-keys again (string "mirror " name))))
(assert (= 12 mirrors) (string "mirror: twelve fixtures, got " mirrors))

# a crafted tree: a forged node with an invalid-UTF-8 string value is
# refused before emission
(def forged-str
  (json/array-node
    (tuple {:type :string :path "" :offset nil
            :value (string/from-bytes 0xff)})))
(def fs (caught (fn [] (json/encode-tree forged-str))))
(assert (= :invalid-argument (json/refusal-kind fs))
        "mirror: a forged invalid UTF-8 node is refused before emission")
(assert (nil? (json/refusal-offset fs))
        "mirror: no offset without provenance")

(print "END-MARKER-TREE-CONTRACT")
