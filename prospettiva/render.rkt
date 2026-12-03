#lang racket/base
;; The projections of a model. main takes an environment, a constructor of an enumeration, and
;; gives that environment's configuration: every environment is a view of the same model, and the
;; theorems are the invariants of the projection. Here they are computed and written as YAML, for
;; Nix to build. A model's main submodule calls main-program (bottega/runner.rkt):
;;   racket model.rkt plan [ENV]    the YAML of ENV, or of every environment, on stdout
;;   racket model.rkt run DIR       DIR/<env>/values.yaml, for every environment
;;   racket model.rkt check         types and theorems only
;;
;; A value becomes data in one way only, from its normal form with the proofs erased:
;;   a record          a mapping, by field names, in order; a field that is nothing is left out
;;   (just x)          x
;;   an enumeration    its constructor's name
;;   other constructors  a mapping of their fields, untagged: the shape tells the cases apart
;;   a list            a sequence
;;   Nat, String, Bool themselves
;;   a refined literal (Port, Region, Arn, a path) its text
;; ponytail: proofs are erased when they are tt or refl (what auto gives); other proofs are refused.
;; Untagged: two constructors with the same fields give the same YAML; tag them when a chart needs it.

(require racket/match racket/list racket/string racket/file json
         bottega/check bottega/runner bottega/data bottega/core/state bottega/core/term bottega/core/eval bottega/core/print)
(provide main-program render-text value-json)

(define (main-program file)
  (run-main file #:usage "model.rkt check | plan [ENV] | run DIR"
    #:plan (match-lambda
             [(list name)
              (display (yaml (cdr (or (assoc name (environments))
                                      (oops "~a is not an environment: ~a" name (string-join (map car (environments)) ", "))))))]
             ['() (for ([e (environments)] [i (in-naturals)])
                    (when (> i 0) (newline))
                    (printf "# ~a\n~a" (car e) (yaml (cdr e))))]
             [_ (usage!)])
    #:run (match-lambda
            [(list dir)
             (for ([e (environments)])
               (define file (build-path dir (car e) "values.yaml"))
               (make-parent-directory* file)
               (call-with-output-file file #:exists 'truncate (λ (out) (write-string (yaml (cdr e)) out)))
               (printf "~a\n" file))]
            [_ (usage!)])))

;; One environment's YAML, for the tests.
(define (render-text file name)
  (let ()
    (call-with-checked-file file (λ () (yaml (cdr (assoc name (environments))))))))

;; One value of a model, by name, as JSON: the same normal form as the YAML, for Nix to read with
;; builtins.fromJSON (ponteggio: a repo's needs).
(define (value-json file name)
  (let ()
    (call-with-checked-file file
      (λ ()
        (define n (resolve name))
        (jsexpr->string (data->jsexpr (term->data (reify 0 (evaluate '() (tglob n))) (global-type (lookup n)))))))))

;; --- the environments: main applied to every constructor of its domain ---

(define (environments)                            ; → ((name . data) …), in the order of the constructors
  (define env
    (match (signature-of (resolve 'main))
      [(tpi _ 'e (tglob n) _) #:when (global-kind? n 'data) n]
      [#f (oops "main is missing: (claim main (Π ((e Env)) Config))")]
      [_ (oops "main takes an environment: (claim main (Π ((e Env)) Config)), Env a data")]))
  (for/list ([k (global-info (lookup env))])
    (unless (vglob? (force (global-type (lookup k))))
      (oops "~a: an environment is a constructor without arguments" k))
    (define v (apply-spine (evaluate '() (tglob (resolve 'main))) (list (cons (vglob k '()) 'e))))
    (cons (symbol->string (display-name k)) (term->data (reify 0 v)))))

;; --- data → YAML ---
;; Strings are always quoted, as JSON strings (valid YAML), so "2012-10-17" or "true" stay text.

(define (yaml d [indent 0])
  (define pad (make-string indent #\space))
  (match d
    [(mapping ps)
     (string-append* (for/list ([p ps])
                       (if (scalar? (cdr p))
                           (format "~a~a: ~a\n" pad (key (car p)) (scalar (cdr p)))
                           (format "~a~a:\n~a" pad (key (car p)) (yaml (cdr p) (+ indent 2))))))]
    [(? list?)
     (string-append* (for/list ([x d])
                       (if (scalar? x)
                           (format "~a- ~a\n" pad (scalar x))
                           ;; a nested block: its first line's indentation becomes the dash
                           (string-append pad "- " (substring (yaml x (+ indent 2)) (+ indent 2))))))]))

(define (scalar? d) (not (or (and (mapping? d) (pair? (mapping-pairs d))) (pair? d))))

(define (scalar d)
  (match d
    [(? string?) (jsexpr->string d)]
    [(? number?) (number->string d)]
    [#t "true"]
    [#f "false"]
    ['() "[]"]
    [(mapping '()) "{}"]))

(define (key k)
  (define s (symbol->string k))
  (if (regexp-match-exact? #px"[A-Za-z_][A-Za-z0-9_.-]*" s) s (jsexpr->string s)))
