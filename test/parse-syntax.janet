# parse-syntax.janet - json-syntax offsets by family, the four non-JSON number
# spellings, the UTF-8 refusal and the parse collect-then-order rule. Run from
# the package root. Licence: AGPL-3.0.
(import ../jennystats/json)

(defn caught [thunk]
  (var res nil)
  (try (thunk) ([e] (set res e)))
  res)

(defn assert-syntax [input offset msg]
  (def r (caught (fn [] (json/parse input))))
  (assert (json/refusal? r) (string msg ": must raise a refusal, got " (describe r)))
  (assert (= :json-syntax (json/refusal-kind r)) (string msg ": kind"))
  (assert (= offset (json/refusal-offset r))
          (string msg ": offset " (json/refusal-offset r) " != " offset))
  (assert (string? (json/refusal-text r)) (string msg ": text"))
  (assert (not (empty? (json/refusal-text r))) (string msg ": non-empty text"))
  (assert (nil? (json/refusal-path r)) (string msg ": parse refusal path is nil"))
  r)

(defn assert-utf8 [input offset msg]
  (def r (caught (fn [] (json/parse input))))
  (assert (json/refusal? r) (string msg ": must raise a refusal"))
  (assert (= :invalid-utf8 (json/refusal-kind r)) (string msg ": kind"))
  (assert (= offset (json/refusal-offset r))
          (string msg ": offset " (json/refusal-offset r) " != " offset))
  (assert (not (empty? (json/refusal-text r))) (string msg ": text"))
  (assert (nil? (json/refusal-path r)) (string msg ": path is nil"))
  r)

(def C3 (string/from-bytes 0xC3))

# -- json-syntax offsets by family ------------------------------------
(assert-syntax "]" 0 "unexpected byte")
(assert-syntax "\"\\q\"" 1 "bad escape")
(assert-syntax (string "\"abc\\") 5 "truncated escape")
(assert-syntax "\"\\uD800\"" 1 "lone high surrogate")
(assert-syntax "\"\\uDC00\"" 1 "lone low surrogate")
(assert-syntax "\"\\uD800\\u0041\"" 7 "low surrogate out of range")
(assert-syntax "\"\\u12G4\"" 5 "invalid hex digit")
(assert-syntax (string "\"a" (string/from-bytes 1) "b\"") 2 "control character")
(assert-syntax "-x" 0 "malformed number")
(assert-syntax "-" 1 "bare minus at input end")
(assert-syntax "" 0 "empty document")
(assert-syntax "   " 3 "whitespace-only document")
(assert-syntax "{\"a\":1" 6 "truncated object")
(assert-syntax "[1,2" 4 "truncated array")
(assert-syntax "12 34" 3 "trailing data after whitespace")
(assert-syntax "1.2e" 4 "truncated exponent")
(assert-syntax "{\"a\" 1}" 5 "missing colon")
(assert-syntax "[1 2]" 3 "missing array separator")
(assert-syntax "tru" 0 "truncated literal")

# The fourteen families resolve to distinct renderings.
(def texts @[])
(each [input _] [["]" 0] ["\"\\q\"" 1] [(string "\"abc\\") 5] ["\"\\uD800\"" 1]
                ["\"\\uDC00\"" 1] ["\"\\uD800\\u0041\"" 7] ["\"\\u12G4\"" 5]
                [(string "\"a" (string/from-bytes 1) "b\"") 2] ["-x" 0] ["-" 1]
                ["" 0] ["{\"a\":1" 6] ["[1,2" 4] ["12 34" 3]]
  (array/push texts (json/refusal-text (caught (fn [] (json/parse input))))))
(var dup-text 0)
(each a texts
  (var seen 0)
  (each b texts (when (= a b) (++ seen)))
  (when (> seen 1) (++ dup-text)))
(assert (= 0 dup-text) "every family rendering is distinct")

# -- the four non-JSON number spellings ------------------------------
(assert-syntax "+1" 0 "+1")
(assert-syntax ".5" 0 ".5")
(assert-syntax "01" 1 "01")
(assert-syntax "1." 2 "1.")

# -- parse: invalid UTF-8 ---------------------------------------------
(assert-utf8 (string "\"a" C3 "\"") 2 "invalid byte in a string value")
(assert-utf8 (string "{\"" C3 "\":1}") 2 "invalid byte in a member name")

# The order selects json-syntax over invalid-utf8, whichever comes first.
(assert-syntax (string "{\"a\" 1,\"b\":\"" C3 "\"}") 5 "mixed pin 1")
(assert-syntax (string "{\"a\":\"" C3 "\",\"b\" 2}") 13 "mixed pin 2")

# -- parse: the bound never decides a kind ------------------------------
(def deep (string (string/repeat "[" 1024) "1" (string/repeat "]" 1024)))
(def clean-r (caught (fn [] (json/parse deep))))
(assert (json/refusal? clean-r) "clean over-bound document refuses")
(assert (= :max-depth (json/refusal-kind clean-r)) "clean over-bound kind is max-depth")
(assert (= 1024 (json/refusal-offset clean-r)) "max-depth offset is the at-bound node")

(def deep-syntax (string (string/repeat "[" 1024) "]" (string/repeat "]" 1024)))
(def syn-r (caught (fn [] (json/parse deep-syntax))))
(assert (= :json-syntax (json/refusal-kind syn-r)) "grammar error beyond the bound wins")

(def deep-u8 (string (string/repeat "[" 1024) "\"" C3 "\"" (string/repeat "]" 1024)))
(def u8-r (caught (fn [] (json/parse deep-u8))))
(assert (= :invalid-utf8 (json/refusal-kind u8-r)) "invalid utf8 beyond the bound wins")

# -- argument domain ------------------------------------------------------
(def bad (caught (fn [] (json/parse 123))))
(assert (= :invalid-argument (json/refusal-kind bad)) "parse on a number refuses")
(assert (nil? (json/refusal-path bad)) "invalid-argument path is nil")
(assert (nil? (json/refusal-offset bad)) "invalid-argument offset is nil")

(print "END-MARKER-PARSE-SYNTAX")
