#lang racket/base
;; Terms back to s-expressions, for error messages, TODO goals and hover.
;; Refined literals print as they are written: /out/bin, "bin/hello", "10.0.0.5", "alpine".

(require racket/match racket/list racket/string "state.rkt" "term.rkt" "level.rkt")
(provide term->sexp written-levels)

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
               [else (map (λ (x) (term->sexp names x)) (cons head args))])]))

;; A record is a map by field name: the one constructor of its data, every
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
