#lang bottega
; The order from the needs (PRINCIPLES.md M1), for every world that describes things with a name
; and what they need: who describes writes the needs, never the order. Total: in rounds, whoever
; is ready now; as many rounds as there are things.
(require bottega/lib/text)

(claim member? (→ String (List String) Bool))
(define (member? x xs) (any? (same? x) xs))

(claim ready? (∀ ((A Type)) (→ (→ A String) (→ A (List String)) (List String) A Bool)))   ; not done yet, and each of its needs is
(define (ready? name needs done t)
  (and (not (member? (name t) done))
       (all (λ (n) (member? n done)) (needs t))))

(claim order (∀ ((A Type)) (→ (→ A String) (→ A (List String)) Nat (List String) (List A) (List A))))
(define (order name needs fuel done ts)
  (match fuel
    (zero     nil)
    ((add1 k) (++ (filter (ready? name needs done) ts)
                  (order name needs k (++ done (map name (filter (ready? name needs done) ts))) ts)))))

; Within a round, the order they are written in.
(claim in-order (∀ ((A Type)) (→ (→ A String) (→ A (List String)) (List A) (List A))))
(define (in-order name needs ts) (order name needs (length ts) (list) ts))

; A well-made description: everything finds its place (no cycle, no need nobody makes).
; ponytail: a description that is not placed reduces to ⊥, and does not say which thing.
(claim Placed (∀ ((A Type)) (→ (→ A String) (→ A (List String)) (List A) Type)))
(define (Placed name needs ts) (So (nat=? (length (in-order name needs ts)) (length ts))))
