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

;; una issue composta da due repo veri (directory con il loro ponteggio.rkt): l'atterraggio è il
;; go maggiore, la issue è aperta; portato a a 1.24 si chiude
(require ponteggio/compose racket/list)
(let* ([dir (make-temporary-directory)]
       [repo (λ (name tools)
               (make-directory* (build-path dir name))
               (display-to-file (format "#lang prospettiva\n(require ponteggio/lib)\n(claim needs Environment)\n(define needs (environment (list ~a) (list) (list) auto))\n" tools)
                                (build-path dir name "ponteggio.rkt") #:exists 'truncate))]
       [names (λ (landing) (for/list ([t landing]) (list (hash-ref t 'name) (hash-ref t 'version))))])
  (repo "a" "(tool \"go\" (list 1 22))")
  (repo "b" "(tool \"go\" (list 1 24)) (tool \"nodejs\" (list 22))")
  (display-to-file (format "#lang prospettiva\n(require ponteggio/lib)\n(claim wants Request)\n(define wants (request (list (checkout \"a\" ~s \"main\" read-write) (checkout \"b\" ~s \"main\" read-only)) (list)))\n"
                           (path->string (build-path dir "a")) (path->string (build-path dir "b")))
                   (build-path dir "issue.rkt"))
  (define-values (landing converged?) (compose-issue dir))
  (check-equal? (sort (names landing) string<? #:key car) '(("go" (1 24)) ("nodejs" (22))))
  (check-false converged?)
  (check-true (string-contains? (file->string (build-path dir "flake.nix")) "file = ./term.rkt;"))
  (repo "a" "(tool \"go\" (list 1 24))")
  (define-values (_ closed?) (compose-issue dir))
  (check-true closed?)
  ;; b si legge soltanto: se la issue chiede go 1.27, non si apre
  (display-to-file (string-replace (file->string (build-path dir "issue.rkt")) "(list)))" "(list (tool \"go\" (list 1 27)))))")
                   (build-path dir "issue.rkt") #:exists 'truncate)
  (check-exn #rx"lands" (λ () (compose-issue dir)))
  (delete-directory/files dir))

;; gli errori del mondo hanno un nome: un repo senza ponteggio.rkt, una directory che non c'è
(let ([dir (make-temporary-directory)])
  (make-directory* (build-path dir "vuoto"))
  (display-to-file (format "#lang prospettiva\n(require ponteggio/lib)\n(claim wants Request)\n(define wants (request (list (checkout \"vuoto\" ~s \"main\" read-write) (checkout \"altrove\" \"/non/esiste\" \"main\" read-only)) (list)))\n"
                           (path->string (build-path dir "vuoto")))
                   (build-path dir "issue.rkt"))
  (check-exn #rx"vuoto: .* non ha ponteggio.rkt" (λ () (compose-issue dir)))
  (make-directory* (build-path dir "nessuno"))
  (check-exn #rx"non ha issue.rkt" (λ () (compose-issue (build-path dir "nessuno"))))
  (delete-directory/files dir))
