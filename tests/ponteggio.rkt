#lang racket/base
;; ponteggio: il modello (l'esempio in issue.rkt, e ogni invariante rotta che lo rifiuta), la
;; superficie di #lang ponteggio, il luogo di bottega come JSON, e la composizione di una issue
;; con i suoi messaggi d'errore.

(require rackunit racket/file racket/string racket/list racket/runtime-path
         bottega/check (only-in prospettiva/dialect languages)
         ponteggio/read ponteggio/compose)

(define-runtime-path root "..")
(define model (build-path root "ponteggio" "issue.rkt"))

;; --- il modello ---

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
(rejects-change "(input \"web\" \"~/src/web\"" "(input \"api\" \"~/src/web\"" "paths-ok")
;; due servizi sulla stessa porta, da due luoghi diversi
(rejects-change "(service \"vite\" 5173)" "(service \"vite\" 5432)" "ports-ok")
;; la issue chiede go 1.27, ma web si legge soltanto e resta a 1.24: ⊥, erano due issue
(rejects-change "read-only))\n         (list (tool \"go\" \"1.24\"))" "read-only))\n         (list (tool \"go\" \"1.27\"))" "lands")
;; due servizi dello stesso luogo sulla stessa porta: il luogo stesso non si costruisce
(rejects-change "(list (service \"postgres\" 5432))" "(list (service \"postgres\" 5432) (service \"admin\" 5432))" "auto")
;; il lavoro a metà: api passa a 1.23, sotto l'atterraggio, e la issue non si chiude
(rejects-change "(list (tool \"go\" \"1.24\") (tool \"golangci-lint\"" "(list (tool \"go\" \"1.23\") (tool \"golangci-lint\"" "closes")
;; una versione che non è una versione
(rejects-change "(tool \"node\" \"22\")" "(tool \"node\" \"22.x\")" "is not a valid Version")

;; --- la superficie, e il luogo di bottega come dato ---

(define (place-file dir name src)
  (make-directory* (build-path dir name))
  (display-to-file (string-append "#lang ponteggio\n" src) (build-path dir name "ponteggio.rkt") #:exists 'truncate)
  (build-path dir name "ponteggio.rkt"))

(define (error-of thunk) (with-handlers ([exn:fail? exn-message]) (thunk) #f))

(check-equal? (read-place (simplify-path (build-path root "ponteggio.rkt")))
              (hasheq 'inputs '()
                      'tools (list (hasheq 'name "racket" 'version "9.1") (hasheq 'name "dagger" 'version "1.0.0"))
                      'services '()
                      'secrets '()))

(let ([dir (make-temporary-directory)])
  (define (says src expected)
    (define msg (error-of (λ () (read-place (place-file dir "x" src)))))
    (check-true (and msg (string-contains? msg expected) #t) (format "~s: expected «~a», got ~s" src expected msg)))
  (check-equal? (hash-ref (read-place (place-file dir "x" "(tools (agda) (go \"1.24\"))\n(secrets DB_PASSWORD)\n")) 'tools)
                (list (hasheq 'name "agda" 'version "") (hasheq 'name "go" 'version "1.24")))
  (says "(tools (go \"1.x\"))" "«1.x» is not a valid Version")
  (says "(tools (go 1.24))" "the version of go is a string")
  (says "(services (postgres 5432) (admin 5432))" "postgres and admin are both on port 5432")
  (says "(tool (go \"1.24\"))" "is not one of them")
  (says "(tools (go \"1.24\"))\n(tools (node \"22\"))" "tools appears twice")
  (says "(uses (x \"~/x\" main writable))" "x is write or read")
  (delete-directory/files dir))

;; --- una issue: due repo con il loro ponteggio.rkt, e la issue che li usa ---

(let ([dir (make-temporary-directory)])
  (define (repo name src) (place-file dir name src))
  (define (issue src) (place-file dir "issue" src))
  (define (names landing) (sort (for/list ([t landing]) (list (hash-ref t 'name) (hash-ref t 'version))) string<? #:key car))
  (define (uses a-access b-access)
    (format "(uses (a ~s main ~a) (b ~s main ~a))\n" (path->string (build-path dir "a")) a-access (path->string (build-path dir "b")) b-access))
  (repo "a" "(tools (go \"1.22\"))\n(services (postgres 5432))\n")
  (repo "b" "(tools (go \"1.24\") (nodejs \"22\"))\n")
  (issue (uses "write" "read"))
  (define-values (landing converged?) (compose-issue (build-path dir "issue")))
  (check-equal? (names landing) '(("go" "1.24") ("nodejs" "22")))
  (check-false converged?)
  (define flake (file->string (build-path dir "issue" "flake.nix")))
  (check-true (string-contains? flake "projection.lib.ponteggio {"))
  (check-true (string-contains? flake "github:avit-io/bottega"))
  ;; il lavoro fatto: a passa a 1.24, e la issue si chiude
  (repo "a" "(tools (go \"1.24\"))\n(services (postgres 5432))\n")
  (define-values (_ closed?) (compose-issue (build-path dir "issue")))
  (check-true closed?)
  ;; la proiezione scelta nella issue
  (issue (string-append (uses "write" "read") "(projection \"git+file:///altrove\" \"lib.shell\")\n"))
  (compose-issue (build-path dir "issue"))
  (check-true (string-contains? (file->string (build-path dir "issue" "flake.nix")) "projection.lib.shell {"))
  ;; b si legge soltanto: se la issue chiede go 1.27, non si apre, e il messaggio dice perché
  (issue (string-append (uses "write" "read") "(tools (go \"1.27\"))\n"))
  (check-regexp-match #rx"b si legge soltanto e dichiara go 1.24, ma l'atterraggio è 1.27"
                      (error-of (λ () (compose-issue (build-path dir "issue")))))
  ;; due repo sulla stessa porta
  (repo "b" "(tools (go \"1.24\"))\n(services (pg 5432))\n")
  (issue (uses "write" "write"))
  (check-regexp-match #rx"porta 5432: postgres \\(a\\), pg \\(b\\)" (error-of (λ () (compose-issue (build-path dir "issue")))))
  ;; un repo che usa un altro repo
  (repo "b" (uses "write" "write"))
  (check-regexp-match #rx"b: solo una issue ha ingressi" (error-of (λ () (compose-issue (build-path dir "issue")))))
  ;; un repo senza ponteggio.rkt, una issue senza ingressi, una directory senza issue
  (delete-file (build-path dir "b" "ponteggio.rkt"))
  (check-regexp-match #rx"b: .* non ha ponteggio.rkt" (error-of (λ () (compose-issue (build-path dir "issue")))))
  (issue "(tools (go \"1.24\"))\n")
  (check-regexp-match #rx"non ha ingressi" (error-of (λ () (compose-issue (build-path dir "issue")))))
  (make-directory* (build-path dir "vuota"))
  (check-regexp-match #rx"non ha ponteggio.rkt: la issue" (error-of (λ () (compose-issue (build-path dir "vuota")))))
  (delete-directory/files dir))
