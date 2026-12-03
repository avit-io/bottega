#lang bottega
; Che cosa serve per lavorare su bottega: un luogo senza ingressi (ponteggio/ARCHITECTURE.md §3).
; flake.nix ne fa la devShell; una issue che monta bottega legge i suoi vincoli da qui.

(require ponteggio/lib)

(claim the-place Place)
(define the-place
  (place (list)                                       ; ingressi
         (list (tool "racket" "9.1") (tool "dagger" "1.0.0"))
         (list)                                       ; servizi
         (list)                                       ; segreti
         nothing                                      ; la proiezione: quella di bottega
         auto))
