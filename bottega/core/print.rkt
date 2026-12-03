#lang racket/base
;; Terms back to s-expressions, for error messages, TODO goals and hover.
;; Refined literals print as they are written: /out/bin, "bin/hello", "10.0.0.5", "alpine".

(require racket/match racket/list racket/string "state.rkt" "term.rkt" "primitives.rkt" "level.rkt")
(provide term->sexp literal-of written-levels)

;; Universe levels are left out of what is printed, and a level variable prints as Type. Where two
;; types differ only there (elab.rkt), they are written: with this a table, id → name, every Type
;; says its level, the variables as u, v, w in order of appearance.
(define written-levels (make-parameter #f))
(define (level->sexp n)
  (define (name id)
    (hash-ref! (written-levels) id
               (λ () (let ([i (hash-count (written-levels))])
                       (if (< i 6) (string->symbol (string (string-ref "uvwxyz" i))) (string->symbol (format "u~a" i)))))))
  (match n
    [(lvar id 0) (name id)]
    [(lvar id k) (string->symbol (format "~a+~a" (name id) k))]
    [_ n]))

;; names: the names of the bound variables, innermost first.
(define (term->sexp names t)
  (or (literal-of t)
      (match t
        [(tvar i) (if (< i (length names)) (list-ref names i) `(var ,i))]
        [(tglob n) (display-name n)]
        [(tstr s) s]
        [(tnum n) n]
        [(ttype n) (cond [(written-levels) `(Type ,(level->sexp n))]
                         [(and (exact-integer? n) (> n 0)) `(Type ,n)]
                         [else 'Type])]              ; a level variable prints as Type
        [(tann e ty) `(the ,(term->sexp names ty) ,(term->sexp names e))]
        [(or (tmeta m) (timeta m)) (string->symbol (format "?~a" m))]
        [(tlam x _ body) `(λ (,x) ,(term->sexp (cons x names) body))]
        [(tpi '_ _ a b) `(→ ,(term->sexp names a) ,(term->sexp (cons '_ names) b))]
        [(tpi x 'i a b) `(∀ ((,x ,(term->sexp names a))) ,(term->sexp (cons x names) b))]
        [(tpi x _ a b) `(Π ((,x ,(term->sexp names a))) ,(term->sexp (cons x names) b))]
        [(tapp _ _ _)                            ; only the explicit arguments are shown
         (define-values (head args) (explicit-spine t))
         (define fields (record-fields head (length args)))
         (cond [(null? args) (term->sexp names head)]
               [fields (cons (term->sexp names head)
                             (apply append (for/list ([f fields] [x args])
                                             (list (string->keyword (symbol->string f)) (term->sexp names x)))))]
               [else (map (λ (x) (term->sexp names x)) (cons head args))])])))

;; A record is a map by field name (PRINCIPLES.md B4): the one constructor of its data, every
;; explicit argument named. Applied to all of them it prints by name, (pod #:name "a" #:restarts 1),
;; which reads back. → the names, or #f
(define (record-fields head n)
  (match head
    [(tglob (? constructor? k))
     (define cs (global-info (lookup (global-info (lookup k)))))
     (define fs (explicit-names (global-type (lookup k))))
     (and (list? cs) (= (length cs) 1) (= (length fs) n) (pair? fs) (not (memq '_ fs)) fs)]
    [_ #f]))

(define (explicit-spine t)
  (let loop ([t t] [args '()])
    (match t
      [(tapp f u 'e) (loop f (cons u args))]
      [(tapp f _ 'i) (loop f args)]
      [_ (values t args)])))

(define (spine t)                                 ; all arguments
  (let loop ([t t] [args '()])
    (match t
      [(tapp f u _) (loop f (cons u args))]
      [_ (values t args)])))

(define (constructor-of-key? t key)
  (match t
    [(tglob (? constructor? k)) (builtin? (global-info (lookup k)) key)]
    [_ #f]))

;; --- literals ---

(define (literal-of t)
  (or (let ([ss (path-segments t)]) (and ss (string->symbol (string-append "/" (string-join ss "/")))))
      (segment-of t)
      (refined t)
      (let ([ss (rel-segments t)]) (and ss (string-join ss "/")))))

(define (segment-of t)                            ; (segment "x" proof) → "x"
  (define-values (head args) (spine t))
  (and (constructor-of-key? head 'segment)
       (pair? args)
       (match (car args) [(tstr s) s] [_ #f])))

(define (path-segments t)                         ; (/ (/ root "go") "pkg") → ("go" "pkg")
  (define-values (head args) (spine t))
  (cond [(and (builtin 'root) (equal? t (tglob (builtin 'root)))) '()]
        [(and (builtin 'slash) (equal? head (tglob (builtin 'slash))) (= (length args) 2))
         (let ([p (path-segments (car args))] [s (segment-of (cadr args))]) (and p s (append p (list s))))]
        [else #f]))

(define (rel-segments t)                          ; (step (step here "bin") "hello") → ("bin" "hello")
  (define-values (head args) (spine t))
  (cond [(and (builtin 'here) (equal? t (tglob (builtin 'here)))) '()]
        [(and (builtin 'step) (equal? head (tglob (builtin 'step))) (= (length args) 2))
         (let ([p (rel-segments (car args))] [s (segment-of (cadr args))]) (and p s (append p (list s))))]
        [else #f]))

;; A constructor with a literal and then only proofs: (image "alpine" tt) → "alpine".
;; Addresses have their own form: (ip n tt) → "10.0.0.5", (cidr 2561 24 tt) → "10.0.1.0/24".
(define (refined t)
  (define-values (head args) (spine t))
  (define (num i) (and (> (length args) i) (match (list-ref args i) [(tnum n) n] [_ #f])))
  (define (only-proofs? as) (andmap (λ (a) (equal? a (tglob (builtin 'tt)))) as))
  (cond [(and (constructor-of-key? head 'cidr) (num 0) (num 1))
         (format "~a/~a" (nat->ip (* (num 0) (expt 2 (- 32 (num 1))))) (num 1))]
        [(and (constructor-of-key? head 'ip) (num 0)) (nat->ip (num 0))]
        [(and (tglob? head) (constructor? (tglob-name head)) (>= (length args) 2)
              (only-proofs? (cdr args)))
         (match (car args) [(tstr s) s] [(tnum n) n] [_ #f])]
        [else #f]))
