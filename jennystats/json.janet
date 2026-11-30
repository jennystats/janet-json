# json.janet - pure-Janet JSON substrate: byte-exact tree, two stages,
# named refusals, canonical writer. Licence: AGPL-3.0 (see
# LICENSE). Why pure Janet: no native module, no C toolchain, core
# stdlib only - runs anywhere Janet does. Full rationale in the README.

# -- shared constants -------------------------------------------------------
(def -BOUND 1024)

(def -KINDS
  [:json-syntax :invalid-utf8 :non-finite-number :cycle
   :number-out-of-range :invalid-argument :invalid-key
   :duplicate-member :max-depth :unencodable-type])

(def -NODE-TYPES
  [:object :array :string :number :true :false :null])

# -- refusal value ----------------------------------------------------------
(defn -refuse
  "Raise a refusal value. Every entry point and constructor refuses this way."
  [kind path offset text &opt offset-first]
  (error {:kind kind :path path :offset offset :text text
          :offset-first offset-first}))

(defn refusal?
  "True when x is a refusal value."
  [x]
  (and (struct? x)
       (keyword? (get x :kind))
       (not (nil? (index-of (get x :kind) -KINDS)))
       (string? (get x :text))))

(defn refusal-kind "The refusal's kind keyword." [r] (get r :kind))
(defn refusal-path "The refusal's JSON path, or nil." [r] (get r :path))
(defn refusal-offset "The refusal's 0-based byte offset, or nil." [r] (get r :offset))
(defn refusal-offset-first
  "The duplicate member's first key offset; nil on every other kind."
  [r]
  (get r :offset-first))
(defn refusal-text "The refusal's offending content." [r] (get r :text))

(defn refusal-message
  "A human message built from the refusal fields alone. Not contract."
  [r]
  (string "json " (string (refusal-kind r))
          (if-let [p (refusal-path r)] (string " at path " p) "")
          (if-let [o (refusal-offset r)] (string " at offset " o) "")
          ": " (refusal-text r)))

# -- argument rendering (bounded, no address, no content dump) --------------
(defn -bounded [s n]
  (if (> (length s) n) (string (string/slice s 0 n) "...") s))

(defn -describe-arg
  "Render a rejected argument: scalars as type plus literal form, every
  other value by type name. Bounded; no address and no content dump."
  [x]
  (cond
    (nil? x) "nil"
    (boolean? x) (string "boolean " (if x "true" "false"))
    (number? x) (string "number " (string/format "%v" x))
    (string? x) (string "string \"" (-bounded x 32) "\"")
    (keyword? x) (string "keyword " (string/format "%v" x))
    (symbol? x) (string "symbol " (string/format "%v" x))
    (string (type x))))

(defn -invalid-arg [text]
  (-refuse :invalid-argument nil nil text))

# -- UTF-8 validation -------------------------------------------------------
(defn -cont? [b] (and (>= b 0x80) (<= b 0xBF)))

(defn -utf8-seq-len [b]
  (cond
    (< b 0x80) 1
    (and (>= b 0xC2) (<= b 0xDF)) 2
    (and (>= b 0xE0) (<= b 0xEF)) 3
    (and (>= b 0xF0) (<= b 0xF4)) 4
    1))

(defn -utf8-invalid
  "Index of the first byte that begins no valid UTF-8 sequence, or nil."
  [s]
  (def n (length s))
  (var i 0)
  (var bad nil)
  (while (and (nil? bad) (< i n))
    (def b (get s i))
    (def len
      (cond
        (< b 0x80) 1
        (and (>= b 0xC2) (<= b 0xDF))
        (if (and (< (+ i 1) n) (-cont? (get s (+ i 1)))) 2 0)
        (= b 0xE0)
        (if (and (< (+ i 2) n) (>= (get s (+ i 1)) 0xA0) (<= (get s (+ i 1)) 0xBF)
                 (-cont? (get s (+ i 2)))) 3 0)
        (and (>= b 0xE1) (<= b 0xEC))
        (if (and (< (+ i 2) n) (-cont? (get s (+ i 1))) (-cont? (get s (+ i 2)))) 3 0)
        (= b 0xED)
        (if (and (< (+ i 2) n) (>= (get s (+ i 1)) 0x80) (<= (get s (+ i 1)) 0x9F)
                 (-cont? (get s (+ i 2)))) 3 0)
        (and (>= b 0xEE) (<= b 0xEF))
        (if (and (< (+ i 2) n) (-cont? (get s (+ i 1))) (-cont? (get s (+ i 2)))) 3 0)
        (= b 0xF0)
        (if (and (< (+ i 3) n) (>= (get s (+ i 1)) 0x90) (<= (get s (+ i 1)) 0xBF)
                 (-cont? (get s (+ i 2))) (-cont? (get s (+ i 3)))) 4 0)
        (and (>= b 0xF1) (<= b 0xF3))
        (if (and (< (+ i 3) n) (-cont? (get s (+ i 1))) (-cont? (get s (+ i 2)))
                 (-cont? (get s (+ i 3)))) 4 0)
        (= b 0xF4)
        (if (and (< (+ i 3) n) (>= (get s (+ i 1)) 0x80) (<= (get s (+ i 1)) 0x8F)
                 (-cont? (get s (+ i 2))) (-cont? (get s (+ i 3)))) 4 0)
        0))
    (if (pos? len) (set i (+ i len)) (set bad i)))
  bad)

