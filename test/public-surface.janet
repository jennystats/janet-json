# public-surface.janet - the public surface is exactly the 29
# documented names, and no undocumented export exists. Private top-level
# bindings carry a leading '-'; Janet module-internal keys carry a leading
# ':'. Run from the package root. Licence: AGPL-3.0.
(def PUBLIC
  ["parse" "encode-tree" "decode" "encode"
   "refusal?" "refusal-kind" "refusal-path" "refusal-offset"
   "refusal-offset-first" "refusal-text" "refusal-message"
   "node?" "node-kind" "node-path" "node-offset" "node-members"
   "node-items" "node-string" "node-number"
   "number-node" "string-node" "object-node" "array-node"
   "true-node" "false-node" "null-node"
   "member-key" "member-key-offset" "member-value"])

(def mod (require "./jennystats/json.janet"))

(var missing 0)
(each name PUBLIC
  (unless (function? (get (get mod (symbol name)) :value))
    (++ missing)
    (printf "FAIL public-surface: %s is absent" name)))
(assert (= 0 missing) (string "public-surface: " missing " documented names absent"))

(var extra 0)
(each k (sort (keys mod))
  (def name (string k))
  (unless (or (keyword? k)
              (string/has-prefix? "-" name)
              (not (nil? (index-of name PUBLIC))))
    (++ extra)
    (printf "FAIL public-surface: undocumented export %s" name)))
(assert (= 0 extra) (string "public-surface: " extra " undocumented exports"))

(assert (= 29 (length PUBLIC)) "public-surface: the documented set is 29 names")
(printf "public surface: %d names, %d private, %d module keys"
        (length PUBLIC)
        (length (filter |(string/has-prefix? "-" (string $)) (keys mod)))
        (length (keys mod)))
(print "END-MARKER-PUBLIC-SURFACE")
