#lang racket/base
;; #lang prospettiva: the example's projection, as YAML (tests/golden), and the models whose
;; invariants do not hold.

(require rackunit racket/file racket/string racket/runtime-path
         bottega/check prospettiva/render)

(define-runtime-path root "..")
(define model (build-path root "cookbook" "prospettiva" "service.rkt"))

(check-equal? (render-text model "qa") (file->string (build-path root "tests" "golden" "prospettiva-service-qa.yaml")))

;; The example with one change: the model must be rejected, with this message.
(define (rejects-change from to expected)
  (define src (string-replace (file->string model) from to #:all? #f))
  (check-true (string-contains? src to))
  (define msg (with-handlers ([exn:fail? exn-message])
                (let ()
                  (check-string (cadr (regexp-match #px"^#lang prospettiva\n(.*)$" src))))
                #f))
  (check-true (and msg (string-contains? msg expected) #t) (format "~a → ~a: expected «~a», got ~s" from to expected msg)))

;; a legacy cluster with the nonroot port: legacy-80 no longer holds
(rejects-change "(legacy 80)" "(legacy 8080)" "auto: the proposition reduces to ⊥")
;; qa moved to the new cluster: it no longer has prod's port
(rejects-change "(qa   (cluster \"eks-legacy\" legacy))" "(qa   (cluster \"eks-blue\" chart))" "expected (≡ 8080 80)")
;; a region that does not exist is a type error while typing
(rejects-change "\"eu-west-1\" (port-of" "\"eu-west-9\" (port-of" "is not a valid Region")

;; dev has no hostname: (nothing) leaves the key out; its probe is the other case, with a path
(let ([dev (render-text model "dev")])
  (check-false (string-contains? dev "hostname"))
  (check-true (string-contains? dev "probe:\n  path: \"/healthz\"\n  port: 8080\n")))

;; One rule both ways (PRINCIPLES.md B4): every environment, written as data and read back as
;; a Values by the same rule, is the same normal form; the proofs come back by auto.
(require json bottega/data bottega/core/state bottega/core/term bottega/core/eval
         (only-in bottega/core/elab infer empty-ctx zonked) bottega/core/surface)
(call-with-checked-file model
  (λ ()
    (define Values (evaluate '() (tglob (resolve 'Values))))
    (for ([k (global-info (lookup (resolve 'Env)))])
      (define written (reify 0 (apply-value (evaluate '() (tglob (resolve 'main))) (vglob k '()) 'e)))
      (define j (string->jsexpr (jsexpr->string (data->jsexpr (term->data written)))))
      (define e `(the Values ,(json->term Values j '())))
      (define-values (t _) (infer empty-ctx (parse-expr (datum->syntax #f e))))
      (check-equal? (reify 0 (evaluate '() (zonked 0 '() t))) written (format "~a, back and forth" k)))))