(defn -utf8-bytes-at
  "The bytes of the sequence beginning at i, clamped to the input end."
  [s i]
  (def n (length s))
  (def want (-utf8-seq-len (get s i)))
  (string (string/slice s i (min n (+ i want)))))

(defn -utf8? [s] (nil? (-utf8-invalid s)))

(defn -skip-ws [s i]
  (def n (length s))
  (var j i)
  (while (and (< j n) (def c (get s j))
              (or (= c 32) (= c 9) (= c 10) (= c 13)))
    (++ j))
  j)

(defn -utf8
  "Encode a code point as its UTF-8 byte sequence."
  [cp]
  (cond
    (< cp 0x80) (string/from-bytes cp)
    (< cp 0x800) (string/from-bytes (bor 0xC0 (brshift cp 6))
                                     (bor 0x80 (band cp 0x3F)))
    (< cp 0x10000) (string/from-bytes (bor 0xE0 (brshift cp 12))
                                      (bor 0x80 (band (brshift cp 6) 0x3F))
                                      (bor 0x80 (band cp 0x3F)))
    (string/from-bytes (bor 0xF0 (brshift cp 18))
                       (bor 0x80 (band (brshift cp 12) 0x3F))
                       (bor 0x80 (band (brshift cp 6) 0x3F))
                       (bor 0x80 (band cp 0x3F)))))

# -- JSON number lexeme -----------------------------------------------------
(defn -digit? [b] (and (>= b 48) (<= b 57)))

(defn -json-number?
  "True when s is a complete RFC 8259 number lexeme."
  [s]
  (def n (length s))
  (var i 0)
  (var ok true)
  (when (and (< i n) (= 45 (get s i))) (++ i))
  (cond
    (>= i n) (set ok false)
    (= 48 (get s i))
    (do (++ i) (when (and (< i n) (-digit? (get s i))) (set ok false)))
    (and (< i n) (>= (get s i) 49) (<= (get s i) 57))
    (do (++ i) (while (and (< i n) (-digit? (get s i))) (++ i)))
    (set ok false))
  (when (and ok (< i n) (= 46 (get s i)))
    (++ i)
    (var d 0)
    (while (and (< i n) (-digit? (get s i))) (++ i) (++ d))
    (when (zero? d) (set ok false)))
  (when (and ok (< i n) (or (= 101 (get s i)) (= 69 (get s i))))
    (++ i)
    (when (and (< i n) (or (= 43 (get s i)) (= 45 (get s i)))) (++ i))
    (var d 0)
    (while (and (< i n) (-digit? (get s i))) (++ i) (++ d))
    (when (zero? d) (set ok false)))
  (and ok (= i n)))

# -- tree nodes -------------------------------------------------------------
(defn -mk-node [t path offset extra]
  (table/to-struct (merge {:type t :path path :offset offset} extra)))

(defn node?
  "True when x is a tree node."
  [x]
  (and (struct? x)
       (not (nil? (index-of (get x :type) -NODE-TYPES)))))

(defn node-kind "The node's type keyword." [n] (get n :type))
(defn node-path "The node's recorded JSON path (empty for a hand-built node)." [n]
  (get n :path))
(defn node-offset "The node's recorded byte offset, or nil." [n] (get n :offset))
(defn node-members "The object node's member tuple, or nil." [n] (get n :members))
(defn node-items "The array node's item tuple, or nil." [n] (get n :items))
(defn node-string "The string node's decoded value, or nil." [n] (get n :value))
(defn node-number "The number node's lexeme string, or nil." [n] (get n :lexeme))

(defn member-key "A member struct's key." [m] (get m :key))
(defn member-key-offset "A member struct's key byte offset, or nil." [m]
  (get m :key-offset))
(defn member-value "A member struct's value node." [m] (get m :value))

(defn number-node
  "Build a number node from a JSON number lexeme. Refuses a malformed lexeme."
  [lexeme]
  (unless (string? lexeme)
    (-invalid-arg (string "number-node: expected string, got "
                          (-describe-arg lexeme))))
  (unless (-json-number? lexeme)
    (-invalid-arg (string "number-node: not a JSON number lexeme: "
                          (-describe-arg lexeme))))
  (-mk-node :number "" nil {:lexeme lexeme}))

(defn string-node
  "Build a string node from a valid UTF-8 string. Refuses invalid bytes."
  [value]
  (unless (string? value)
    (-invalid-arg (string "string-node: expected string, got "
                          (-describe-arg value))))
  (when-let [i (-utf8-invalid value)]
    (-invalid-arg (string "string-node: invalid UTF-8 at byte " i)))
  (-mk-node :string "" nil {:value value}))

(defn -member-ok? [m]
  (and (struct? m)
       (string? (get m :key))
       (nil? (-utf8-invalid (get m :key)))
       (node? (get m :value))))

