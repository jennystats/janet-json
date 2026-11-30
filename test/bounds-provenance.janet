# bounds-provenance.janet - the shared depth bound, the hand-built over-bound
# tree at encode-tree and
# decode, and construction-recorded provenance. Run from the package root.
# Licence: AGPL-3.0.
(import ../jennystats/json)

(def BOUND 1024)
(defn caught [thunk]
  (var res nil)
  (try (thunk) ([e] (set res e)))
  res)

(defn tree-of [bytes] (get (json/parse bytes) 1))

(defn wrap
  "Wrap node in n single-item array nodes."
  [node n]
  (var t node)
  (for _ 0 n (set t (json/array-node (tuple t))))
  t)

# -- a hand-built over-bound tree refuses at encode-tree ------------
(def over (wrap (json/number-node "1") BOUND))
(def r (caught (fn [] (json/encode-tree over))))
(assert (json/refusal? r) "over-bound tree refuses")
(assert (= :max-depth (json/refusal-kind r)) "kind is max-depth")
(assert (= "" (json/refusal-path r)) "hand-built path is empty")
(assert (nil? (json/refusal-offset r)) "hand-built offset is nil")
(assert (not (empty? (json/refusal-text r))) "text is non-empty")
(assert (not (nil? (string/find "number" (json/refusal-text r))))
        "text names the node kind")
(assert (nil? (string/find "0x" (json/refusal-text r))) "no address in text")

# one level under the bound is accepted
(def under (wrap (json/number-node "1") (dec BOUND)))
(def under-out (json/encode-tree under))
(assert (not (nil? (string/find "1" under-out))) "below the bound is accepted")
(assert (string/has-prefix? "[[" under-out) "below the bound is accepted")
(assert (not (nil? (string/find "1" under-out))) "the deep value is emitted")
(assert (= (inc (* 2 (dec BOUND))) (length under-out))
        "every accepted array is emitted")

# -- a mixed composition reports the node's own provenance ----------
# A parsed subtree at depth 924, wrapped in 100 hand-built arrays: the
# over-bound node is inside the parsed subtree and carries its own path and
# offset.
(def parsed-doc (string (string/repeat "[" 924) "1" (string/repeat "]" 924)))
(def parsed (tree-of parsed-doc))
(def mixed (wrap parsed 100))
(def mix-r (caught (fn [] (json/encode-tree mixed))))
(assert (json/refusal? mix-r) "mixed over-bound tree refuses")
(assert (= :max-depth (json/refusal-kind mix-r)) "kind")
(assert (not (empty? (json/refusal-path mix-r))) "parsed node carries its path")
(assert (number? (json/refusal-offset mix-r)) "parsed node carries its offset")
(def deepest (do (var v parsed) (for _ 0 924 (set v (get (json/node-items v) 0))) v))
(assert (= (json/node-path deepest) (json/refusal-path mix-r))
        "refusal path is the refused node's own path")
(assert (= (json/node-offset deepest) (json/refusal-offset mix-r))
        "refusal offset is the refused node's own offset")
(assert (not (nil? (string/find (json/node-path deepest) (json/refusal-text mix-r))))
        "max-depth text follows the node's provenance")

# -- the same hand-built over-bound tree refuses at decode ----------
(def dr (caught (fn [] (json/decode over))))
(assert (json/refusal? dr) "over-bound tree refuses at decode")
(assert (= :max-depth (json/refusal-kind dr)) "kind is max-depth")
(assert (= "" (json/refusal-path dr)) "hand-built path is empty")
(assert (nil? (json/refusal-offset dr)) "hand-built offset is nil")
(assert (not (nil? (string/find "number" (json/refusal-text dr))))
        "text names the node kind")

# -- decode: the mixed composition reports the node's provenance ---------
(def dm (caught (fn [] (json/decode mixed))))
(assert (json/refusal? dm) "mixed over-bound tree refuses at decode")
(assert (= :max-depth (json/refusal-kind dm)) "decode kind")
(assert (= (json/node-path deepest) (json/refusal-path dm))
        "decode refusal path is the refused node's own path")
(assert (= (json/node-offset deepest) (json/refusal-offset dm))
        "decode refusal offset is the refused node's own offset")

