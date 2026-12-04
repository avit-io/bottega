#lang bottega
; Gli ambienti della ricetta 08, un mondo scritto da chi usa disegno: sta in una cartella lib,
; quindi qui il come si può scrivere (PRINCIPLES.md M6). Che cosa vuol dire «rilasciato in
; staging» e «staging risponde» lo sa questo file, una volta. Il deploy è un echo in un container,
; per non toccare niente di vero.
(require bottega/lib/text bottega/lib/plan disegno/lib/dagger disegno/lib/release)

(export deployed answering deploys?)

(claim toolbox Container)
(define toolbox (pipe (container) (from "busybox@sha256:bdf57e528e45e4433820e045b29b4597825a1c9e38353532d90a01445013f82e")))

(claim deployed (→ String Want))                 ; il rilascio si trova in questo ambiente
(define (deployed env) (applied toolbox (list "echo" "deploy" env)))

(claim answering Check)                          ; l'ambiente di staging risponde, quando ci si arriva
(define answering (probing toolbox (list "true")))

; Per i teoremi: un evento che rilascia in questo ambiente.
(claim names? (→ String Arg Bool))
(define (names? env n)
  (match n
    ((arg-text s) (not (distinct? env s)))
    ((arg-path _) false)))

(claim deploys? (→ String Event Bool))
(define (deploys? env)
  (effect? (λ (n)
  (match n
    ((apply! _ args) (any? (names? env) args))
    (_               false)))))