(defn object-node
  "Build an object node from a tuple of member structs. Validates every key
  and member value."
  [members]
  (unless (tuple? members)
    (-invalid-arg (string "object-node: expected a tuple of members, got "
                          (-describe-arg members))))
  (each m members
    (unless (struct? m)
      (-invalid-arg (string "object-node: member is not a struct: "
                            (-describe-arg m))))
    (def key (get m :key))
    (unless (string? key)
      (-invalid-arg (string "object-node: member key is not a string: "
                            (-describe-arg key))))
    (when-let [i (-utf8-invalid key)]
      (-invalid-arg (string "object-node: member key invalid UTF-8 at byte " i)))
    (unless (node? (get m :value))
      (-invalid-arg (string "object-node: member value is not a node: "
                            (-describe-arg (get m :value))))))
  (-mk-node :object "" nil {:members members}))

(defn array-node
  "Build an array node from a tuple of nodes."
  [items]
  (unless (tuple? items)
    (-invalid-arg (string "array-node: expected a tuple of nodes, got "
                          (-describe-arg items))))
  (each item items
    (unless (node? item)
      (-invalid-arg (string "array-node: item is not a node: "
                            (-describe-arg item)))))
  (-mk-node :array "" nil {:items items}))

(defn true-node "The true literal node." [] (-mk-node :true "" nil {}))
(defn false-node "The false literal node." [] (-mk-node :false "" nil {}))
(defn null-node "The null literal node." [] (-mk-node :null "" nil {}))

# -- parse stage ------------------------------------------------------------
(defn -enc-string-body
  "JSON string body (quotes included): the minimal escape set, short form
  for the named escapes, \\u with four lowercase hex digits for the rest."
  [x]
  (def acc @"\"")
  (each c (string x)
    (cond
      (= c 34) (buffer/push-string acc "\\\"")
      (= c 92) (buffer/push-string acc "\\\\")
      (= c 8) (buffer/push-string acc "\\b")
      (= c 12) (buffer/push-string acc "\\f")
      (= c 10) (buffer/push-string acc "\\n")
      (= c 13) (buffer/push-string acc "\\r")
      (= c 9) (buffer/push-string acc "\\t")
      (< c 32) (buffer/push-string acc (string/format "\\u%04x" c))
      (buffer/push-byte acc c)))
  (buffer/push-string acc "\"")
  (string acc))

(defn -path-escape [k]
  (def out @"")
  (each b k
    (case b
      126 (buffer/push-string out "~0")
      47 (buffer/push-string out "~1")
      64 (buffer/push-string out "~2")
      (buffer/push-byte out b)))
  (string out))

(defn -member-path [parent key ordinal]
  (string parent "/" (-path-escape key) "@" ordinal))

(defn -index-path [parent idx]
  (string parent "/" idx))

(defn -snippet [s i]
  (def n (length s))
  (if (>= i n)
    "<end of input>"
    (do
      (def out @"")
      (var j i)
      (def end (min n (+ i 16)))
      (while (< j end)
        (def b (get s j))
        (if (and (>= b 32) (< b 127))
          (buffer/push-byte out b)
          (buffer/push-string out (string/format "\\x%02x" b)))
        (++ j))
      (string out))))

(defn -syntax [offset family s i]
  (-refuse :json-syntax nil offset (string family ": " (-snippet s i))))

(defn -hex-val [b]
  (cond
    (and (>= b 48) (<= b 57)) (- b 48)
    (and (>= b 65) (<= b 70)) (+ 10 (- b 65))
    (and (>= b 97) (<= b 102)) (+ 10 (- b 97))
    -1))

(defn -parse-string-token
  "i points at the opening quote; returns [decoded next]. Refuses on failure."
  [s i]
  (def n (length s))
  (def acc @"")
  (var j (+ i 1))
  (var done false)
  (while (not done)
    (when (>= j n)
      (-syntax n "truncated string" s i))
    (def c (get s j))
    (cond
      (= c 34) (do (set done true) (++ j))
      (= c 92)
      (do
        (def e (get s (+ j 1)))
        (when (nil? e) (-syntax n "truncated escape" s j))
        (cond
          (= e 34) (do (buffer/push-byte acc 34) (set j (+ j 2)))
          (= e 92) (do (buffer/push-byte acc 92) (set j (+ j 2)))
          (= e 47) (do (buffer/push-byte acc 47) (set j (+ j 2)))
          (= e 98) (do (buffer/push-byte acc 8) (set j (+ j 2)))
          (= e 102) (do (buffer/push-byte acc 12) (set j (+ j 2)))
          (= e 110) (do (buffer/push-byte acc 10) (set j (+ j 2)))
          (= e 114) (do (buffer/push-byte acc 13) (set j (+ j 2)))
          (= e 116) (do (buffer/push-byte acc 9) (set j (+ j 2)))
          (= e 117)
          (let [k (+ j 2)]
            (var cp 0)
            (var t 0)
            (while (< t 4)
              (def hk (+ k t))
              (when (>= hk n) (-syntax n "truncated unicode escape" s j))
              (def h (-hex-val (get s hk)))
              (when (< h 0) (-syntax hk "invalid hex digit" s hk))
              (set cp (+ (* cp 16) h))
              (++ t))
            (def after (+ k 4))
            (cond
              (and (>= cp 0xD800) (<= cp 0xDBFF))
              (do
                (unless (and (< (+ after 1) n)
                             (= 92 (get s after)) (= 117 (get s (+ after 1))))
                  (-syntax j "lone surrogate" s j))
                (var lo 0)
                (var t2 0)
                (while (< t2 4)
                  (def hk (+ after 2 t2))
                  (when (>= hk n) (-syntax n "truncated unicode escape" s after))
                  (def h (-hex-val (get s hk)))
                  (when (< h 0) (-syntax hk "invalid hex digit" s hk))
                  (set lo (+ (* lo 16) h))
                  (++ t2))
                (unless (and (>= lo 0xDC00) (<= lo 0xDFFF))
                  (-syntax after "low surrogate out of range" s after))
                (buffer/push-string acc
                  (-utf8 (+ 0x10000 (* 0x400 (- cp 0xD800)) (- lo 0xDC00))))
                (set j (+ after 6)))
              (and (>= cp 0xDC00) (<= cp 0xDFFF))
              (-syntax j "lone surrogate" s j)
              (do
                (buffer/push-string acc (-utf8 cp))
                (set j after))))
          (-syntax j "bad escape" s j)))
      (< c 32)
      (-syntax j "control character" s j)
      (do (buffer/push-byte acc c) (++ j))))
  [(string acc) j])

