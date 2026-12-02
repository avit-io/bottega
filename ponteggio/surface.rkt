#lang racket/base
;; The surface of #lang ponteggio: a place written as sections, rewritten into one bottega value.
;;
;;   (uses (bottega "~/personal/bottega" main write) (sito "~/src/sito" main read))
;;   (tools (racket "9.1") (dagger "1.0.0") (agda))        ; no version: any
;;   (services (postgres 5432))
;;   (secrets DB_PASSWORD (CLOUD_PROD confirm))            ; confirm: a yes from outside, each use
;;   (projection "github:avit-io/bottega" "lib.ponteggio") ; only for a place with inputs
;;
;; becomes
;;
;;   (require ponteggio/lib)
;;   (claim the-place Place)
;;   (define the-place (place (list (input …)) (list (tool "racket" "9.1") …) … nothing auto))
;;
;; Every section is optional and appears once. The kernel checks the value (versions, ports); the
;; surface only names, with a position, what it can see from the form alone.

(require racket/list racket/match bottega/core/state bottega/core/surface)
(provide ponteggio-surface (rename-out [ponteggio-surface surface]))

(define sections '(uses tools services secrets projection))

(define (fail stx fmt . args) (at (syntax-loc stx) (apply oops fmt args)))

(define (name-of stx what)                            ; a symbol or a string, as text
  (match (syntax-e stx)
    [(? symbol? s) (symbol->string s)]
    [(? string? s) s]
    [_ (fail stx "~a: expected a name, found ~s" what (syntax->datum stx))]))

(define (entries stx)                                 ; (section e …) → (e …)
  (cdr (syntax->list stx)))

(define (input-form e)
  (match (syntax->list e)
    [(list name path ref access)
     (unless (string? (syntax-e path)) (fail path "uses: the path of ~a is a string, like \"~~/src/x\"" (syntax->datum name)))
     `(input ,(name-of name "uses") ,(syntax-e path) ,(name-of ref "uses")
             ,(match (syntax-e access)
                ['write 'read-write]
                ['read 'read-only]
                [_ (fail access "uses: ~a is write or read, not ~s" (syntax->datum name) (syntax->datum access))]))]
    [_ (fail e "uses: an input is (name \"path\" ref write|read), like (bottega \"~~/personal/bottega\" main write)")]))

(define (tool-form e)
  (match (syntax->list e)
    [(list name) `(tool ,(name-of name "tools") "")]
    [(list name version)
     (unless (string? (syntax-e version))
       (fail version "tools: the version of ~a is a string, like \"1.24\"" (syntax->datum name)))
     `(tool ,(name-of name "tools") ,(syntax-e version))]
    [_ (fail e "tools: a tool is (name \"version\") or (name), like (go \"1.24\")")]))

(define (service-form e)
  (match (syntax->list e)
    [(list name port)
     (unless (exact-nonnegative-integer? (syntax-e port))
       (fail port "services: the port of ~a is a number, like 5432" (syntax->datum name)))
     `(service ,(name-of name "services") ,(syntax-e port))]
    [_ (fail e "services: a service is (name port), like (postgres 5432)")]))

(define (secret-form e)                          ; NAME, or (NAME confirm)
  (match (syntax->list e)
    [#f `(secret ,(name-of e "secrets") false)]
    [(list name flag) #:when (eq? (syntax-e flag) 'confirm) `(secret ,(name-of name "secrets") true)]
    [_ (fail e "secrets: a secret is NAME, or (NAME confirm), like (CLOUD_PROD confirm)")]))

(define (projection-form stx)
  (match (entries stx)
    [(list flake function) #:when (and (string? (syntax-e flake)) (string? (syntax-e function)))
     `(just (projection ,(syntax-e flake) ,(syntax-e function)))]
    [_ (fail stx "projection: (projection \"flake\" \"attribute\"), like (projection \"github:avit-io/bottega\" \"lib.ponteggio\")")]))

;; Two entries with the same name, or two services on the same port: said here, with both names.
(define (no-duplicates stx what key es)
  (for/fold ([seen '()]) ([e es])
    (define k (key e))
    (define prior (assoc k seen))
    (when prior (fail e "~a: ~a and ~a are both ~a" what (cdr prior) (syntax->datum (car (syntax->list e))) k))
    (cons (cons k (syntax->datum (car (syntax->list e)))) seen))
  (void))

(define (ponteggio-surface forms)
  (define found (make-hasheq))
  (for ([f forms])
    (define head (match (syntax->list f) [(cons h _) (syntax-e h)] [_ #f]))
    (unless (memq head sections)
      (fail f "ponteggio: a place is written with ~a; ~s is not one of them"
            (apply string-append (add-between (map symbol->string sections) ", ")) (syntax->datum f)))
    (when (hash-ref found head #f) (fail f "ponteggio: ~a appears twice" head))
    (hash-set! found head f))
  (define (section k) (let ([s (hash-ref found k #f)]) (if s (entries s) '())))
  (define here (if (pair? forms) (car forms) #f))
  (no-duplicates here "uses" (λ (e) (name-of (car (syntax->list e)) "uses")) (section 'uses))
  (no-duplicates here "tools" (λ (e) (name-of (car (syntax->list e)) "tools")) (section 'tools))
  (for-each service-form (section 'services))
  (no-duplicates here "services" (λ (e) (format "on port ~a" (syntax-e (cadr (syntax->list e))))) (section 'services))
  (define value
    `(place (list ,@(map input-form (section 'uses)))
            (list ,@(map tool-form (section 'tools)))
            (list ,@(map service-form (section 'services)))
            (list ,@(map secret-form (section 'secrets)))
            ,(let ([p (hash-ref found 'projection #f)]) (if p (projection-form p) 'nothing))
            auto))
  (define (stx d) (datum->syntax #f d (and here (vector (syntax-source here) (syntax-line here) (syntax-column here)
                                                       (syntax-position here) (syntax-span here)))))
  (list (stx '(require ponteggio/lib))
        (stx '(claim the-place Place))
        (stx `(define the-place ,value))))
