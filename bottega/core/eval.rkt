#lang racket/base
;; Evaluation (normalization by evaluation): terms → values, and back with reify.
;; A define applied is a vglob, unfolded by force when its head is needed (lazy δ, below): with
;; all its arguments and a clause that matches it reduces, otherwise it stays stuck. Numerals are
;; native integers, as in Lean.

(require racket/match racket/list "state.rkt" "term.rkt" "primitives.rkt" "level.rkt")
(provide evaluate apply-value apply-spine force force-metas reify
         pi-codomain meta-value instance-type proposition?
         accelerate fast-operations
         (struct-out unify-failure) fail-unify)

;; Unification failures are raised from here too: applying a non-function is a mismatch.
;; kind: 'conflict (two different constructors), 'mismatch, 'stuck, 'occurs, 'scope.
(struct unify-failure (kind))
(define (fail-unify kind) (raise (unify-failure kind)))

;; --- evaluation ---

(define (evaluate env t)
  (match t
    [(tvar i) (list-ref env i)]
    [(tglob n) (reduce n '())]
    [(tapp f u i) (apply-value (evaluate env f) (evaluate env u) i)]
    [(tlam x i body) (vlam x i env body)]
    [(tpi x i a b) (vpi x i (evaluate env a) env b)]
    [(ttype n) (vtype n)]
    [(tstr s) (vstr s)]
    [(tnum n) (vnum n)]
    [(tann t _) (evaluate env t)]
    [(tmeta m) (meta-value m)]
    [(timeta m) (for/fold ([f (meta-value m)]) ([v (reverse env)]) (apply-value f v 'e))]))

(define (meta-value m) (or (meta-solution m) (vflex m '())))

;; The type of a global at this use: its level variables renamed afresh, with its scheme's
;; constraints (level.rkt). A global without level variables has one type.
(define (instance-type n)
  (define s (hash-ref (current-schemes) n #f))
  (if s
      (evaluate '() (rename-levels (caddr s) (instantiate-scheme (car s) (cadr s))))
      (global-type (lookup n))))

(define (pi-codomain v u)                    ; the codomain of a vpi, at the argument u
  (match-define (vpi _ _ _ env cod) v)
  (evaluate (cons u env) cod))

(define (apply-value f u i)
  (define (extend sp) (append sp (list (cons u i))))
  (match f
    [(vlam _ _ env body) (evaluate (cons u env) body)]
    [(vflex m sp) (vflex m (extend sp))]
    [(vrigid l sp) (vrigid l (extend sp))]
    [(vglob n sp) (reduce n (extend sp))]
    [_ (fail-unify 'mismatch)]))

(define (apply-spine f sp)
  (for/fold ([f f]) ([a sp]) (apply-value f (car a) (cdr a))))

;; Unfolds solved metavariables and reducible globals at the head.
(define (force v)
  (match v
    [(vflex m sp) (let ([s (meta-solution m)]) (if s (force (apply-spine s sp)) v))]
    [(vglob n sp) (let ([r (remembered v #t (λ () (try-reduce n sp)))]) (if r (force r) (numeral v)))]
    [_ v]))

;; What a stuck global reduces to, or that it does not, is remembered for that very value: a value
;; is shared (a stuck (if c a b) may hold the same a twice, and a's a twice in turn), and asking it
;; again would compute again, twice as much at each level. The answer holds until what computing
;; reads changes (a metavariable, a global: state.rkt), and for one mode of unfolding and of
;; acceleration.
(define remembered-reductions (make-weak-hasheq))
(define (remembered v unfold-arithmetic? reduce)
  (define key (vector (state-generation) unfold-arithmetic? (accelerate)))
  (define known (hash-ref remembered-reductions v #f))
  (define hit (and known (assoc key known)))
  (if hit
      (cdr hit)
      (let ([r (reduce)])
        (hash-set! remembered-reductions v (cons (cons key r) (or known '())))
        r)))

;; Only the solved metavariables, nothing computed: what a solution is made of, as it was written.
(define (force-metas v)
  (match v
    [(vflex m sp) (let ([s (meta-solution m)]) (if s (force-metas (apply-spine s sp)) v))]
    [_ v]))

;; As force, but arithmetic on what is not known stays as it is: a normal form keeps (* 1000 n).
(define (force-lazily v)
  (match v
    [(vflex m sp) (let ([s (meta-solution m)]) (if s (force-lazily (apply-spine s sp)) v))]
    [(vglob n sp) (let ([r (remembered v #f (λ () (try-reduce n sp #f)))]) (if r (force-lazily r) (numeral v)))]
    [_ v]))

;; zero and add1 of a number become numbers.
(define (numeral v)
  (match v
    [(vglob (? (λ (n) (builtin? n 'zero))) '()) (vnum 0)]
    [(vglob (? (λ (n) (builtin? n 'suc))) (list (cons x _)))
     (match (force x) [(vnum k) (vnum (+ k 1))] [_ v])]
    [_ v]))

;; --- reduction of globals ---

;; Definitions are unfolded lazily (lazy δ-reduction, as Lean and Coq): an application of a define
;; is built as it is, and its clauses are tried only when someone needs its head: a match, a
;; comparison, a normal form. Unfolding it as soon as it is built would compute what nobody asks:
;; (* 1000 n) would become a thousand additions, and (f 12 n) a tree as large as its unfolding,
;; when the term written is small. What is equal stays equal, it is only computed later; force
;; remembers what it computed, so a shared value is unfolded once. Numbers and texts are still
;; computed at once: that costs nothing.
(define (reduce n sp)
  (or (and (eq? (global-kind (lookup n)) 'extern) (primitive n sp))
      (and (global-info (lookup n)) (accelerated n sp))
      (vglob n sp)))

(define (arithmetic? n) (and (accelerate) (hash-ref fast-operations (builtin-key n) #f) #t))

(define (try-reduce n sp [unfold-arithmetic? #t])
  (define g (lookup n))
  (case (global-kind g)
    [(def) (and (global-info g)
                (or (accelerated n sp)
                    (and (or unfold-arithmetic? (not (arithmetic? n)))
                    (let* ([info (global-info g)] [arity (car info)])
                      (and (>= (length sp) arity)
                           (let ([r (match-clauses (cdr info) (take sp arity))])
                             (and r (apply-spine r (drop sp arity)))))))))]
    [(extern) (primitive n sp)]
    [else #f]))

;; Acceleration (trusted, as in Lean): these library defs, on numeric arguments, compute in
;; Racket instead of by their clauses. The unary definitions stay the logical truth; the tests
;; check that the two computations agree, with accelerate switched off.
(define accelerate (make-parameter #t))
(define fast-operations                      ; builtin key → (arity procedure)
  (hasheq 'plus (list 2 +) 'monus (list 2 (λ (a b) (max 0 (- a b)))) 'times (list 2 *)
          'leq? (list 2 <=) 'lt? (list 2 <) 'nat-eq? (list 2 =)))

(define (accelerated n sp)
  (define op (and (accelerate) (hash-ref fast-operations (builtin-key n) #f)))
  (and op (compute op sp vnum?)))

;; A pure primitive, on literal arguments.
(define (primitive n sp)
  (define spec (car (global-info (lookup n))))
  (define op (hash-ref primitives (car spec) #f))
  (and op (compute op sp (λ (v) (or (vstr? v) (vnum? v))))))

(define (compute op sp literal?)
  (match-define (list arity proc) op)
  ;; whether the arguments are numbers: arithmetic on what is not known is not unfolded to find
  ;; out, it would not become a number that way
  (define args (map (λ (a) (force-lazily (car a))) sp))
  (and (= (length args) arity)
       (andmap literal? args)
       (literal-value (apply proc (map (match-lambda [(vstr s) s] [(vnum n) n]) args)))))

(define (literal-value r)
  (cond [(string? r) (vstr r)]
        [(number? r) (vnum r)]
        [(list? r)                                   ; a list of strings: (:: s … nil)
         (define S (cons (vglob (builtin 'string) '()) 'i))
         (for/foldr ([acc (vglob (builtin 'nil) (list S))]) ([s r])
           (vglob (builtin 'cons) (list S (cons (vstr s) 'e) (cons acc 'e))))]
        [r (vglob (builtin 'true) '())]
        [else (vglob (builtin 'false) '())]))

;; --- matching run-time clauses ---

;; → the value of the first clause that matches, or #f if a pattern is stuck or none matches.
(define (match-clauses clauses args)
  (and (pair? clauses)
       (let* ([c (car clauses)] [env (make-vector (rt-clause-size c) #f)])
         (case (match-all (rt-clause-patterns c) (map car args) env)
           [(yes) (evaluate (reverse (vector->list env)) (rt-clause-body c))]
           [(no) (match-clauses (cdr clauses) args)]
           [else #f]))))

(define (match-all patterns values env)
  (if (null? patterns)
      'yes
      (let ([r (match-pattern (car patterns) (car values) env)])
        (if (eq? r 'yes) (match-all (cdr patterns) (cdr values) env) r))))

;; → 'yes, 'no or 'stuck
(define (match-pattern p v env)
  (match p
    [(pvar slot) (vector-set! env slot v) 'yes]
    [(pdot) 'yes]
    [(pcon k args)
     (match (force v)
       [(vnum n) (cond [(and (builtin? k 'zero) (= n 0)) 'yes]
                       [(and (builtin? k 'suc) (> n 0)) (match-pattern (car args) (vnum (- n 1)) env)]
                       [else 'no])]
       [(vglob (? constructor? c) sp) (if (eq? c k) (match-all args (map car sp) env) 'no)]
       [_ 'stuck])]))

;; --- reification: values → terms in normal form, at level l ---

(define (reify l v [unfold force-lazily])
  (define (spine head sp) (for/fold ([t head]) ([a sp]) (tapp t (reify l (car a) unfold) (cdr a))))
  (match (unfold v)
    [(vflex m sp) (spine (tmeta m) sp)]
    [(vrigid x sp) (spine (tvar (- l x 1)) sp)]
    [(vglob n sp) (spine (tglob n) sp)]
    [(and f (vlam x i _ _)) (tlam x i (reify (+ l 1) (apply-value f (vvar l) i) unfold))]
    [(and p (vpi x i a _ _)) (tpi x i (reify l a unfold) (reify (+ l 1) (pi-codomain p (vvar l)) unfold))]
    [(vtype n) (ttype n)]
    [(vstr s) (tstr s)]
    [(vnum n) (tnum n)]))

;; --- propositions ---

;; Whether the type v, at level l, is a proposition: its values are proofs, so a projection leaves
;; them out (data.rkt) and auto fills them in (elab.rkt). It is one: an equality, ⊤, ⊥; a data
;; written with Prop; a pair of propositions (×, Σ); a function into one (¬ A, a ∀). A type still
;; to compute, (So (p x)) with x unknown, is not known to be one.
(define (proposition? v [l 0])
  (match (force v)
    [(vglob n sp)
     (cond [(memq (builtin-key n) '(eq unit empty)) #t]
           [(prop-data? n) #t]
           [(and (builtin? n 'sigma) (= (length sp) 2))
            (and (proposition? (car (car sp)) l)
                 (proposition? (apply-value (car (cadr sp)) (vvar l) 'e) (+ l 1)))]
           [else #f])]
    [(and p (vpi _ _ _ _ _)) (proposition? (pi-codomain p (vvar l)) (+ l 1))]
    [_ #f]))
