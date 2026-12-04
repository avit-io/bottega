#lang bottega
; Il mondo degli ambienti della ricetta 08: che cosa vuol dire «rilasciato in staging» e «staging
; risponde» lo sa questo file, una volta. Il deploy è un echo in un container, per non toccare niente.
(require bottega/lib/plan disegno/lib/dagger "rilascio.rkt")

(export deployed has-go-mod answering deploys?)

(claim toolbox Container)
(define toolbox (pipe (container) (from "busybox@sha256:bdf57e528e45e4433820e045b29b4597825a1c9e38353532d90a01445013f82e")))

(claim deployed (→ String Want))                 ; il rilascio si trova in questo ambiente
(define (deployed env) (applied toolbox (list "echo" "deploy" env)))

(claim has-go-mod (→ Dir Check))                 ; il sorgente è un modulo Go
(define (has-go-mod src) (passing (try-exec (pipe toolbox (with-dir /src src)) (list "test" "-f" "/src/go.mod"))))

(claim answering Check)                          ; l'ambiente di staging risponde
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
