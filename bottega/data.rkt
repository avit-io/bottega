#lang racket/base
;; One rule between a value and data, both ways (PRINCIPLES.md B4), led by the type:
;;   a record          a mapping, the key is the field's name as written; a field that is nothing is left out
;;   (Maybe A)         x for (just x); nothing is a missing key (null reads as nothing too)
;;   an enumeration    its constructor's name, as written
;;   a list            a sequence
;;   Nat, String, Bool themselves
;;   a refined literal (Port, Region, Arn, a path) its text, read back by the elaborator, proofs by auto
;;   a proof           left out: a field whose type is a proposition (eval.rkt: an equality, ⊤, ⊥, a
;;                     data written with Prop, a pair of them); read back, the missing field is auto
;; Nothing is guessed: no case folding, no camelCase for kebab-case. The shape of a tool's output
;; (a Pod) is a declaration of whoever uses it, with the tool's names.
;; Writing (term->data) gives data for a projection (prospettiva's YAML, Nix's JSON); reading
;; (json->term) gives a term, (the A …), that the elaborator checks and the kernel checks again.
;; Data with more than one constructor with fields is written untagged, and read by its shape:
;; the one constructor whose required fields are all there and whose fields hold all the keys.
;; If the shape does not tell the cases apart, it is not read. Tag them when a tool needs it.

(require racket/match racket/list racket/string json
         "core/state.rkt" "core/term.rkt" "core/eval.rkt" "core/print.rkt")
(provide (struct-out mapping) term->data data->jsexpr
         (struct-out unreadable) json->term)

;; --- shared: a constructor's explicit fields ---

