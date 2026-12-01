#lang racket/base
;; ponteggio, passo 1: la issue d'esempio si compone, e ogni invariante rotta la rifiuta.

(require rackunit racket/file racket/string racket/runtime-path
         bottega/check (only-in prospettiva/dialect languages))

(define-runtime-path root "..")
(define model (build-path root "ponteggio" "issue.rkt"))

(define (check-source src)
  (with-handlers ([exn:fail? exn-message])
    (parameterize ([current-languages languages])
      (check-string (cadr (regexp-match #px"^#lang prospettiva\n(.*)$" src))))
    #f))

(check-false (check-source (file->string model)))

(define (rejects-change from to expected)
  (define src (string-replace (file->string model) from to #:all? #f))
  (check-true (string-contains? src to))
  (define msg (check-source src))
  (check-true (and msg (string-contains? msg expected) #t) (format "~a → ~a: expected «~a», got ~s" from to expected msg)))

;; web montato due volte: lo stesso percorso
(rejects-change "(repo \"web\" \"main\" read-only web)" "(repo \"api\" \"main\" read-only web)" "paths-ok")
;; due servizi sulla stessa porta, da due repo diversi
(rejects-change "(service \"vite\" 5173)" "(service \"vite\" 5432)" "ports-ok")
;; la issue chiede go 1.27, ma web si legge soltanto e resta a 1.24: ⊥, erano due issue
(rejects-change "(list (tool \"go\" (list 1 24)))))" "(list (tool \"go\" (list 1 27)))))" "lands")
;; il lavoro a metà: api passa a 1.23, sotto l'atterraggio, e la issue non si chiude
(rejects-change "(list (tool \"go\" (list 1 24)) (tool \"golangci-lint\"" "(list (tool \"go\" (list 1 23)) (tool \"golangci-lint\"" "closes")
