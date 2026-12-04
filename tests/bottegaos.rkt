#lang racket/base
;; bottegaos: la macchina come termine. Il modello si costruisce; ogni prova rotta lo rifiuta.

(require rackunit racket/file racket/string racket/runtime-path bottega/check)

(define-runtime-path root "..")
(define model (build-path root "bottegaos" "machine.rkt"))

(define (check-source src)
  (with-handlers ([exn:fail? exn-message])
    (check-string (cadr (regexp-match #px"^#lang bottega\n(.*)$" src)))
    #f))

(check-false (check-source (file->string model)))

(define (rejects-change from to expected)
  (define src (string-replace (file->string model) from to #:all? #f))
  (check-true (string-contains? src to))
  (define msg (check-source src))
  (check-true (and msg (string-contains? msg expected) #t)
              (format "~a → ~a: expected «~a», got ~s" from to expected msg)))

;; due servizi sulla stessa porta
(rejects-change "8081" "8080" "no proof of (port≠ 8080 8080)")
;; due servizi con lo stesso nome: nel modulo NixOS sarebbero una chiave sola
(rejects-change "(service \"api\"" "(service \"eco\"" "no proof of (name≠ \"eco\" \"eco\")")
;; una porta che non è una porta
(rejects-change "8081" "70000" "is not a valid Port")

;; --- la proiezione: machine.json è la macchina di oggi (se no: racket bottegaos/project.rkt) ---

(require json bottegaos/project)
(check-equal? (call-with-input-file projected read-json) (machine-data)
              "machine.json non è aggiornato: racket bottegaos/project.rkt")

;; --- la riflessione: ciò che è dichiarato e non gira, su unità scritte a mano ---
;; (il vivo, systemctl --user, non c'è nella sandbox: si prova al prompt di banco)

(define (reflects units expected)
  (check-false
   (check-source
    (format "#lang bottega\n(require bottega/lib/text bottegaos/lib bottegaos/machine bottegaos/lib/reflect)
(claim seen (≡ (map Service.name (missing the-machine (list ~a))) (list ~a)))\n(define seen auto)\n"
            units expected))))

(reflects "" "\"eco\" \"api\"")
(reflects "(unit \"eco.service\" \"loaded\" \"active\" \"running\" \"\")" "\"api\"")
;; un servizio caduto non gira; un'unità d'altri non conta
(reflects "(unit \"eco.service\" \"loaded\" \"active\" \"running\" \"\") (unit \"api.service\" \"loaded\" \"failed\" \"failed\" \"\") (unit \"ssh-agent.service\" \"loaded\" \"active\" \"running\" \"\")" "\"api\"")
(reflects "(unit \"eco.service\" \"loaded\" \"active\" \"running\" \"\") (unit \"api.service\" \"loaded\" \"active\" \"running\" \"\")" "")
