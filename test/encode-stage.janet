# encode-stage.janet - the value classes, sorted keys, cycles,
# non-finite and unencodable refusals, the mixed-key table and the shared
# acyclic reference. Run from the package root. Licence: AGPL-3.0.
(import ../jennystats/json)

(def BOUND 1024)
(defn caught [thunk]
  (var res nil)
  (try (thunk) ([e] (set res e)))
  res)

(defn assert-eq [a b msg]
  (unless (deep= a b) (errorf "FAIL %s: %q != %q" msg a b)))

(defn assert-kind [thunk kind msg]
  (def r (caught thunk))
  (assert (json/refusal? r) (string msg ": must raise a refusal, got " (describe r)))
  (assert (= kind (json/refusal-kind r))
          (string msg ": kind " (json/refusal-kind r) " != " kind))
  (assert (or (nil? (json/refusal-path r)) (string? (json/refusal-path r)))
          (string msg ": path is a string or nil"))
  (assert (not (empty? (json/refusal-text r))) (string msg ": text"))
  r)

# -- every 0.1.4 value class ----------------------------------------
(assert-eq (json/encode 1) "1" "integral double")
(assert-eq (json/encode 2.5) "2.5" "fraction")
(assert-eq (json/encode true) "true" "true")
(assert-eq (json/encode false) "false" "false")
(assert-eq (json/encode nil) "null" "nil")
(assert-eq (json/encode :null) "null" ":null precedence")
(assert-eq (json/encode :tag) "\"tag\"" "keyword name")
(assert-eq (json/encode "s") "\"s\"" "string")
(assert-eq (json/encode @"buf") "\"buf\"" "buffer")
(assert-eq (json/encode @[1 2]) "[1,2]" "array")
(assert-eq (json/encode (tuple 1 2)) "[1,2]" "tuple")
(assert-eq (json/encode @{"a" 1}) "{\"a\":1}" "table")
(assert-eq (json/encode {"a" 1}) "{\"a\":1}" "struct")

# --  and sorted raw keys and the mixed table ------------------
(assert-eq (json/encode {:z 1 :a 2}) "{\"a\":2,\"z\":1}" "sorted keyword keys")
(assert-eq (json/encode @{"z" 1 "a" 2}) "{\"a\":2,\"z\":1}" "sorted string keys")
(assert-eq (json/encode @{"b" 1 :a 2}) "{\"b\":1,\"a\":2}" "raw key order")
(assert-eq (json/encode @{"a" 1 :a 2}) "{\"a\":1,\"a\":2}"
           "duplicate emitted name")
(assert (= :duplicate-member
           (json/refusal-kind (caught (fn [] (json/decode (json/encode @{"a" 1 :a 2}))))))
        "the emitted duplicate document refuses at decode")
(assert-eq (json/encode 9007199254740992) "9007199254740992" "2^53 exact token")
(assert-eq (json/encode 0.1) "0.1" "shortest round-trip form")

# -- cycles refuse as cycle at every depth --------------------------
(def self @{})
(put self :self self)
(def cyc-r (assert-kind (fn [] (json/encode self)) :cycle "direct cycle"))
(assert (nil? (string/find "0x" (json/refusal-text cyc-r))) "no address in text")
(def a @[])
(array/push a @[a])
(assert-kind (fn [] (json/encode a)) :cycle "nested cycle")
# a cycle at or beyond the bound still refuses cycle, never max-depth
(var wrapped self)
(for _ 0 1100 (set wrapped @[wrapped]))
(assert-kind (fn [] (json/encode wrapped)) :cycle "cycle beyond the bound")

