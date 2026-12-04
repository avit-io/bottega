#lang bottega
; Asking and wanting, once for every world (PRINCIPLES.md M3). A world is a value: how to ask
; whether a description already holds, and how to make it hold. The requests stay typed lines of
; Req, so a theorem sees them through want.
(require bottega/lib/plan)

; What who describes sees (PRINCIPLES.md M6): asking and wanting. A world is made in a lib directory.
(export World want missing-of)

(record (World D) : (Type 1)
  (holds? (→ D (Cmd Bool)))          ; the reflection: does it hold already? It touches nothing
  (make   (→ D (Cmd ⊤))))            ; the means, used only if it does not

(claim make-missing (∀ ((D Type)) (→ (World D) (List D) (Cmd ⊤))))
(define (make-missing w ds)
  (match ds
    (nil         skip)
    ((:: d more) (then (branch (World.holds? w d) skip (World.make w d)) (make-missing w more)))))

; ponytail: it does not say which description does not hold; a field (→ D String) when needed.
(claim settled (∀ ((D Type)) (→ (World D) (List D) (Cmd ⊤))))      ; done is what was seen
(define (settled w ds)
  (match ds
    (nil         skip)
    ((:: d more) (then (branch (World.holds? w d) skip (fail "want: made, and it does not hold")) (settled w more)))))

; Wanting: what is missing is made, then everything is observed again, at the end.
(claim want (∀ ((D Type)) (→ (World D) (List D) (Cmd ⊤))))
(define (want w ds) (then (make-missing w ds) (settled w ds)))

; Asking: what is missing. It touches nothing.
(claim missing-of (∀ ((D Type)) (→ (World D) (List D) (Cmd (List D)))))
(define (missing-of w ds)
  (match ds
    (nil         (ret (list)))
    ((:: d more) (bind (World.holds? w d) (λ (ok) (fmap (λ (r) (if ok r (:: d r))) (missing-of w more)))))))