(defn -scan-number-token
  "i points at the first byte of a number; returns [lexeme next]."
  [s i]
  (def n (length s))
  (var j i)
  (defn truncated [] (-syntax n "truncated number" s i))
  (defn malformed [] (-syntax i "malformed number" s i))
  (when (and (< j n) (= 45 (get s j))) (++ j))
  (when (>= j n) (truncated))
  (def c (get s j))
  (cond
    (= c 48) (++ j)
    (and (>= c 49) (<= c 57))
    (do (++ j) (while (and (< j n) (-digit? (get s j))) (++ j)))
    (malformed))
  (when (and (< j n) (= 46 (get s j)))
    (++ j)
    (def start j)
    (while (and (< j n) (-digit? (get s j))) (++ j))
    (when (= start j)
      (if (>= j n) (truncated) (malformed))))
  (when (and (< j n) (or (= 101 (get s j)) (= 69 (get s j))))
    (++ j)
    (when (and (< j n) (or (= 43 (get s j)) (= 45 (get s j)))) (++ j))
    (def start j)
    (while (and (< j n) (-digit? (get s j))) (++ j))
    (when (= start j)
      (if (>= j n) (truncated) (malformed))))
  [(string/slice s i j) j])

(defn -literal-token [s i word kind]
  (def wl (length word))
  (def n (length s))
  (if (and (<= (+ i wl) n) (= word (string/slice s i (+ i wl))))
    [kind (+ i wl)]
    (-syntax i "invalid literal" s i)))

