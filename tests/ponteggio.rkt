#lang racket/base
;; ponteggio: la issue d'esempio si compone, e ogni invariante rotta la rifiuta; la dichiarazione
;; di bottega diventa il JSON da cui Nix fa la devShell.

(require rackunit racket/file racket/string racket/runtime-path json
         bottega/check prospettiva/render (only-in prospettiva/dialect languages))

(define-runtime-path root "..")
(define model (build-path root "ponteggio" "issue.rkt"))

;; un repo da solo: la sua dichiarazione, proiettata; la prova sulle porte non c'è più
(check-equal? (string->jsexpr (value-json (simplify-path (build-path root "ponteggio.rkt")) 'needs))
              (hasheq 'tools (list (hasheq 'name "racket" 'version '(9 1))
                                   (hasheq 'name "dagger" 'version '(1 0 0)))
                      'services '()
                      'secrets '()))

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
;; due servizi dello stesso repo sulla stessa porta: la dichiarazione stessa non si costruisce
(rejects-change "(list (service \"postgres\" 5432))\n               (list (secret \"DB_PASSWORD\")) auto))"
                "(list (service \"postgres\" 5432) (service \"admin\" 5432))\n               (list (secret \"DB_PASSWORD\")) auto))"
                "auto")
;; il lavoro a metà: api passa a 1.23, sotto l'atterraggio, e la issue non si chiude
(rejects-change "(list (tool \"go\" (list 1 24)) (tool \"golangci-lint\"" "(list (tool \"go\" (list 1 23)) (tool \"golangci-lint\"" "closes")
