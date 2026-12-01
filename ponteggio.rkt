#lang prospettiva
; Che cosa serve per lavorare su bottega. flake.nix ne fa la devShell (bottega.lib.ponteggio), e
; una issue che monta bottega la legge da qui: un repo da solo è una issue di un repo.

(require ponteggio/lib)

(claim needs Environment)
(define needs
  (environment (list (tool "racket" (list 9 1))
                     (tool "dagger" (list 1 0 0)))
               (list)
               (list)
               auto))