(defn -parse-document
  "The grammar scan. Returns [tree over] where over is [path offset] of the
  first node at or beyond the bound, or nil. Raises json-syntax on failure."
  [s]
  (def n (length s))
  (def stack @[])
  (def over @[])
  (defn top [] (get stack (dec (length stack))))
  (defn record [d p off]
    (when (and (empty? over) (>= d -BOUND)) (array/push over [p off])))
  (defn value-path []
    (if (empty? stack)
      ""
      (let [fr (top)]
        (if (= :object (get fr :type))
          (-member-path (get fr :path) (get fr :key) (get fr :ordinal))
          (-index-path (get fr :path) (length (get fr :items)))))))
  (defn build [fr]
    (if (= :object (get fr :type))
      (-mk-node :object (get fr :path) (get fr :offset)
                {:members (tuple ;(get fr :members))})
      (-mk-node :array (get fr :path) (get fr :offset)
                {:items (tuple ;(get fr :items))})))
  (defn truncated-refusal []
    (-refuse :json-syntax nil n
             (string (if (empty? stack) "truncated input"
                        (if (= :object (get (top) :type)) "truncated object"
                            "truncated array"))
                     ": " (-snippet s n))))
  (var i (-skip-ws s 0))
  (var state :value)
  (var current nil)
  (var root nil)
  (var done false)
  (defn parse-key []
    (def [k ni] (-parse-string-token s i))
    (def fr (top))
    (def ord (get (get fr :ord) k 0))
    (put (get fr :ord) k (+ ord 1))
    (put fr :key k)
    (put fr :key-offset i)
    (put fr :ordinal ord)
    (set i ni)
    (set state :colon))
  (while (not done)
    (def depth (length stack))
    (case state
      :value
      (do
        (set i (-skip-ws s i))
        (cond
          (>= i n)
          (if (and (empty? stack) (nil? root))
            (-refuse :json-syntax nil n "empty input: no JSON value")
            (truncated-refusal))
          (let [c (get s i)
                p (value-path)]
            (cond
              (= c 123)
              (do (record depth p i)
                  (array/push stack @{:type :object :path p :offset i
                                       :members @[] :ord @{}})
                  (++ i)
                  (set state :key-or-end))
              (= c 91)
              (do (record depth p i)
                  (array/push stack @{:type :array :path p :offset i :items @[]})
                  (++ i)
                  (set state :value-or-end))
              (= c 34)
              (let [[v ni] (-parse-string-token s i)]
                (record depth p i)
                (set current (-mk-node :string p i {:value v}))
                (set i ni)
                (set state :after-value))
              (or (= c 45) (-digit? c))
              (let [[lex ni] (-scan-number-token s i)]
                (record depth p i)
                (set current (-mk-node :number p i {:lexeme lex}))
                (set i ni)
                (set state :after-value))
              (= c 116)
              (let [[kind ni] (-literal-token s i "true" :true)]
                (record depth p i)
                (set current (-mk-node kind p i {}))
                (set i ni)
                (set state :after-value))
              (= c 102)
              (let [[kind ni] (-literal-token s i "false" :false)]
                (record depth p i)
                (set current (-mk-node kind p i {}))
                (set i ni)
                (set state :after-value))
              (= c 110)
              (let [[kind ni] (-literal-token s i "null" :null)]
                (record depth p i)
                (set current (-mk-node kind p i {}))
                (set i ni)
                (set state :after-value))
              (-syntax i "unexpected byte" s i)))))
      :value-or-end
      (do
        (set i (-skip-ws s i))
        (when (>= i n) (truncated-refusal))
        (if (= 93 (get s i))
          (do (def fr (top))
              (array/pop stack)
              (++ i)
              (set current (build fr))
              (set state :after-value))
          (set state :value)))
      :key-or-end
      (do
        (set i (-skip-ws s i))
        (when (>= i n) (truncated-refusal))
        (def c (get s i))
        (cond
          (= c 125)
          (do (def fr (top))
              (array/pop stack)
              (++ i)
              (set current (build fr))
              (set state :after-value))
          (= c 34) (parse-key)
          (-syntax i "unexpected byte" s i)))
      :key-only
      (do
        (set i (-skip-ws s i))
        (when (>= i n) (truncated-refusal))
        (if (= 34 (get s i))
          (parse-key)
          (-syntax i "unexpected byte" s i)))
      :colon
      (do
        (set i (-skip-ws s i))
        (when (>= i n) (truncated-refusal))
        (unless (= 58 (get s i)) (-syntax i "unexpected byte" s i))
        (++ i)
        (set state :value))
      :after-value
      (do
        (if (empty? stack)
          (do
            (set root current)
            (set i (-skip-ws s i))
            (unless (= i n) (-syntax i "trailing data" s i))
            (set done true))
          (let [fr (top)]
            (if (= :object (get fr :type))
              (do
                (array/push (get fr :members)
                            {:key (get fr :key)
                             :key-offset (get fr :key-offset)
                             :value current})
                (set i (-skip-ws s i))
                (when (>= i n) (truncated-refusal))
                (def c (get s i))
                (cond
                  (= c 44) (do (++ i) (set state :key-only))
                  (= c 125) (do (++ i)
                                (array/pop stack)
                                (set current (build fr))
                                (set state :after-value))
                  (-syntax i "unexpected byte" s i)))
              (do
                (array/push (get fr :items) current)
                (set i (-skip-ws s i))
                (when (>= i n) (truncated-refusal))
                (def c (get s i))
                (cond
                  (= c 44) (do (++ i) (set state :value))
                  (= c 93) (do (++ i)
                               (array/pop stack)
                               (set current (build fr))
                               (set state :after-value))
                  (-syntax i "unexpected byte" s i)))))))))
  [root (if (empty? over) nil (get over 0))])

(defn -walk-budget
  "Walk tree in document order, consult budget once per node before descent.
  Returns a value outcome or a stop outcome."
  [tree budget]
  (def stack @[tree])
  (var count 0)
  (var stop nil)
  (while (and (> (length stack) 0) (nil? stop))
    (def node (array/pop stack))
    (++ count)
    (if (= :continue (budget count node))
      (case (node-kind node)
        :object
        (let [ms (node-members node)]
          (var k (dec (length ms)))
          (while (>= k 0)
            (array/push stack (member-value (get ms k)))
            (-- k)))
        :array
        (let [xs (node-items node)]
          (var k (dec (length xs)))
          (while (>= k 0)
            (array/push stack (get xs k))
            (-- k)))
        nil)
      (set stop {:count count
                 :path (node-path node)
                 :offset (node-offset node)})))
  (if stop [:stop stop] [:value tree]))

(defn parse
  "Parse JSON bytes into a tree. Returns [:value tree] or [:stop {:count n
  :path p :offset o}]. Raises a refusal on invalid input. The optional
  budget callback is called once per value node in document order as
  (budget count node); it returns :continue to continue, anything else to
  stop."
  [input &opt budget]
  (unless (or (string? input) (buffer? input) (keyword? input) (symbol? input))
    (-refuse :invalid-argument nil nil
             (string "parse: expected bytes, got " (-describe-arg input))))
  (when (and (not (nil? budget)) (not (function? budget)))
    (-refuse :invalid-argument nil nil
             (string "parse: budget must be a function, got "
                     (-describe-arg budget))))
  (def s (string input))
  (def u8 (-utf8-invalid s))
  (def res (-parse-document s))
  (when (not (nil? u8))
    (-refuse :invalid-utf8 nil u8 (-utf8-bytes-at s u8)))
  (def over (get res 1))
  (when (not (nil? over))
    (-refuse :max-depth (get over 0) (get over 1)
             (string "node at path " (get over 0))))
  (def tree (get res 0))
  (if (function? budget)
    (-walk-budget tree budget)
    [:value tree]))

