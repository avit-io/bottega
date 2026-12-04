#lang bottega
; Il mondo «consegna», una prova (MONDI.md §7): si dice che cosa va consegnato e da che cosa
; dipende, e l'ordine non si scrive. Le foglie sono processi: il che cosa riguarda solo l'ordine.
(require bottega/lib/text bottega/lib/plan banco/lib/proc banco/lib/cmd bottega/lib/order)

; ciò che vede chi descrive (M6): bersagli, bisogni, e di che cosa parlare in un teorema. then e run no
(export Target target Delivery delivery deliver Command command Precedes program?)

; --- 1. il linguaggio delle descrizioni ---
(record Target
  (name String)
  (does Proc)                  ; che cosa lo produce: una descrizione di processo
  (needs (List String)))       ; da che cosa dipende, per nome

; una descrizione ben fatta: ogni bersaglio trova posto (bottega/lib/order)
(record Delivery
  (targets (List Target))
  (placed (Placed Target.name Target.needs targets)))

; --- 2. il realizzatore: totale, l'ordine dai bisogni ---
(claim steps (→ (List Target) (Cmd ⊤)))
(define (steps ts)
  (match ts
    (nil         skip)
    ((:: t more) (then (run (Target.does t)) (steps more)))))

(claim deliver (→ Delivery (Cmd ⊤)))
(define (deliver d) (steps (in-order Target.name Target.needs (Delivery.targets d))))