# -- encode-tree: the bound never decides another kind ------------------
# encode-tree presents only max-depth and invalid-argument, so a valid tree
# over the bound is max-depth and a non-tree is invalid-argument.
(assert (= :invalid-argument (json/refusal-kind (caught (fn [] (json/encode-tree "x")))))
        "a non-tree at encode-tree is invalid-argument")

# -- the order over hand-built trees at the value stage ---------------------
# The first rank selects the kind: a duplicate member outranks the bound,
# and a number out of range outranks both.
(def ob-dup
  (json/object-node
    (tuple {:key "a" :key-offset nil :value (json/number-node "1")}
           {:key "a" :key-offset nil :value (json/number-node "2")})))
(var dup-deep ob-dup)
(for _ 0 1030 (set dup-deep (json/array-node (tuple dup-deep))))
(def odd (caught (fn [] (json/decode dup-deep))))
(assert (= :duplicate-member (json/refusal-kind odd))
        "duplicate-member beats max-depth at the value stage")
(assert (= "" (json/refusal-path odd)) "the built duplicate's empty path")
(def built-range
  (json/object-node
    (tuple {:key "a" :key-offset nil :value (json/number-node "1e400")}
           {:key "a" :key-offset nil :value (json/number-node "2")})))
(assert (= :number-out-of-range
           (json/refusal-kind (caught (fn [] (json/decode built-range)))))
        "number-out-of-range beats duplicate-member")
(var range-deep (json/number-node "1e400"))
(for _ 0 1030 (set range-deep (json/array-node (tuple range-deep))))
(assert (= :number-out-of-range
           (json/refusal-kind (caught (fn [] (json/decode range-deep)))))
        "number-out-of-range beats max-depth")

# -- the forged-tree gate at the value stage ---------------------------------
# The walk collects the malformed shape as a condition and defers the raise,
# so the first-rank condition selects the kind whatever the walk reaches
# first. A hand-built tree bypasses the constructors, so the
# malformed member is built directly as a struct.
(def forged-shape
  (struct :type :object :path "" :offset nil
          :members (tuple
                     {:key "a" :key-offset nil
                      :value (json/number-node "1e400")}
                     {:key "b" :key-offset nil :value 5})))
(def fr (caught (fn [] (json/decode forged-shape))))
(assert (= :number-out-of-range (json/refusal-kind fr))
        "number-out-of-range beats the forged condition")
(assert (= "" (json/refusal-path fr))
        "the range refusal names the hand-built node")
(assert (nil? (json/refusal-offset fr)) "no offset without provenance")
(assert (= "1e400" (json/refusal-text fr)) "the text is the lexeme")
(def forged-shape-first
  (struct :type :object :path "" :offset nil
          :members (tuple
                     {:key "a" :key-offset nil :value 5}
                     {:key "b" :key-offset nil
                      :value (json/number-node "1e400")})))
(def frf (caught (fn [] (json/decode forged-shape-first))))
(assert (= :number-out-of-range (json/refusal-kind frf))
        "the order is walk-order independent")

# -- encode-tree is total on trees that bypass the constructors -------------
# A malformed node is a collected invalid-argument condition at the tree
# entry point, and the order selects it over the shared bound.
(def forged-obj
  (struct :type :object :path "" :offset nil
          :members (tuple {:key "a" :key-offset nil :value 5})))
(def fe (caught (fn [] (json/encode-tree forged-obj))))
(assert (json/refusal? fe) "a forged object refuses at encode-tree")
(assert (= :invalid-argument (json/refusal-kind fe)) "kind")
(assert (= "" (json/refusal-path fe)) "hand-built path is empty")
(assert (nil? (json/refusal-offset fe)) "hand-built offset is nil")
(assert (not (empty? (json/refusal-text fe))) "text is non-empty")
(assert (nil? (string/find "0x" (json/refusal-text fe))) "no address in text")
(def fd (wrap forged-obj BOUND))
(assert (= :invalid-argument
           (json/refusal-kind (caught (fn [] (json/encode-tree fd)))))
        "invalid-argument outranks max-depth at encode-tree")

(print "END-MARKER-BOUNDS-PROVENANCE")
