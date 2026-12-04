#lang bottega
; Il mondo «consegna», una prova (MONDI.md §7): si dice che cosa va consegnato e da che cosa
; dipende, e l'ordine non si scrive. È la metà di disegno che oggi si scrive come pipeline.
(require bottega/lib/text bottega/lib/plan banco/lib/proc banco/lib/cmd)

; ciò che vede chi descrive (M6): bersagli, bisogni, e di che cosa parlare in un teorema. then e run no
(export Target target Delivery delivery deliver Command command Precedes program?)

; --- 1. il linguaggio delle descrizioni: qui il «come» non si può dire ---
(record Target
  (name String)
  (does Proc)                  ; che cosa lo produce: una descrizione di processo
  (needs (List String)))       ; da che cosa dipende, per nome

; --- 2. il realizzatore: totale, ricava l'ordine dalle dipendenze ---
(claim member? (→ String (List String) Bool))
(define (member? x xs) (any? (same? x) xs))

(claim ready? (→ (List String) Target Bool))     ; non ancora fatto, e ogni suo bisogno sì
(define (ready? done t)
  (and (not (member? (Target.name t) done))
       (all (λ (n) (member? n done)) (Target.needs t))))

(claim order (→ Nat (List String) (List Target) (List Target)))   ; a giri: chi è pronto ora
(define (order fuel done ts)
  (match fuel
    (zero     nil)
    ((add1 k) (++ (filter (ready? done) ts)
                  (order k (++ done (map Target.name (filter (ready? done) ts))) ts)))))

(claim steps (→ (List Target) (Cmd ⊤)))
(define (steps ts)
  (match ts
    (nil         skip)
    ((:: t more) (then (run (Target.does t)) (steps more)))))

(claim realize (→ (List Target) (Cmd ⊤)))
(define (realize ts) (steps (order (length ts) (list) ts)))

; --- 3. una descrizione ben fatta: ogni cosa trova posto (niente cicli, niente bisogni ignoti) ---
(claim Placed (→ (List Target) Type))
(define (Placed ts) (So (nat=? (length (order (length ts) (list) ts)) (length ts))))

(record Delivery
  (targets (List Target))
  (placed (Placed targets)))

(claim deliver (→ Delivery (Cmd ⊤)))
(define (deliver d) (realize (Delivery.targets d)))