(defn -max-depth-refusal
  "Refuse max-depth at node. The path and offset are the node's own; the
  text follows the node's path, or its kind and position descriptor
  relative to the nearest provenance-carrying ancestor (or the root)."
  [node depth prov-path prov-depth]
  (def path (node-path node))
  (def off (node-offset node))
  (def text
    (cond
      (not (nil? off)) (string "node at path " (if (empty? path) "<root>" path))
      (not (nil? prov-path))
      (string "node " (string (node-kind node)) " at +" (- depth prov-depth)
              " from " prov-path)
      (string "node " (string (node-kind node)) " at +" depth " from the root")))
  (-refuse :max-depth path off text))

(defn -tree-conditions
  "Collect the first malformed-shape condition and the first over-bound node
  in tree order. A shape that bypassed the constructors is an
  invalid-argument condition, not a raw error or an emitted document: the
  walk records it and keeps validating the valid siblings. Path and offset
  are the node's construction-recorded provenance; a hand-built node reports
  the empty path and no offset."
  [tree]
  (def stack @[[tree 0 nil 0]])
  (var forged nil)
  (var depth nil)
  (defn note-forged [what node]
    (unless forged
      (def prov (and (struct? node) (not (nil? (node-offset node)))))
      (set forged {:path (if prov (node-path node) "")
                   :offset (if prov (node-offset node) nil)
                   :text what})))
  (while (> (length stack) 0)
    (def [node d anchor-path anchor-depth] (array/pop stack))
    (if (node? node)
      (do
        (when (and (nil? depth) (>= d -BOUND))
          (set depth [node d anchor-path anchor-depth]))
        (def ap (if (nil? (node-offset node)) anchor-path (node-path node)))
        (def ad (if (nil? (node-offset node)) anchor-depth d))
        (case (node-kind node)
          :object
          (do
            (def ms (node-members node))
            (if (tuple? ms)
              (do
                (def kids @[])
                (each m ms
                  (if (and (struct? m) (string? (member-key m))
                           (nil? (-utf8-invalid (member-key m)))
                           (node? (member-value m)))
                    (array/push kids (member-value m))
                    (note-forged "object member" m)))
                (var i (dec (length kids)))
                (while (>= i 0)
                  (array/push stack [(get kids i) (inc d) ap ad])
                  (-- i)))
              (note-forged "object members" node)))
          :array
          (do
            (def xs (node-items node))
            (if (tuple? xs)
              (do
                (var i (dec (length xs)))
                (while (>= i 0)
                  (array/push stack [(get xs i) (inc d) ap ad])
                  (-- i)))
              (note-forged "array items" node)))
          :string
          (do
            (def v (node-string node))
            (unless (and (string? v) (nil? (-utf8-invalid v)))
              (note-forged "string node" node)))
          :number
          (do
            (def lex (node-number node))
            (unless (and (string? lex) (-json-number? lex))
              (note-forged "number node" node)))
          nil))
      (note-forged "node" node)))
  {:forged forged :depth depth})

(defn -encode-tree*
  "Pre-order canonical emission. Refuses max-depth before emitting an
  over-bound node; prov-path/prov-depth are the nearest provenance anchor."
  [node depth out prov-path prov-depth]
  (when (>= depth -BOUND) (-max-depth-refusal node depth prov-path prov-depth))
  (def anchor-path (if (nil? (node-offset node)) prov-path (node-path node)))
  (def anchor-depth (if (nil? (node-offset node)) prov-depth depth))
  (case (node-kind node)
    :string (buffer/push-string out (-enc-string-body (node-string node)))
    :number (buffer/push-string out (node-number node))
    :true (buffer/push-string out "true")
    :false (buffer/push-string out "false")
    :null (buffer/push-string out "null")
    :array
    (do
      (buffer/push-byte out 91)
      (def xs (node-items node))
      (for i 0 (length xs)
        (when (pos? i) (buffer/push-byte out 44))
        (-encode-tree* (get xs i) (+ depth 1) out anchor-path anchor-depth))
      (buffer/push-byte out 93))
    :object
    (do
      (buffer/push-byte out 123)
      (def ms (node-members node))
      (for i 0 (length ms)
        (when (pos? i) (buffer/push-byte out 44))
        (def m (get ms i))
        (buffer/push-string out (-enc-string-body (member-key m)))
        (buffer/push-byte out 58)
        (-encode-tree* (member-value m) (+ depth 1) out anchor-path anchor-depth))
      (buffer/push-byte out 125))))

