#lang racket/base
;; prospettiva: the example's projection, as YAML (tests/golden), and the models whose
;; invariants do not hold.

(require rackunit racket/file racket/string racket/runtime-path
         bottega/check prospettiva/render)

(define-runtime-path root "..")
(define model (build-path root "cookbook" "prospettiva" "service.rkt"))

(check-equal? (render-text model "staging") (file->string (build-path root "tests" "golden" "prospettiva-service-staging.yaml")))

;; The example with one change: the model must be rejected, with this message.
(define (rejects-change from to expected)
  (define src (string-replace (file->string model) from to #:all? #f))
  (check-true (string-contains? src to))
  (define msg (with-handlers ([exn:fail? exn-message])
                (let ()
                  (check-string (cadr (regexp-match #px"^#lang bottega\n(.*)$" src))))
                #f))
  (check-true (and msg (string-contains? msg expected) #t) (format "~a → ~a: expected «~a», got ~s" from to expected msg)))

;; an old cluster with the high port: fixed-80 no longer holds
(rejects-change "(fixed 80)" "(fixed 8080)" "auto: the proposition reduces to ⊥")
;; staging moved to the new cluster: it no longer has prod's port
(rejects-change "(staging (cluster \"old\" fixed))" "(staging (cluster \"main\" current))" "expected (≡ 8080 80)")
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

;; --- a proof is not data: a field whose type is a proposition is left out, whatever its proof ---

(require racket/port)
(define (json-of src name)
  (define f (make-temporary-file "bottega-~a.rkt"))
  (with-output-to-file f #:exists 'truncate (λ () (display src)))
  (begin0 (with-handlers ([exn:fail? exn-message]) (value-json f name)) (delete-file f)))

(define props "#lang bottega
(require bottega/lib/text)
(data le : (→ Nat Nat Prop)
  (le-z : (Π ((n Nat)) (le 0 n)))
  (le-s : (Π ((a Nat) (b Nat)) (→ (le a b) (le (add1 a) (add1 b))))))
(record Range (lo Nat) (hi Nat) (ok (le lo hi)) (small (So (≤? hi 9))) (apart (¬ (≡ lo hi))))
(claim r Range)
(define r (range 1 2 auto auto auto))
; a field whose type is computed from another, and is data: it stays
(claim Payload (→ Bool Type))
(define (Payload b) (if b Nat String))
(record Tagged (number? Bool) (payload (Payload number?)))
(claim t Tagged)
(define t (tagged true 7))
(claim p (le 0 1))
(define p auto)
")
(check-equal? (json-of props 'r) "{\"hi\":2,\"lo\":1}")
(check-equal? (json-of props 't) "{\"number?\":true,\"payload\":7}")
(check-true (regexp-match? #rx"a proof is not data" (json-of props 'p)))