(define (fields k)                                ; → ((name . type) …)
  (let loop ([t (force (global-type (lookup k)))] [l 0])
    (match t
      [(vpi x vis dom _ _)
       (define rest (loop (force (pi-codomain t (vvar l))) (+ l 1)))
       (if (eq? vis 'e) (cons (cons x dom) rest) rest)]
      [_ '()])))

(define (constructor-name k) (symbol->string (display-name k)))

;; The explicit fields of the value t, a constructor k applied: (name type term), each type at the
;; fields before it, so (ok (≤ lo hi)) is (≤ 1 2) here and proposition? can tell.
(define (fields-at k t)
  (define all (let loop ([t t] [as (quote ())]) (match t [(tapp f a _) (loop f (cons a as))] [_ as])))
  (let loop ([kt (force (global-type (lookup k)))] [as all])
    (match* (kt as)
      [((vpi x vis dom _ _) (cons a rest))
       (define more (loop (force (pi-codomain kt (evaluate (quote ()) a))) rest))
       (if (eq? vis (quote e)) (cons (list x dom a) more) more)]
      [(_ _) (quote ())])))

;; --- writing: a normal form → data ---

(struct mapping (pairs))                          ; a record: ((field . data) …), in order
(define absent (string->uninterned-symbol "nothing"))

(define (spine t)                                 ; → (values head explicit-arguments)
  (let loop ([t t] [args '()])
    (match t
      [(tapp f a 'e) (loop f (cons a args))]
      [(tapp f _ _) (loop f args)]
      [_ (values t args)])))

;; T: the type of t, where the caller knows it: a proof alone is refused, not written as if it were data.
(define (term->data t [T #f])
  (when (and T (proposition? T)) (oops "a proof is not data: ~s" (term->sexp (quote ()) t)))
  (define-values (head args) (spine t))
  (define (is? key) (match head [(tglob n) (builtin? n key)] [_ #f]))
  (define lit (literal-of t))
  (cond [(tnum? t) (tnum-n t)]
        [(tstr? t) (tstr-s t)]
        [lit (if (symbol? lit) (symbol->string lit) lit)]
        [(is? 'true) #t]
        [(is? 'false) #f]
        [(is? 'nothing) absent]
        [(is? 'just) (term->data (car args))]
        [(is? 'nil) '()]
        [(is? 'cons) (cons (term->data (car args)) (term->data (cadr args)))]
        [(and (tglob? head) (constructor? (tglob-name head)))
         (define k (tglob-name head))
         (if (null? args)
             (constructor-name k)                   ; an enumeration
             (mapping (for*/list ([f (fields-at k t)]
                                  #:unless (proposition? (cadr f))   ; a proof is not data
                                  [d (in-value (term->data (caddr f)))]
                                  #:unless (eq? d absent))
                        (cons (car f) d))))]
        [else (oops "cannot become data: ~s" (term->sexp '() t))]))

;; Data as JSON (Nix reads it with builtins.fromJSON; a tool writes it).
(define (data->jsexpr d)
  (match d
    [(mapping ps) (for/hasheq ([p ps]) (values (car p) (data->jsexpr (cdr p))))]
    [(? list?) (map data->jsexpr d)]
    [_ d]))

;; k's fields, read from the object j. A constructor is named by identity (name-of): the reader
;; completes what a world wrote, (read-as Package …), and whoever runs the plan may not see package.
(define (record-term k j path)
  `(,(name-of k)
    ,@(for/list ([f (fields k)])
        (define key (string->symbol (symbol->string (car f))))
        (cond
          [(hash-has-key? j key) (json->term (cdr f) (hash-ref j key) (cons (car f) path))]
          [(optional? (cdr f)) (if (maybe-proposition? (cdr f)) 'auto (name-of (builtin 'nothing)))]
          [else (raise (unreadable (format "~a: the field ~a is missing" (where path) (car f))))]))))

;; A field the data may leave out: a Maybe, or a proof.
(define (optional? T) (or (eq? (head T) (maybe-data)) (maybe-proposition? T)))

(define (shape-fits? k j)
  (define names (for/list ([f (fields k)]) (string->symbol (symbol->string (car f)))))
  (and (for/and ([f (fields k)] [n names]) (or (hash-has-key? j n) (optional? (cdr f))))
       (for/and ([key (in-hash-keys j)]) (memq key names))))

;; --- reading: JSON → a term (the jsexpr of string->jsexpr) ---

(struct unreadable (msg))

(define (where path)
  (if (null? path) "the output"
      (string-append* (for/list ([p (reverse path)] [i (in-naturals)])
                        (if (number? p) (format "[~a]" p) (format "~a~a" (if (zero? i) "" ".") p))))))

(define (head v) (match (force v) [(vglob n _) n] [_ #f]))
(define (explicit v) (match (force v) [(vglob _ sp) (for/list ([a sp] #:when (eq? (cdr a) 'e)) (car a))]))
(define (maybe-data) (global-info (lookup (builtin 'just))))

;; Reading does not have the fields' values yet, so a type computed from them, (So (≤? min max)),
;; is not known to be a proposition (proposition?, eval.rkt): the key may be missing, auto is
;; tried, and the elaborator refuses it if it was data after all.
(define (maybe-proposition? T)
  (or (proposition? T) (let ([h (head T)]) (and h (global-kind? h 'def)))))

(define (json->term A j path)
  (define a (force A))
  (define d (head a))
  (define (bad want) (raise (unreadable (format "~a: expected ~a, found ~a" (where path) want (jsexpr->string j)))))
  (cond
    [(eq? d (builtin 'string)) (if (string? j) j (bad "a string"))]
    [(eq? d (builtin 'nat)) (if (exact-nonnegative-integer? j) j (bad "a natural number"))]
    [(eq? d (builtin 'bool)) (if (boolean? j) (name-of (builtin (if j 'true 'false))) (bad "true or false"))]
    [(eq? d (builtin 'list))
     (if (list? j)
         `(list ,@(for/list ([x j] [i (in-naturals)]) (json->term (car (explicit a)) x (cons i path))))
         (bad "an array"))]
    [(eq? d (maybe-data))
     (if (eq? j 'null)
         (name-of (builtin 'nothing))
         `(,(name-of (builtin 'just)) ,(json->term (car (explicit a)) j path)))]
    [(and d (global-kind? d 'data))
     (define ks (global-info (lookup d)))
     (cond
       [(andmap (λ (k) (null? (fields k))) ks)        ; an enumeration
        (or (and (string? j) (for/first ([k ks] #:when (equal? (constructor-name k) j)) (name-of k)))
            (bad (format "one of ~a" (string-join (map constructor-name ks) ", "))))]
       [(and (= (length ks) 1) (or (string? j) (exact-nonnegative-integer? j)))
        j]                                            ; a refined literal: the elaborator reads it
       [(= (length ks) 1)                             ; a record
        (unless (hash? j) (bad "an object"))
        (record-term (car ks) j path)]
       [(hash? j)                                     ; untagged: the shape picks the constructor
        (define fits (filter (λ (k) (shape-fits? k j)) ks))
        (if (= (length fits) 1)
            (record-term (car fits) j path)
            (bad (format "the fields of one of ~a" (string-join (map constructor-name ks) ", "))))]
       [else (raise (unreadable (format "~a: cannot read a ~s yet" (where path) (term->sexp '() (reify 0 a)))))])]
    [else (raise (unreadable (format "~a: cannot read a ~s yet" (where path) (term->sexp '() (reify 0 a)))))]))