(defn encode-tree
  "Encode a tree to canonical JSON bytes: members in tree order, number
  lexemes verbatim, the minimal escape set, no insignificant whitespace.
  Collects every shape condition over the whole tree before the order
  selects, so a tree that bypassed the constructors is an invalid-argument
  refusal (rank 6 over max-depth's rank 9) and no bytes are returned."
  [tree]
  (unless (node? tree)
    (-refuse :invalid-argument nil nil
             (string "encode-tree: expected a tree, got " (-describe-arg tree))))
  (def cs (-tree-conditions tree))
  (def f (get cs :forged))
  (when (not (nil? f))
    (-refuse :invalid-argument (get f :path) (get f :offset)
             (string "encode-tree: malformed tree: " (get f :text))))
  (def dd (get cs :depth))
  (when (not (nil? dd))
    (let [[node d ap ad] dd] (-max-depth-refusal node d ap ad)))
  (def out @"")
  (-encode-tree* tree 0 out nil 0)
  (string out))

# -- value stage ------------------------------------------------------------
(defn -non-finite? [x]
  (or (not= x x) (not (< (math/abs x) math/inf))))

(defn -value-conditions
  "Collect the first value-stage condition per kind in tree order, and
  validate every node's shape. A hand-forged node's malformed shape is a
  collected condition, not a preempting raise: the walk records it and keeps
  collecting, and the first-rank condition selects the kind."
  [tree]
  (def stack @[[tree 0 nil 0]])
  (var range nil)
  (var dup nil)
  (var depth nil)
  (var forged nil)
  (defn note-forged [what node]
    (unless forged
      (def prov (and (struct? node) (not (nil? (node-offset node)))))
      (set forged {:path (if prov (node-path node) "")
                   :offset (if prov (node-offset node) nil)
                   :text what})))
  (while (> (length stack) 0)
    (def [node d anchor-path anchor-depth] (array/pop stack))
    (if (node? node)
      (do
        (def kind (node-kind node))
        (when (and (nil? depth) (>= d -BOUND))
          (set depth [node d anchor-path anchor-depth]))
        (def ap (if (nil? (node-offset node)) anchor-path (node-path node)))
        (def ad (if (nil? (node-offset node)) anchor-depth d))
        (cond
          (= kind :object)
          (do
            (def ms (node-members node))
            (if (tuple? ms)
              (do
                (def seen @{})
                (def kids @[])
                (each m ms
                  (if (and (struct? m) (string? (member-key m))
                           (node? (member-value m)))
                    (do
                      (def k (member-key m))
                      (def off (get m :key-offset))
                      (def seen-off (get seen k))
                      # a hand-built member's key offset is nil; nil would
                      # erase the table entry, so an absent offset is stored
                      # as the :none sentinel
                      (if (nil? seen-off)
                        (put seen k (if (nil? off) :none off))
                        (when (nil? dup)
                          (def v (member-value m))
                          (def prov (not (nil? (node-offset v))))
                          (set dup {:path (if prov (node-path v) "")
                                    :offset (if prov off nil)
                                    :first (if prov (if (= seen-off :none) nil seen-off) nil)
                                    :text k})))
                      (array/push kids (member-value m)))
                    (note-forged "object member" m)))
                (var i (dec (length kids)))
                (while (>= i 0)
                  (array/push stack [(get kids i) (inc d) ap ad])
                  (-- i)))
              (note-forged "object members" node)))
          (= kind :array)
          (do
            (def xs (node-items node))
            (if (tuple? xs)
              (do
                (var i (dec (length xs)))
                (while (>= i 0)
                  (array/push stack [(get xs i) (inc d) ap ad])
                  (-- i)))
              (note-forged "array items" node)))
          (= kind :string)
          (do
            (def v (node-string node))
            (unless (and (string? v) (nil? (-utf8-invalid v)))
              (note-forged "string node" node)))
          (= kind :number)
          (do
            (def lex (node-number node))
            (if (and (string? lex) (-json-number? lex))
              (do
                (def val (scan-number lex))
                (when (and (nil? range) (or (nil? val) (-non-finite? val)))
                  (set range {:path (node-path node) :offset (node-offset node)
                              :text lex})))
              (note-forged "number node" node)))
          nil))
      (note-forged "node" node)))
  {:range range :dup dup :depth depth :forged forged})

(defn -node->value [node]
  (case (node-kind node)
    :object
    (do
      (def t @{})
      (each m (node-members node) (put t (member-key m) (-node->value (member-value m))))
      t)
    :array
    (do
      (def a @[])
      (each item (node-items node) (array/push a (-node->value item)))
      a)
    :string (node-string node)
    :number (scan-number (node-number node))
    :true true
    :false false
    :null :null))

(defn -decode-tree [tree]
  (def cs (-value-conditions tree))
  (def r (get cs :range))
  (def f (get cs :forged))
  (def dp (get cs :dup))
  (def dd (get cs :depth))
  (cond
    (not (nil? r))
    (-refuse :number-out-of-range (get r :path) (get r :offset) (get r :text))
    (not (nil? f))
    (-refuse :invalid-argument (get f :path) (get f :offset)
             (string "decode: malformed tree: " (get f :text)))
    (not (nil? dp))
    (-refuse :duplicate-member (get dp :path) (get dp :offset) (get dp :text)
             (get dp :first))
    (not (nil? dd))
    (let [[node d ap ad] dd] (-max-depth-refusal node d ap ad))
    (-node->value tree)))

(defn decode
  "Decode a tree, or bytes (which run the parse stage first), into Janet
  values: object to table, array to array, string to string, true/false to
  boolean, null to :null, numbers to doubles. Raises a refusal."
  [input]
  (cond
    (or (string? input) (buffer? input) (keyword? input) (symbol? input))
    (do (def out (parse input))
        (-decode-tree (get out 1)))
    (node? input) (-decode-tree input)
    (-refuse :invalid-argument nil nil
             (string "decode: expected bytes or a tree, got "
                     (-describe-arg input)))))

(defn -number-ok? [x s]
  (def back (scan-number s))
  (and (number? back) (not (-non-finite? back)) (= back x)))

(defn -enc-float-loop [x]
  (var out nil)
  (loop [prec :range [1 18] :until out]
    (def s (string/format (string "%." prec "g") x))
    (when (-number-ok? x s) (set out s)))
  (or out (string/format "%.17g" x)))

(defn -enc-float-body [x]
  (if (< (math/abs x) 1e-309)
    (-enc-float-loop x)
    (let [s15 (string/format "%.15g" x)]
      (if (-number-ok? x s15)
        s15
        (let [s16 (string/format "%.16g" x)]
          (if (-number-ok? x s16)
            s16
            (string/format "%.17g" x)))))))

(defn -non-finite-text [x]
  (cond
    (not= x x) "nan"
    (= x math/inf) "inf"
    "-inf"))

(defn -encode-value
  "Canonical value encoding with cycle detection, path tracking and the
  total-order refusal selection. Iterative: a deep value never recurses."
  [v]
  (def out @"")
  (var emitting true)
  (defn emit [s] (when emitting (buffer/push-string out s)))
  (def conds @{:non-finite nil :cycle nil :invalid-key nil :max-depth nil
               :unencodable nil})
  (defn record [k m]
    (when (nil? (get conds k))
      (put conds k m)
      (set emitting false)))
  (def ancestors @[])
  (def stack @[[:value v "" 0]])
  (defn push-value [x p d] (array/push stack [:value x p d]))
  (while (> (length stack) 0)
    (def item (array/pop stack))
    (case (get item 0)
      :raw (emit (get item 1))
      :leave (array/pop ancestors)
      :value
      (let [x (get item 1)
            path (get item 2)
            depth (get item 3)]
        (when (>= depth -BOUND)
          (record :max-depth
                  {:path path :offset nil
                   :text (string "node at path "
                                 (if (empty? path) "<root>" path))}))
        (cond
          (or (table? x) (struct? x))
          (if (and (table? x) (not (nil? (index-of x ancestors))))
            (record :cycle {:path path
                            :text (string "cycle closes at " (type x))})
            (do
              (when (table? x)
                (array/push stack [:leave])
                (array/push ancestors x))
              (def ks (keys x))
              (def valid @[])
              (var bad nil)
              (each k ks
                (if (or (string? k) (keyword? k))
                  (array/push valid k)
                  (when (nil? bad) (set bad k))))
              (when (not (nil? bad))
                (record :invalid-key {:path path :text (-describe-arg bad)}))
              (def sorted (sort valid))
              (def counts @{})
              (array/push stack [:raw "}"])
              (var i (dec (length sorted)))
              (while (>= i 0)
                (def k (get sorted i))
                (def name (if (keyword? k) (string k) k))
                (def ord (get counts name 0))
                (put counts name (inc ord))
                (def mpath (string path "/" (-path-escape name) "@" ord))
                (when (not (nil? (-utf8-invalid name)))
                  (record :unencodable
                          {:path mpath
                           :text (string (type k) " name with invalid UTF-8")}))
                (push-value (get x k) mpath (inc depth))
                (array/push stack [:raw ":"])
                (array/push stack [:raw (-enc-string-body name)])
                (when (> i 0) (array/push stack [:raw ","]))
                (-- i))
              (array/push stack [:raw "{"])))
          (or (array? x) (tuple? x))
          (if (and (array? x) (not (nil? (index-of x ancestors))))
            (record :cycle {:path path
                            :text (string "cycle closes at " (type x))})
            (do
              (when (array? x)
                (array/push stack [:leave])
                (array/push ancestors x))
              (array/push stack [:raw "]"])
              (var i (dec (length x)))
              (while (>= i 0)
                (push-value (get x i) (string path "/" i) (inc depth))
                (when (> i 0) (array/push stack [:raw ","]))
                (-- i))
              (array/push stack [:raw "["])))
          (number? x)
          (if (-non-finite? x)
            (record :non-finite {:path path :text (-non-finite-text x)})
            (emit (-enc-float-body x)))
          (or (string? x) (buffer? x))
          (do
            (def s (string x))
            (if (nil? (-utf8-invalid s))
              (emit (-enc-string-body s))
              (record :unencodable
                      {:path path
                       :text (string (type x) " with invalid UTF-8")})))
          (boolean? x) (emit (if x "true" "false"))
          (nil? x) (emit "null")
          (keyword? x)
          (if (= x :null)
            (emit "null")
            (do
              (def name (string x))
              (if (nil? (-utf8-invalid name))
                (emit (-enc-string-body name))
                (record :unencodable
                        {:path path
                         :text "keyword name with invalid UTF-8"}))))
          (record :unencodable {:path path :text (string (type x))})))))
  (def order [:non-finite :cycle :invalid-key :max-depth :unencodable])
  (var hit nil)
  (each k order
    (when (and (nil? hit) (not (nil? (get conds k)))) (set hit k)))
  (if (nil? hit)
    (string out)
    (let [c (get conds hit)
          kind (case hit
                 :non-finite :non-finite-number
                 :unencodable :unencodable-type
                 hit)]
      (-refuse kind (get c :path) nil (get c :text)))))

(defn encode
  "Encode a Janet value as canonical JSON text: object keys sorted by raw
  key value, shortest round-tripping number text, the minimal escape set,
  cycles and non-finite values refused. nil and :null both encode as null."
  [v]
  (-encode-value v))
