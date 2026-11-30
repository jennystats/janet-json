# refusal-text.janet - the bounded, address-free renderings
# of a refused key, an unencodable value and a rejected argument. Run from
# the package root. Licence: AGPL-3.0.
(import ../jennystats/json)

(defn caught [thunk]
  (var res nil)
  (try (thunk) ([e] (set res e)))
  res)

(defn assert-text [r kind needle msg]
  (assert (json/refusal? r) (string msg ": must raise a refusal, got " (describe r)))
  (assert (= kind (json/refusal-kind r)) (string msg ": kind " (json/refusal-kind r)))
  (assert (string? (json/refusal-text r)) (string msg ": text is a string"))
  (assert (not (empty? (json/refusal-text r))) (string msg ": text is non-empty"))
  (assert (not (nil? (string/find needle (json/refusal-text r))))
          (string msg ": text contains " needle ", got " (json/refusal-text r)))
  (assert (nil? (string/find "0x" (json/refusal-text r)))
          (string msg ": text carries no address")))

# -- an invalid-key refusal carries the refused key ------------------
(assert-text (caught (fn [] (json/encode @{42 "x"}))) :invalid-key "42"
             "number key")
(assert-text (caught (fn [] (json/encode @{true "x"}))) :invalid-key "true"
             "boolean key")
(assert-text (caught (fn [] (json/encode @{@{} "x"}))) :invalid-key "table"
             "table key")

# -- an unencodable-type refusal carries a type-class rendering ------
(assert-text (caught (fn [] (json/encode (fn [])))) :unencodable-type "function"
             "function")
(assert-text (caught (fn [] (json/encode (fiber/new (fn []))))) :unencodable-type "fiber"
             "fiber")
(assert-text (caught (fn [] (json/encode string/format))) :unencodable-type "cfunction"
             "cfunction")

# -- an invalid-argument refusal carries the rejected argument -------
(assert-text (caught (fn [] (json/parse 42))) :invalid-argument "number"
             "parse on a number")
(assert-text (caught (fn [] (json/encode-tree 42))) :invalid-argument "number"
             "encode-tree on a number")
(assert-text (caught (fn [] (json/decode 42))) :invalid-argument "number"
             "decode on a number")

# the rendering is bounded: a very long string argument is not dumped whole
(def long (string/repeat "x" 4096))
(def r (caught (fn [] (json/parse long))))
(assert (< (length (json/refusal-text r)) 128) "the rendering is bounded")

(print "END-MARKER-REFUSAL-TEXT")