# -- non-finite, unencodable and invalid-key carry paths ------------
(def nf (assert-kind (fn [] (json/encode math/nan)) :non-finite-number "NaN"))
(assert (string? (json/refusal-path nf)) "NaN carries a path")
(assert-kind (fn [] (json/encode math/inf)) :non-finite-number "+inf")
(assert-kind (fn [] (json/encode (- math/inf))) :non-finite-number "-inf")
(def un (assert-kind (fn [] (json/encode (fn []))) :unencodable-type "function"))
(assert (string? (json/refusal-path un)) "function carries a path")
(def ik (assert-kind (fn [] (json/encode @{1 "x"})) :invalid-key "non-string key"))
(assert (string? (json/refusal-path ik)) "invalid-key carries the object path")
(def nested-nf (assert-kind (fn [] (json/encode @{"a" @[1 math/nan]}))
                            :non-finite-number "nested non-finite"))
(assert (not (empty? (json/refusal-path nested-nf))) "nested path")

# --  and  (encode): invalid UTF-8 ---------------------------------
(def bad (string/from-bytes 0xFF 0xFE))
(def bu (assert-kind (fn [] (json/encode bad)) :unencodable-type "bad string"))
(assert (nil? (json/refusal-offset bu)) "encode offset is nil")
(assert-kind (fn [] (json/encode (buffer bad))) :unencodable-type "bad buffer")
(assert-kind (fn [] (json/encode (keyword bad))) :unencodable-type "bad keyword")
(def bk (assert-kind (fn [] (json/encode @{bad "x"})) :unencodable-type
                     "bad member name"))
(assert (string? (json/refusal-path bk)) "the member path")

# -- a shared acyclic reference is not a cycle ----------------------
(def leaf 7)
(var chain leaf)
(for _ 0 (- BOUND 2) (set chain @[chain]))
(def shared @[chain chain])
(def shared-out (json/encode shared))
(assert (= 2 (length (string/find-all "7" shared-out)))
        "the container is emitted twice")
(assert-kind (fn [] (json/encode @[chain @[chain]])) :max-depth
             "one further level is max-depth")
# and it is never a cycle
(assert (not (= :cycle (json/refusal-kind
                        (caught (fn [] (json/encode @[chain @[chain]]))))))
        "the shared case never refuses cycle")

# -- encode: the order selects the kind -------------------------------
# invalid-key (rank 7) beats max-depth (rank 9) at the encode stage
(var deep @{1 "x"})
(for _ 0 BOUND (set deep @[deep]))
(assert-kind (fn [] (json/encode deep)) :invalid-key
             "invalid-key beats max-depth")
# non-finite (rank 3) beats cycle (rank 4)
(def cyc @{})
(put cyc :n math/nan)
(put cyc :self cyc)
(assert-kind (fn [] (json/encode cyc)) :non-finite-number
             "non-finite beats cycle")

# unencodable-type (rank 10) loses to max-depth (rank 9)
(var deep-un (fn [] 1))
(for _ 0 (inc BOUND) (set deep-un @[deep-un]))
(assert-kind (fn [] (json/encode deep-un)) :max-depth
             "max-depth beats unencodable-type")

# -- the encode stage's same-stage pairs ------------------------------------
# Every reachable pair at this stage selects by rank.
(def fn-val (fn [] 1))
(assert-kind (fn [] (json/encode @{1 "x" :a math/nan})) :non-finite-number
             "non-finite beats invalid-key")
(assert-kind (fn [] (json/encode @{:a math/nan :b fn-val})) :non-finite-number
             "non-finite beats unencodable-type")
(def cyc-key @{})
(put cyc-key 1 "x")
(put cyc-key :self cyc-key)
(assert-kind (fn [] (json/encode cyc-key)) :cycle
             "cycle beats invalid-key")
(def cyc-un @{})
(put cyc-un :self cyc-un)
(put cyc-un :f fn-val)
(assert-kind (fn [] (json/encode cyc-un)) :cycle
             "cycle beats unencodable-type")
(assert-kind (fn [] (json/encode @{1 "x" :f fn-val})) :invalid-key
             "invalid-key beats unencodable-type")

(print "END-MARKER-ENCODE-STAGE")
