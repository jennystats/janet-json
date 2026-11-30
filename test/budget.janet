# budget.janet - the one-based document-order walk, the stop
# outcome's fields, the names-not-nodes count and stop/refusal exclusivity.
# Run from the package root. Licence: AGPL-3.0.
(import ../jennystats/json)

(defn caught [thunk]
  (var res nil)
  (try (thunk) ([e] (set res e)))
  res)

(defn tree-of [bytes]
  (get (json/parse bytes) 1))

(defn nth-node
  "The node visited count n (one-based, names excluded) in document order."
  [root n]
  (var found nil)
  (var count 0)
  (defn walk [node]
    (++ count)
    (when (= count n) (set found node))
    (case (json/node-kind node)
      :object (each m (json/node-members node) (walk (json/member-value m)))
      :array (each item (json/node-items node) (walk item))))
  (walk root)
  found)

(defn stop-at [bytes n]
  (json/parse bytes (fn [count node] (if (= count n) :stop :continue))))

# -- count, path and offset ------------------------------------------
(def input "[1,[2,3],4]")
(def root (tree-of input))
(def want (nth-node root 3))
(assert (= 3 (length (json/node-items root))) "fixture shape")
(def out (stop-at input 3))
(assert (= :stop (get out 0)) "the stop outcome is tagged")
(def info (get out 1))
(assert (= 3 (get info :count)) "count is the one-based walk position")
(assert (= (json/node-path want) (get info :path)) "stop carries the node's path")
(assert (= (json/node-offset want) (get info :offset)) "stop carries the node's offset")

# the root is count 1
(def out1 (stop-at "7" 1))
(assert (= :stop (get out1 0)) "root stop outcome")
(assert (= 1 (get (get out1 1) :count)) "root is count 1")
(assert (= (json/node-path (tree-of "7")) (get (get out1 1) :path)) "root path")

# -- object member names are not nodes -------------------------------
(def obj "{\"a\":1,\"b\":2}")
(def o2 (nth-node (tree-of obj) 2))
(def ob (stop-at obj 2))
(def oi (get ob 1))
(assert (= (json/node-path o2) (get oi :path)) "second node is the first member value")
(def o3 (nth-node (tree-of obj) 3))
(def ob3 (get (stop-at obj 3) 1))
(assert (= (json/node-path o3) (get ob3 :path)) "third node is the second member value")
(assert (= (json/node-offset o3) (get ob3 :offset)) "member name does not shift the walk")

# -- any non-:continue return stops ----------------------------------------
(def out-nil (json/parse "9" (fn [count node] nil)))
(assert (= :stop (get out-nil 0)) "nil stops the walk")

# -- no callback: no walk and no stop --------------------------------------
(def n1 (json/parse "1"))
(assert (= :value (get n1 0)) "no callback returns a value")
(assert (= 2 (length n1)) "the value outcome is [:value tree]")

# -- a refused document produces no stop -----------------------------
(def refused (caught (fn [] (json/parse "{\"a\"" (fn [count node] :stop)))))
(assert (json/refusal? refused) "a refused document raises the refusal")
(assert (= :json-syntax (json/refusal-kind refused)) "refusal kind")

# a stopped read carries no refusal
(def stopped (stop-at "[1,2,3]" 2))
(assert (= :stop (get stopped 0)) "stopped outcome")
(assert (struct? (get stopped 1)) "stop payload is a struct")
(assert (not (json/refusal? (get stopped 1))) "the stop payload is not a refusal")
(assert (= 3 (length (keys (get stopped 1)))) "the stop carries count, path and offset")

# -- the stop preempts a value-stage refusal ---------------------------------
# The walk precedes the value stage, so a stop on a duplicate document is a
# stop, never the refusal.
(def pre (json/parse "{\"a\":1,\"a\":2}"
                     (fn [count node] (if (= count 1) :stop :continue))))
(assert (= :stop (get pre 0)) "the stop wins over the value-stage refusal")
(assert (not (json/refusal? (get pre 1))) "the stopped read carries no refusal")

(print "END-MARKER-BUDGET")
