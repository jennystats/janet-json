(import ../jennystats/json)

(defn assert-eq [a b msg]
  (unless (deep= a b) (errorf "FAIL %s: %q != %q" msg a b)))

# scalars
(assert-eq (json/decode "123") 123 "int")
(assert-eq (json/decode "-2.5") -2.5 "negative float")
(assert-eq (json/decode "1e3") 1000 "exponent")
(assert-eq (json/decode "true") true "true")
(assert-eq (json/decode "false") false "false")
(assert-eq (json/decode "null") :null "null -> :null")

# containers, nesting, whitespace
(assert-eq (json/decode "[]") @[] "empty array")
(assert-eq (json/decode "{}") @{} "empty object")
(assert-eq (json/decode "[1, [2, [3]]]") @[1 @[2 @[3]]] "nested arrays")
(assert-eq (json/decode "{\"a\": {\"b\": [1, 2]}}") @{"a" @{"b" @[1 2]}} "nested obj")
(assert-eq (json/decode " [ 1 ,\n\t2 ] ") @[1 2] "whitespace")

# strings and escapes
(assert-eq (json/decode "\"hi\"") "hi" "plain string")
(assert-eq (json/decode "\"a\\\"b\\\\c\\n\\t\\r\\/\\b\\f\"")
           "a\"b\\c\n\t\r/\b\f" "std escapes")
(assert-eq (json/decode "\"\\u0041\\u00e9\\u4e2d\"") "Aé中" "bmp \\u escapes")
(assert-eq (json/decode "\"\\uD83D\\uDE00\"") "\xF0\x9F\x98\x80" "surrogate pair")

# errors: bad input must error, not silently pass
(var caught false)
(try (json/decode "{\"a\":}") ([e] (set caught true)))
(assert caught "unterminated value errors")
(set caught false)
(try (json/decode "[1,2") ([e] (set caught true)))
(assert caught "unterminated array errors")
(set caught false)
(try (json/decode "12 34") ([e] (set caught true)))
(assert caught "trailing garbage errors")
(set caught false)
(try (json/decode "\"\\q\"") ([e] (set caught true)))
(assert caught "bad escape errors")
(def bad-arg (try (json/decode 123) ([e] e)))
(assert (json/refusal? bad-arg) "non-bytes input raises a refusal")
(assert (= :invalid-argument (json/refusal-kind bad-arg)) "non-bytes input kind")

# decode error paths - malformed input must raise the module's own refusal
# values (kind plus the offending content in text)
(defn assert-decode-refusal [input kind lbl]
  (def r (try (json/decode input) ([e] e)))
  (assert (json/refusal? r) (string lbl ": decode must raise a refusal"))
  (assert (= kind (json/refusal-kind r))
          (string lbl ": kind must be " kind ", got " (json/refusal-kind r)))
  (assert (string? (json/refusal-text r)) (string lbl ": text must be a string")))

(assert-decode-refusal "" :json-syntax "empty input")
(assert-decode-refusal "  \n\t" :json-syntax "whitespace-only input")
(assert-decode-refusal "{\"a\":" :json-syntax "input truncated after a colon")
(assert-decode-refusal "[1,2" :json-syntax "truncated array")
(assert-decode-refusal "{\"a\":1" :json-syntax "truncated object")
(assert-decode-refusal "tru" :json-syntax "truncated literal")
(assert-decode-refusal "\"abc" :json-syntax "unterminated string")
(assert-decode-refusal "\"\\q\"" :json-syntax "bad escape")
(assert-decode-refusal "\"\\uZZZZ\"" :json-syntax "non-hex \\u escape")
(assert-decode-refusal "\"\\u12\"" :json-syntax "truncated \\u escape")
(assert-decode-refusal "\"\\uD800\"" :json-syntax "lone high surrogate")
(assert-decode-refusal "\"\\uDC00\"" :json-syntax "lone low surrogate")
(assert-decode-refusal "\"\\uD800\\u0041\"" :json-syntax "bad surrogate pair")
(assert-decode-refusal "1.2.3" :json-syntax "trailing data after a number")
(assert-decode-refusal "-" :json-syntax "bare minus sign")
(assert-decode-refusal "{1:2}" :json-syntax "non-string object key")
(assert-decode-refusal "{\"a\" 1}" :json-syntax "missing colon")
(assert-decode-refusal "{\"a\":1 2}" :json-syntax "missing object separator")
(assert-decode-refusal "[1 2]" :json-syntax "missing array separator")
(assert-decode-refusal "12 34" :json-syntax "trailing garbage is positioned")
(assert-decode-refusal "\"ab\\" :json-syntax "trailing backslash")

# encode: scalars
(assert-eq (json/encode 1) "1" "encode int (no .0)")
(assert-eq (json/encode 2.5) "2.5" "encode float shortest")
(assert-eq (json/encode 0.1) "0.1" "encode 0.1 shortest")
(assert-eq (json/encode true) "true" "encode true")
(assert-eq (json/encode :null) "null" "encode :null")
(assert-eq (json/encode nil) "null" "encode nil")
(assert-eq (json/encode "s") "\"s\"" "encode string")
(assert-eq (json/encode "a\"b\\c\n") "\"a\\\"b\\\\c\\n\"" "encode escapes")
(assert-eq (json/encode :tag) "\"tag\"" "encode keyword -> name")

# encode: containers, determinism, ordering
(assert-eq (json/encode [1 "a" nil]) "[1,\"a\",null]" "encode array")
(assert-eq (json/encode {:z 1 :a 2}) "{\"a\":2,\"z\":1}" "sorted keys")
(assert-eq (json/encode @{:nested [true :null]})
           "{\"nested\":[true,null]}" "nested encode")

# round trips
(def doc-data {"name" "jenny" "nums" [1 2.5] "inner" {"ok" true "miss" :null}})
(assert-eq (freeze (json/decode (json/encode doc-data))) doc-data
           "round trip (string keys; JSON normalises keyword keys to strings)")
(set caught false)
(try (json/encode math/nan) ([e] (set caught true)))
(assert caught "NaN errors")

# encode edge cases: encodable refusals carry their kind
(defn assert-enc-kind [v kind lbl]
  (def r (try (json/encode v) ([e] e)))
  (assert (= kind (json/refusal-kind r)) (string lbl ": kind " (json/refusal-kind r))))
(assert-enc-kind math/inf :non-finite-number "Infinity")
(assert-enc-kind (- math/inf) :non-finite-number "-Infinity")
(assert-enc-kind (fiber/new (fn [])) :unencodable-type "unencodable type")
(assert-enc-kind @{1 "a"} :invalid-key "non-string object key")
(assert-eq (json/encode "\x01") "\"\\u0001\"" "encode a control char as \\u escape")
(assert-eq (json/encode @"buf") "\"buf\"" "encode a buffer as a string")
(assert-eq (json/encode @[]) "[]" "encode an empty array")
(assert-eq (json/encode @{}) "{}" "encode an empty table")
(assert-eq (json/encode -0.5) "-0.5" "encode a negative float")

# decode accepts the whole bytes family, not just strings
(assert-eq (json/decode @"[1]") @[1] "decode buffer input")
(assert-eq (json/decode :null) :null "decode keyword input")
(assert-eq (json/decode (symbol "123")) 123 "decode symbol input")

(print "json smoke ok")
