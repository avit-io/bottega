#lang bottega
; Chiedere e volere, una volta per tutti i mondi (MONDI.md §6, PRINCIPLES.md M3). Un mondo è un
; valore: come si osserva se una descrizione vale già, e come la si ottiene. Le richieste restano
; righe tipate di Req: un teorema le vede attraverso want (luogo.rkt, in fondo).
(require bottega/lib/plan)

(record (World D) : (Type 1)
  (holds? (→ D (Cmd Bool)))          ; la riflessione: vale già? Non tocca niente
  (make   (→ D (Cmd ⊤))))            ; il mezzo, usato solo se non vale

(claim reach (∀ ((D Type)) (→ (World D) (List D) (Cmd ⊤))))        ; fa solo ciò che manca
(define (reach w ds)
  (match ds
    (nil         skip)
    ((:: d more) (then (branch (World.holds? w d) skip (World.make w d)) (reach w more)))))

; ponytail: non dice quale descrizione non vale; un campo (→ D String) nel mondo quando serve.
(claim settled (∀ ((D Type)) (→ (World D) (List D) (Cmd ⊤))))      ; riosserva: «finito» è ciò che si è visto
(define (settled w ds)
  (match ds
    (nil         skip)
    ((:: d more) (then (branch (World.holds? w d) skip (fail "want: fatto, ma non vale")) (settled w more)))))

; volere: ciò che manca, poi si riosserva tutto, alla fine
(claim want (∀ ((D Type)) (→ (World D) (List D) (Cmd ⊤))))
(define (want w ds) (then (reach w ds) (settled w ds)))

; chiedere: che cosa manca. Non tocca niente
(claim missing-of (∀ ((D Type)) (→ (World D) (List D) (Cmd (List D)))))
(define (missing-of w ds)
  (match ds
    (nil         (ret (list)))
    ((:: d more) (bind (World.holds? w d) (λ (ok) (fmap (λ (r) (if ok r (:: d r))) (missing-of w more)))))))
