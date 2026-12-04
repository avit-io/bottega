#lang racket/base
;; The elaborator (untrusted): from surface nodes to terms. It resolves names, inserts implicit
;; arguments as metavariables, reads literals by their expected type and proves auto by
;; computation. Every term it produces is rechecked by the kernel (define.rkt does that).

(require racket/match racket/list racket/string
         "ast.rkt" "state.rkt" "term.rkt" "eval.rkt" "unify.rkt" "kernel.rkt" "print.rkt" "primitives.rkt"
         "level.rkt")
(provide (struct-out ctx) empty-ctx bind-var define-local show
         infer check check-type coerce-into elaborate-signature zonked has-meta?
         explicit-args spine-of
         todos (struct-out todo-pending) flush-todos! goal-probe (struct-out goal-found) fits?
         defining install-definer! install-clause-result!)

;; --- the context ---

;; level: how many variables are bound; env: their values; types: their types; names: their
;; names (all innermost first). defs: names bound to a value, (name value type): let and forced patterns.
(struct ctx (level env types names defs))
(define empty-ctx (ctx 0 '() '() '() '()))

(define (bind-var c x ty)
  (ctx (+ 1 (ctx-level c)) (cons (vvar (ctx-level c)) (ctx-env c)) (cons ty (ctx-types c))
       (cons x (ctx-names c)) (ctx-defs c)))

(define (define-local c x v ty)
  (struct-copy ctx c [defs (cons (list x v ty) (ctx-defs c))]))

(define (local? c x) (or (memq x (ctx-names c)) (assq x (ctx-defs c))))

(define (show c v) (term->sexp (ctx-names c) (reify (ctx-level c) v)))

;; The two types of a mismatch, to print. If they print alike they differ in their universe
;; levels, which are usually left out: then both are written with them. → (values a b note)
(define (show-both c a b)
  (define-values (x y) (values (show c a) (show c b)))
  (if (equal? x y)
      (parameterize ([written-levels (make-hasheqv)])
        (values (show c a) (show c b) "; they differ in their universe levels"))
      (values x y "")))

;; A failed attempt leaves no level constraints behind.
(define (unifies? c a b) (attempt (λ () (unify (ctx-level c) a b))))
(define (subtypes? c a b) (attempt (λ () (subtype (ctx-level c) a b))))
(define (attempt thunk)
  (define s (levels-snapshot))
  (with-handlers ([unify-failure? (λ (_) (levels-restore! s) #f)]) (thunk) #t))

;; A bare Type is a level variable where it is the type of what a signature quantifies, as in
;; (∀ ((A Type)) …) or (→ (→ A Type) …): inside the domain of one of its binders. The result of
;; a signature, and a Type anywhere else, is Type 0. A data's result level is set by check-data.
(define in-signature (make-parameter #f))
(define in-domain (make-parameter #f))

;; Elaborating a match on a computed value, or a refutation for auto, defines an auxiliary
;; global from clauses. define.rkt installs the procedure that checks a definition.
(define definer #f)
(define (install-definer! f) (set! definer f))
(define clause-result #f)                       ; a clause gives a result not known yet (define.rkt)
(define (install-clause-result! f) (set! clause-result f))

;; --- names ---

(define (core-reserved? x) (string-prefix? (symbol->string x) "%"))

(define (path-literal? x)                     ; /out, /go/pkg/mod
  (let ([s (symbol->string x)]) (and (> (string-length s) 1) (char=? (string-ref s 0) #\/))))

(define (unknown-name x)
  (define near (near-names x (hash-keys (current-scope))))
  (oops "unknown name: ~a~a" x
        (if (null? near) "" (format "; did you mean ~a?" (string-join (map symbol->string near) ", ")))))

;; The names in scope a slip away from x (an edit distance of 1, or 2 for a name of five letters
;; up): at most three, the nearest first. ponytail: a scan of the scope, on an error only.
(define (near-names x names)
  (define s (symbol->string x))
  (define most (if (>= (string-length s) 5) 2 1))
  (define found
    (for*/list ([n names] #:when (symbol? n)
                [d (in-value (edit-distance s (symbol->string n)))] #:when (<= 1 d most))
      (cons d n)))
  (map cdr (take (sort found (λ (a b) (or (< (car a) (car b))
                                          (and (= (car a) (car b)) (string<? (symbol->string (cdr a)) (symbol->string (cdr b)))))))
                 (min 3 (length found)))))

(define (edit-distance a b)                     ; Levenshtein, with a swap of two letters as one edit
  (define la (string-length a))
  (define lb (string-length b))
  (if (> (abs (- la lb)) 2)
      3
      (let ([d (for/vector ([i (add1 la)]) (make-vector (add1 lb) 0))])
        (define (at i j) (vector-ref (vector-ref d i) j))
        (for ([i (add1 la)]) (vector-set! (vector-ref d i) 0 i))
        (for ([j (add1 lb)]) (vector-set! (vector-ref d 0) j j))
        (for* ([i (in-range 1 (add1 la))] [j (in-range 1 (add1 lb))])
          (define cost (if (char=? (string-ref a (sub1 i)) (string-ref b (sub1 j))) 0 1))
          (define v (min (add1 (at (sub1 i) j)) (add1 (at i (sub1 j))) (+ (at (sub1 i) (sub1 j)) cost)))
          (vector-set! (vector-ref d i) j
                       (if (and (> i 1) (> j 1)
                                (char=? (string-ref a (sub1 i)) (string-ref b (- j 2)))
                                (char=? (string-ref a (- i 2)) (string-ref b (sub1 j))))
                           (min v (add1 (at (- i 2) (- j 2))))
                           v)))
        (at la lb))))

;; Short names: Type.field is written field when Type is a type in scope and the first argument
;; has it: (⊕ /out "bin") is Abs.⊕, (from c "alpine") is Container.from. Query.git is not git:
;; Query names no type, and a String is not one. → ((type . global) …) for the names Type.field.
(define (qualified f)
  (define suffix (string-append "." (symbol->string f)))
  (sort (for*/list ([(x n) (current-scope)]
                    #:when (symbol? n)
                    [s (in-value (symbol->string x))]
                    #:when (and (> (string-length s) (string-length suffix)) (string-suffix? s suffix))
                    [T (in-value (scope-ref (string->symbol (substring s 0 (- (string-length s) (string-length suffix))))))]
                    #:when (and (symbol? T) (lookup T)))
          (cons T n))
        symbol<? #:key cdr))

(define (short-name? c f) (and (not (local? c f)) (not (lookup (resolve f))) (pair? (qualified f))))

(define (self-type n)                          ; the type of the first explicit argument, reified
  (let loop ([t (force (global-type (lookup n)))] [l 0])
    (match t
      [(vpi _ 'i _ _ _) (loop (force (pi-codomain t (vvar l))) (+ l 1))]
      [(vpi _ 'e a _ _) (reify l a)]
      [_ #f])))

(define (string-type)
  (if (builtin 'string) (vglob (builtin 'string) '()) (oops "string literals need String")))
(define (nat-type)
  (if (builtin 'nat) (vglob (builtin 'nat) '()) (oops "numeric literals need the nat builtin")))

;; --- inference: → (values term type) ---

(define (infer c e) (at (node-loc e) (infer* c e)))

(define (infer* c e)
  (match e
    [(s-type _ n)
     (define l (or n (if (in-domain) (fresh-level) 0)))
     (values (ttype l) (vtype (level-succ l)))]
    [(s-lit _ (? string? s)) (values (tstr s) (string-type))]
    [(s-lit _ n) (values (tnum n) (nat-type))]
    [(s-name _ x) (infer-name c x)]
    [(s-hole _) (oops "TODO: the type is not known here; annotate it with (the T TODO)")]
    [(s-auto _) (oops "auto needs an expected type")]
    [(s-match _ _ _) (oops "match needs an expected type: write (the T (match …))")]
    [(s-lam _ _ _) (oops "λ needs an expected type: write (the T (λ …))")]
    [(s-let _ bs body) (infer (bind-lets c bs) body)]
    [(s-the _ type x)
     (define-values (ta _) (check-type c type))
     (define ty (evaluate (ctx-env c) ta))
     (values (tann (check c x ty) ta) ty)]
    [(s-arrow _ bs result)
     (define-values (t n) (elaborate-arrow c bs result))
     (values t (vtype n))]
    [(s-list loc items) (infer c (list->conses loc items))]
    [(s-app loc head args) #:when (ormap s-named? args) (infer c (s-app loc head (in-order c e head args)))]
    [(s-app _ (s-name _ f) args) #:when (short-name? c f) (infer-short-name c e f args)]
    [(s-app _ head args)
     (define-values (t ty) (parameterize ([applied #t]) (infer c head)))   ; more arguments follow
     (apply-args c e t ty args #f)]))

;; Arguments given by name, (pod #:name "a" #:restarts 1), in the order of the binders the head's
;; type names: the positional ones first, then every remaining one, each once.
(define (in-order c e head args)
  (define-values (pos named) (splitf-at args (λ (a) (not (s-named? a)))))
  (unless (andmap s-named? named) (oops "~s: a positional argument after a named one" (unparse e)))
  (define names
    (let-values ([(_ ty) (parameterize ([applied #t]) (infer c head))]) (explicit-names (force ty))))
  (when (> (length pos) (length names)) (oops "too many arguments in ~s" (unparse e)))
  (define rest (drop names (length pos)))
  (for ([a named])
    (unless (memq (s-named-name a) rest)
      (at (node-loc a) (oops "~s: no argument named ~a~a" (unparse head) (s-named-name a)
                             (if (memq '_ rest) "" (format "; it has ~a" rest)))))
    (when (< 1 (count (λ (b) (eq? (s-named-name b) (s-named-name a))) named))
      (at (node-loc a) (oops "~s: ~a given twice" (unparse head) (s-named-name a)))))
  (append pos (for/list ([n rest])
                (define a (findf (λ (a) (eq? (s-named-name a) n)) named))
                (unless a (oops "~s: the argument ~a is missing" (unparse e) n))
                (s-named-expr a))))

;; Whether the application being inferred is the head of another, ((program "ls") "-la"): then
;; its arguments are not the last, and a case is not picked yet (pick-case).
(define applied (make-parameter #f))

(define (infer-name c x)
  (cond [(eq? x '_) (oops "_ is not a term")]
        [(index-of (ctx-names c) x) => (λ (i) (values (tvar i) (list-ref (ctx-types c) i)))]
        [(assq x (ctx-defs c)) => (λ (d) (values (reify (ctx-level c) (cadr d)) (caddr d)))]
        [(and (not (privileged)) (core-reserved? x)) (oops "~a is reserved to the core" x)]
        [(resolve x) => (λ (n) (values (tglob n) (instance-type n)))]
        [(path-literal? x) (values (path-term c x) (vglob (builtin 'abs) '()))]
        [else (unknown-name x)]))

;; The first argument is elaborated once: its type picks the global.
(define (infer-short-name c e f args)
  (define-values (t1 ty1) (let-values ([(t ty) (infer c (car args))]) (insert c t ty)))
  (define self (reify (ctx-level c) ty1))
  (define n (for/first ([q (qualified f)]
                         #:when (equal? (self-type (cdr q)) self)
                         #:when (unifies? c (evaluate '() (tglob (car q))) ty1))
              (cdr q)))
  (cond [n (apply-args c e (tglob n) (instance-type n) args (cons t1 ty1))]
        [else (oops "~a does not exist for ~s" f (show c ty1))]))

;; Applies t : ty to the arguments. pre: the first argument already elaborated, (term . type), or #f.
(define (apply-args c e t ty args pre [last? (not (applied))])
  (if (null? args)
      (let-values ([(t2 ty2) (if last? (insert c t ty) (values t ty))])
        (define picked (and last? (pick-case c ty2 #f)))
        (if picked (values t2 picked) (values t ty)))
      (let-values ([(t ty) (insert c t ty)])
        (match ty
          [(vpi _ 'e dom _ _)
           #:when (and (not pre) (pair? (cdr args)) (s-lam? (car args))
                       (match (force dom) [(vpi _ _ a _ _) (vflex? (force a))] [_ #f]))
           ;; a λ whose argument type is not known yet: the arguments after it go first, and may
           ;; say it, as the list in (for-each (λ (f) …) fs). It stands as a metavariable until then.
           (define m (timeta (new-meta! #f #f)))
           (define mv (evaluate (ctx-env c) m))
           (define-values (t2 ty2) (apply-args c e (tapp t m 'e) (pi-codomain ty mv) (cdr args) #f last?))
           (define u (parameterize ([applied #f]) (check c (car args) dom)))
           (unless (unifies? c mv (evaluate (ctx-env c) u))
             (oops "~s: expected ~s" (unparse (car args)) (show c dom)))
           (values t2 ty2)]
          [(vpi _ 'e dom _ _)
           (define u (if pre
                         (begin (unless (subtypes? c (cdr pre) dom)
                                  (let-values ([(want found note) (show-both c dom (cdr pre))])
                                    (oops "~s: expected ~s, found ~s~a" (unparse (car args)) want found note)))
                                (car pre))
                         (parameterize ([applied #f]) (check c (car args) dom))))
           (apply-args c e (tapp t u 'e) (pi-codomain ty (evaluate (ctx-env c) u)) (cdr args) #f last?)]
          [_ (define more (pick-case c ty #t))
             (if more
                 (apply-args c e t more args pre last?)
                 (oops "too many arguments in ~s" (unparse e)))]))))

;; --- a type computed by cases on an implicit argument ---

;; (Fn n String R) is String → … → R, n times (prelude). Applied to a function whose type is
;; stuck on an implicit argument still unknown, the arguments pick the case: while some are left,
;; the one constructor that makes the type a function; when none is, the one that does not. If
;; there is not exactly one, nothing is picked. → the type, once the implicit argument is solved; or #f
(define (pick-case c ty more?)
  (match (force ty)
    [(vglob g sp) #:when (and (global-kind? g 'def) (global-info (lookup g)))
     (define clauses (cdr (global-info (lookup g))))
     (for/or ([a sp] [i (in-naturals)])
       (match (force (car a))
         [(vflex _ _)
          (define cands
            (for*/list ([k (case-constructors clauses i)]
                        [cv (in-value (constructor-value c k))]
                        #:when (let ([r (force (apply-spine (vglob g '()) (list-set sp i (cons cv (cdr a)))))])
                                 (if more? (vpi? r) (not (or (vpi? r) (stuck-on-meta? r))))))
              cv))
          (and (= (length cands) 1)
               (unifies? c (car a) (car cands))
               (force ty))]
         [_ #f]))]
    [_ #f]))

;; The constructors a define's clauses take apart at position i: all those of that data.
(define (case-constructors clauses i)
  (or (for/or ([cl clauses])
        (define p (and (< i (length (rt-clause-patterns cl))) (list-ref (rt-clause-patterns cl) i)))
        (and (pcon? p) (global-info (lookup (global-info (lookup (pcon-name p)))))))
      '()))

;; k applied to new metavariables, as a value in c.
(define (constructor-value c k)
  (let loop ([t (tglob k)] [kt (force (instance-type k))])
    (match kt
      [(and p (vpi _ vis _ _ _))
       (define m (timeta (new-meta! #f #f)))
       (loop (tapp t m vis) (force (pi-codomain p (evaluate (ctx-env c) m))))]
      [_ (evaluate (ctx-env c) t)])))

(define (stuck-on-meta? v)
  (match v [(vglob _ sp) (for/or ([a sp]) (vflex? (force (car a))))] [_ #f]))


;; Applies the leading implicit arguments, as metavariables. → (values term forced-type)
(define (insert c t ty)
  (match (force ty)
    [(and p (vpi _ 'i _ _ _))
     (define m (timeta (new-meta! #f #f)))
     (insert c (tapp t m 'i) (pi-codomain p (evaluate (ctx-env c) m)))]
    [ty (values t ty)]))

;; (let ((x e) …) body): in sequence; x is a defined name, its value is substituted.
(define (bind-lets c bindings)
  (for/fold ([c c]) ([b bindings])
    (define-values (t ty) (infer c (cdr b)))
    (define-local c (car b) (evaluate (ctx-env c) t) ty)))

;; (list a b) is (:: a (:: b nil)).
(define (list->conses loc items)
  (unless (builtin 'cons) (oops "lists need the list builtins"))
  (for/foldr ([acc (s-name loc (name-of (builtin 'nil)))]) ([x items])
    (s-app loc (s-name loc (name-of (builtin 'cons))) (list x acc))))

;; /out is (/ root "out"); built directly, so a let binding root does not capture it.
(define (path-term c x)
  (unless (builtin 'abs) (oops "the path ~a needs paths" x))
  (for/fold ([acc (tglob (builtin 'root))]) ([seg (string-split (symbol->string x) "/")])
    (tapp (tapp (tglob (builtin 'slash)) acc 'e) (check c (s-lit #f seg) (vglob (builtin 'segment) '())) 'e)))

;; --- types ---

(define (check-type c e)                       ; → (values term level)
  (define-values (t ty) (infer c e))
  (at (node-loc e)
    (match (force ty)
      [(vtype n) (values t n)]
      [(and m (vflex _ _)) (define l (fresh-level)) (unify (ctx-level c) m (vtype l)) (values t l)]
      [_ (oops "~s is not a type" (unparse e))])))

(define (elaborate-arrow c bs result)          ; → (values term level)
  (if (null? bs)
      (check-type c result)
      (match-let ([(binder x vis a) (car bs)])
        (define-values (ta na) (parameterize ([in-domain (in-signature)]) (check-type c a)))
        (define-values (tb nb) (elaborate-arrow (bind-var c x (evaluate (ctx-env c) ta)) (cdr bs) result))
        (values (tpi x vis ta tb) (level-max na nb)))))

;; --- checking: → term ---

(define (check c e ty) (at (node-loc e) (check* c e ty)))

(define (check* c e ty)
  (define want (force ty))
  (match e
    [(s-app loc head args) #:when (ormap s-named? args) (check c (s-app loc head (in-order c e head args)) ty)]
    [(s-hole _) (hole! c ty)]
    [(s-auto _) (auto c ty)]
    [(s-match _ _ _) (check-match c e want)]
    [(s-let _ bs body) (check (bind-lets c bs) body ty)]
    [(s-lam _ xs body) (check-lambda c xs body ty)]
    [(s-lit _ (? string? s)) #:when (literal-reader want) (check-literal s want)]
    [(s-lit _ (? string? s)) #:when (builtin-type? want 'rel) (rel-term c s)]
    [(s-list _ items) #:when (builtin-type? want 'list) (list-term c items want)]
    [(s-app _ (s-name _ f) _) #:when (and (not (local? c f)) (resolve f))
     (or (check-introduction c e want) (check-inferred c e ty))]
    [_ (check-inferred c e ty)]))

(define (builtin-type? v key) (match v [(vglob n _) (builtin? n key)] [_ #f]))

(define (check-inferred c e ty)
  (define-values (t ty2) (let-values ([(t ty) (infer c e)]) (insert c t ty)))
  (or (and (subtypes? c ty2 ty) t)
      (let ([picked (pick-case c ty2 #f)]) (and picked (subtypes? c picked ty) t))   ; a name alone: (words)
      (coerce-into c t (or (pick-case c ty2 #f) ty2) ty)
      (coerce c e t ty2 ty)
      (discharge c t ty2 ty)
      (let-values ([(from) (coercible-from c ty)] [(want found note) (show-both c ty ty2)])
        (oops "~s: expected ~s~a, found ~s~a" (unparse e) want
              (if (null? from) "" (format " (or ~a)" (string-join (map (λ (x) (format "~s" x)) from) ", ")))
              found note))))

;; The types a declared coercion makes a want from: an Argv is also written as a String, an Abs, a
;; (List String). Said where a want is not found, so the error says what would do.
(define (coercible-from c want)
  (match (force want)
    [(vglob n _)
     (remove-duplicates
      (for*/list ([f (reverse (coercions))]
                  [fty (in-value (force (instance-type f)))]
                  #:when (vpi? fty)
                  #:when (match (force (pi-codomain fty (vvar (ctx-level c)))) [(vglob m _) (eq? m n)] [_ #f]))
        (show c (vpi-dom fty))))]
    [_ '()]))

;; An application of a global is checked against the expected type: first the result type is
;; unified with it, then the arguments are checked in order, each against its domain. So the
;; expected type goes down into the arguments: (pair 2 refl) against (Σ Nat (λ (n) (≡ (+ n n) 4))).
;; → term, or #f if the result does not match (then inference gives the error).
(struct pending (vis meta value arg dom))     ; an argument waiting for the result to be unified

(define (check-introduction c e want)
  (match-define (s-app _ (s-name _ f) args) e)
  (when (and (not (privileged)) (core-reserved? f)) (oops "~a is reserved to the core" f))
  (define g (resolve f))
  (let loop ([kt (instance-type g)] [args args] [spine '()])
    (match (force kt)
      [(and p (vpi _ vis dom _ _)) #:when (or (eq? vis 'i) (pair? args))
       (define m (timeta (new-meta! #f #f)))
       (define mv (evaluate (ctx-env c) m))
       (if (eq? vis 'i)
           (loop (pi-codomain p mv) args (cons (pending 'i m #f #f #f) spine))
           (loop (pi-codomain p mv) (cdr args) (cons (pending 'e m mv (car args) dom) spine)))]
      [_ #:when (pair? args) #f]
      [result
       ;; the λs last: the other arguments may say the type of their argument, as the list in
       ;; (for-each (λ (f) …) fs)
       (define (elaborate! s)
         (define u (check c (pending-arg s) (pending-dom s)))
         (unless (unifies? c (pending-value s) (evaluate (ctx-env c) u))
           (oops "~s: inconsistent argument" (unparse e)))
         (cons s u))
       (and (subtypes? c result want)
            (let* ([explicit (filter (λ (s) (eq? (pending-vis s) 'e)) (reverse spine))]
                   [lams (filter (λ (s) (s-lam? (pending-arg s))) explicit)]
                   [us (append (map elaborate! (filter (λ (s) (not (s-lam? (pending-arg s)))) explicit))
                               (map elaborate! lams))])
              (for/fold ([t (tglob g)]) ([s (reverse spine)])
                (if (eq? (pending-vis s) 'i)
                    (tapp t (pending-meta s) 'i)
                    (tapp t (cdr (assq s us)) 'e)))))])))

;; (λ (x y) body) against a Π. An implicit Π gets an implicit λ by itself, as in Agda.
(define (check-lambda c xs body ty)
  (if (null? xs)
      (check c body ty)
      (match (force ty)
        [(and p (vpi x vis dom _ _))
         (define implicit? (eq? vis 'i))
         (define name (if implicit? '_ (car xs)))
         (define inner (check-lambda (bind-var c name dom) (if implicit? xs (cdr xs)) body
                                     (pi-codomain p (vvar (ctx-level c)))))
         (tlam (if implicit? x name) vis inner)]
        [_ (oops "λ: expected ~s, which is not a function" (show c ty))])))

;; --- literals read by their expected type ---

(define (literal-reader want)
  (match want [(vglob n _) (hash-ref literal-readers (builtin-key n) #f)] [_ #f]))

;; "1h30m" expected as a Duration: the reader gives the fields of its only constructor, auto the proofs.
(define (check-literal s want)
  (define fields ((literal-reader want) s))
  (unless fields (oops "«~a» is not a valid ~a" s (vglob-name want)))
  (define k (car (global-info (lookup (vglob-name want)))))
  (define holes (make-list (- (length (explicit-args k)) (length fields)) (s-auto #f)))
  (check empty-ctx (s-app #f (s-name #f (name-of k)) (append (map (λ (v) (s-lit #f v)) fields) holes)) want))

;; "bin/hello" expected as a Rel is a vector: (step (step here "bin") "hello").
(define (rel-term c s)
  (for/fold ([acc (tglob (builtin 'here))]) ([seg (string-split s "/")])
    (tapp (tapp (tglob (builtin 'step)) acc 'e) (check c (s-lit #f seg) (vglob (builtin 'segment) '())) 'e)))

;; (list a b) expected as a (List A): every element is checked against A.
(define (list-term c items want)
  (define a (car (car (vglob-spine want))))
  (define l (ctx-level c))
  (for/foldr ([acc (tapp (tglob (builtin 'nil)) (reify l a) 'i)]) ([x items])
    (tapp (tapp (tapp (tglob (builtin 'cons)) (reify l a) 'i) (check c x a) 'e) acc 'e)))

;; The literal stays, the type changes: if T has a constructor whose first field takes the value
;; and whose other fields are propositions, the value becomes (k value auto …). So "alpine"
;; expected as an Image is the pair (image "alpine" proof).
(define (coerce c e t ty2 ty)
  (match (force ty)
    [(vglob n '()) #:when (global-kind? n 'data)
     (for/or ([k (global-info (lookup n))]) (coerce-with c e t ty2 k n))]
    [_ #f]))

(define (coerce-with c e t ty2 k tname)
  (match (force (instance-type k))
    [(and kt (vpi _ 'e dom _ _))
     (and (unifies? c ty2 dom)
          (let loop ([tm (tapp (tglob k) t 'e)] [kt (force (pi-codomain kt (evaluate (ctx-env c) t)))])
            (match kt
              [(vpi _ _ dom _ _)
               (define p (force dom))
               (cond [(not (proposition? p (ctx-level c))) #f]
                     [(builtin-type? p 'empty)
                      (oops "«~a» is not a valid ~a" (if (s-lit? e) (s-lit-value e) (show c (evaluate (ctx-env c) t))) tname)]
                     [else (define proof (auto c p))
                           (loop (tapp tm proof 'e) (force (pi-codomain kt (evaluate (ctx-env c) proof))))])]
              [_ tm])))]
    [_ #f]))

;; A term that only waits for proofs, where what it gives after them is expected: auto gives them.
;; So (release targets) is a Release: that every target finds its place is checked, not written,
;; as for a literal (coerce). The shape is looked at first, so auto runs, and says what does not
;; hold, only where the proofs are all that is missing. → term, or #f
(define (discharge c t found want)
  (define (after-proofs ty l)                      ; what it gives after its proofs
    (match (force ty)
      [(and p (vpi _ 'e dom _ _)) #:when (proposition? dom l) (after-proofs (pi-codomain p (vvar l)) (+ l 1))]
      [v v]))
  (and (match (force found) [(vpi _ 'e dom _ _) (proposition? dom (ctx-level c))] [_ #f])
       (subtypes? c (after-proofs found (ctx-level c)) want)
       (let loop ([tm t] [ty (force found)])
         (match ty
           [(and p (vpi _ 'e dom _ _)) #:when (proposition? dom (ctx-level c))
            (define proof (auto c dom))
            (loop (tapp tm proof 'e) (force (pi-codomain p (evaluate (ctx-env c) proof))))]
           [_ (and (subtypes? c ty want) tm)]))))

;; A declared coercion f : A → B (coercion, define.rkt), where an A is found and a B expected:
;; (f t). The first that fits, newest first. One its module does not export, only where its name
;; could be written: a coercion
;; completes what is written, it does not give a vocabulary the module was not shown (run, in a
;; description that sees banco's processes but not how they are run). → term, or #f
(define (writable? f)
  (for/or ([n (in-hash-values (current-scope))]) (if (pair? n) (memq f n) (eq? f n))))
(define (coerce-into c t found want)
  (for/or ([f (coercions)])
    (define-values (ft fty) (insert c (tglob f) (instance-type f)))
    (match fty
      [(and p (vpi _ 'e dom _ _))
       (and (subtypes? c found dom)
            (subtypes? c (pi-codomain p (evaluate (ctx-env c) t)) want)
            (or (not (kept-coercion? f)) (writable? f))    ; last: it looks through the scope
            (tapp ft t 'e))]
      [_ #f])))

;; The explicit argument positions (levels) of a constructor, last first.
(define (explicit-args k)
  (let loop ([t (force (global-type (lookup k)))] [l 0] [acc '()])
    (match t
      [(vpi _ vis _ _ _) (loop (force (pi-codomain t (vvar l))) (+ l 1) (if (eq? vis 'e) (cons l acc) acc))]
      [_ acc])))

;; --- auto: proofs by computation ---

;; Decidable propositions are written (So (test? …)), which reduces to ⊤ or ⊥: auto is tt when
;; the expected type computes to ⊤, and refl when it is an equality. For inductive relations,
;; like (⊑ p q), it searches a proof by composing constructors. For a negation it refutes.
(define (auto c ty)
  (define v (force ty))
  (cond [(builtin-type? v 'unit) (tglob (builtin 'tt))]
        [(builtin-type? v 'eq) (check c (s-name #f (name-of (builtin 'refl))) ty)]
        [(builtin-type? v 'empty) (oops "auto: the proposition reduces to ⊥, not to true")]
        [(negated v) => (λ (a) (refutation c v a))]
        [else (define b (box #f))
              (or (parameterize ([blame b]) (search c v 32))
                  (oops "auto: no proof of ~s" (show c (or (unbox b) ty))))]))

;; (¬ A) is (→ A ⊥): → A, or #f.
(define (negated v)
  (match v
    [(vpi _ 'e dom _ _) (and (builtin-type? (force (pi-codomain v (vvar 0))) 'empty) dom)]
    [_ #f]))

;; A refutation is an auxiliary define by absurd patterns covering A; the definition's checks
;; (coverage, absurdity) verify it.
(define (refutation c v a)
  (unless (= (ctx-level c) 0) (oops "auto: refutation only on closed propositions"))
  (define pats (or (refute a 8) (oops "auto: no refutation of ~s" (show c a))))
  (define name (string->symbol (format "%auto~a" (fresh-number!))))
  (definer name (reify 0 v) (for/list ([p pats]) (clause #f (list p) #f)))
  (tglob name))

;; → the patterns covering ty with absurdities, or #f. A constructor ruled out by the indices is
;; not needed; a possible one must be ruled out by one of its refutable fields. A constructor is
;; named by identity (name-of), not by what the module that writes auto sees: a world may hide it.
(define (refute ty depth)
  (match (force ty)
    [(and v (vglob n _)) #:when (and (> depth 0) (global-kind? n 'data) (not (has-meta? (reify 0 v))))
     (let loop ([ks (global-info (lookup n))] [acc '()])
       (cond [(null? ks) (if (null? acc) (list '()) acc)]
             [else (define r (refute-constructor (car ks) v depth))
                   (and r (loop (cdr ks) (if (eq? r 'impossible) acc (append acc r))))]))]
    [_ #f]))

(define (refute-constructor k goal depth)
  (let loop ([kt (force (instance-type k))] [fields '()])
    (match kt
      [(vpi _ vis dom _ _)
       (define m (meta-value (new-meta! #f #f)))
       (loop (force (pi-codomain kt m)) (if (eq? vis 'e) (append fields (list dom)) fields))]
      [_
       (define r (with-handlers ([unify-failure? unify-failure-kind]) (unify 0 kt goal) 'ok))
       (cond [(eq? r 'conflict) 'impossible]
             [(not (eq? r 'ok)) #f]
             [else (for/or ([f fields] [i (in-naturals)])
                     (define ps (refute f (- depth 1)))
                     (and ps (for/list ([p ps])
                               (cons (name-of k) (for/list ([j (length fields)]) (if (= i j) p '_))))))])])))

;; The first failed goal under a conjunction (×), to say which part does not hold.
(define blame (make-parameter #f))

;; ponytail: bounded depth-first search, the first constructor that succeeds; enough for
;; structural relations like ⊑. Only on goals without metavariables, so failed attempts touch
;; only new metavariables.
(define (search c goal depth [conj #t])
  (match (force goal)
    [(and g (vglob n _)) #:when (and (> depth 0) (not (has-meta? (reify (ctx-level c) g))))
     (or (case (builtin-key n)
           [(unit) (tglob (builtin 'tt))]
           [(eq) (with-handlers ([exn:fail? (λ (_) #f)] [unify-failure? (λ (_) #f)])
                   (check c (s-name #f (name-of (builtin 'refl))) g))]
           [else (and (global-kind? n 'data)
                      (for/or ([k (global-info (lookup n))]) (try-constructor c k g depth conj)))])
         (begin (when (and conj (blame) (not (unbox (blame))) (not (memq (builtin-key n) '(sigma unit empty))))
                  (set-box! (blame) g))
                #f))]
    [_ #f]))

(define (try-constructor c k goal depth conj)
  (define sigma-pair? (builtin? (global-info (lookup k)) 'sigma))
  (let loop ([t (tglob k)] [kt (instance-type k)] [holes '()])
    (match (force kt)
      [(and p (vpi _ vis dom _ _))
       (define m (timeta (new-meta! #f #f)))
       (define mv (evaluate (ctx-env c) m))
       (loop (tapp t m vis) (pi-codomain p mv) (if (eq? vis 'e) (cons (cons mv dom) holes) holes))]
      [result
       (and (unifies? c result goal)
            (for/and ([h (reverse holes)])
              (or (not (vflex? (force (car h))))        ; already determined by the indices
                  (let ([u (search c (cdr h) (- depth 1) (and conj sigma-pair?))])
                    (and u (unifies? c (car h) (evaluate (ctx-env c) u))))))
            t)])))

;; --- match on a computed value ---

;; (match e clause …) on a computed value is an auxiliary define, f/matchN, that takes the
;; context and the scrutinees and does the cases; it goes through every define's checks.
;; The motive does not depend on the scrutinee: the cases refine neither the type nor the context.
;; The clauses do not call the define in progress: termination is checked define by define,
;; and a call inside the auxiliary would escape it.
(define defining (make-parameter '()))         ; the defines in progress, innermost first

(define (check-match c e want)
  (match-define (s-match _ scrutinees clauses) e)
  (for ([cl clauses] #:when (clause-body cl))
    (define called (findf (λ (d) (memq d (mentioned-names (clause-body cl)))) (defining)))
    (when called
      (oops "match on a computed value: it cannot call ~a, which is being defined; use match on the define's arguments" called)))
  (define l (ctx-level c))
  (define scrs (for/list ([x scrutinees]) (let-values ([(t ty) (infer c x)]) (cons t ty))))
  (define names (reverse (ctx-names c)))                        ; outermost first
  (define defs (filter (λ (d) (not (memq (car d) names))) (reverse (ctx-defs c))))
  (define binders (append (for/list ([x names] [a (reverse (ctx-types c))] [j (in-naturals)]) (list x (reify j a)))
                          (for/list ([d defs]) (list (car d) (reify l (caddr d))))))
  (define k (length binders))
  (define (type-with result)
    (define with-scrutinees
      (for/foldr ([acc result]) ([s scrs] [j (range (length scrs))]) (tpi '_ 'e (reify (+ k j) (cdr s)) acc)))
    (for/foldr ([acc with-scrutinees]) ([b binders]) (tpi (car b) 'e (cadr b) acc)))
  (define (result) (reify (+ k (length scrs)) want))
  (define pattern-names                         ; a name shadowed further on becomes _
    (let loop ([ns (map car binders)])
      (cond [(null? ns) '()]
            [(memq (car ns) (cdr ns)) (cons '_ (loop (cdr ns)))]
            [else (cons (car ns) (loop (cdr ns)))])))
  (define aux (string->symbol (format "~a/match~a" (if (pair? (defining)) (car (defining)) 'match) (fresh-number!))))
  ;; The result type not known yet (a λ given to bind): as in Lean, a clause's body gives it.
  ;; ponytail: only a type that does not depend on the context, from the first clause that gives one.
  (define probe (type-with (tglob (builtin 'unit))))
  (when (and (has-meta? (result)) (not (has-meta? probe)))
    (for/or ([cl clauses] #:when (clause-body cl))
      (clause-result probe (append pattern-names (clause-patterns cl)) (clause-body cl) want)))
  (define ty (type-with (result)))
  (when (has-meta? ty) (oops "match: the type of the scrutinee or of the result is not known yet; annotate it with the"))
  (definer aux ty (for/list ([cl clauses])
                    (clause (clause-loc cl) (append pattern-names (clause-patterns cl)) (clause-body cl))))
  (for/fold ([t (tglob aux)])
            ([a (append (for/list ([j l]) (tvar (- l 1 j)))
                        (for/list ([d defs]) (reify l (cadr d)))
                        (map car scrs))])
    (tapp t a 'e)))

;; --- signatures ---

;; In signatures only variable-shaped names quantify themselves: a letter, then digits (A, x, n2).
;; Any other free name is an unknown name: a Port without its module does not become any type.
(define (variable-shaped? x)
  (define cs (string->list (symbol->string x)))
  (and (pair? cs) (char-alphabetic? (car cs)) (andmap char-numeric? (cdr cs))))

(define (pattern-symbols pats)
  (append* (for/list ([p pats]) (cond [(symbol? p) (list p)] [(pair? p) (pattern-symbols (cdr p))] [else '()]))))

;; The free variables of a signature, in order of first occurrence.
(define (free-variables e)
  (define found '())
  (define (walk e bound)
    (match e
      [(s-name loc x)
       (unless (or (eq? x '_) (memq x bound) (memq x found) (resolve x) (path-literal? x))
         (if (variable-shaped? x) (set! found (cons x found)) (at loc (unknown-name x))))]
      [(s-lam _ xs body) (walk body (append xs bound))]
      [(s-let _ bs body) (walk body (for/fold ([bound bound]) ([b bs]) (walk (cdr b) bound) (cons (car b) bound)))]
      [(s-arrow _ bs result)
       (walk result (for/fold ([bound bound]) ([b bs]) (walk (binder-type b) bound) (cons (binder-name b) bound)))]
      [(s-app _ (s-name _ f) args) #:when (and (not (memq f bound)) (not (resolve f)) (pair? (qualified f)))
       (for ([a args]) (walk a bound))]           ; a short name: resolved from the type
      [(s-app _ head args) (walk head bound) (for ([a args]) (walk a bound))]
      [(s-the _ type x) (walk type bound) (walk x bound)]
      [(s-list _ items) (for ([x items]) (walk x bound))]
      [(s-named _ _ x) (walk x bound)]
      [(s-match _ scrs cls)
       (for ([s scrs]) (walk s bound))
       (for ([cl cls] #:when (clause-body cl))
         (walk (clause-body cl) (append (pattern-symbols (clause-patterns cl)) bound)))]
      [_ (void)]))
  (walk e '())
  (reverse found))

;; A signature becomes a closed term: its free variables are implicit arguments. If the type of
;; one stays unknown it is generalized: (≡ x x) becomes (∀ ((x:type Type) (x x:type)) (≡ x x)).
(define (elaborate-signature e)
  (parameterize ([in-signature #t]) (elaborate-signature* e)))
(define (elaborate-signature* e)
  (let retry ([generalized '()])                 ; (x . x:type), for the variables to generalize
    (define opened '())                          ; (x . meta) for the types still unknown
    (define t
      (let go ([c empty-ctx] [vs (append (map cdr generalized) (free-variables e))])
        (if (null? vs)
            (let-values ([(t _) (check-type c e)]) t)
            (let* ([x (car vs)]
                   [a (cond [(memq x (map cdr generalized)) (ttype (fresh-level))]
                            [(assq x generalized) => (λ (p) (let-values ([(t _) (check-type c (s-name #f (cdr p)))]) t))]
                            [else (define m (new-meta! x #f))
                                  (set! opened (cons (cons x m) opened))
                                  (timeta m)])])
              (tpi x 'i a (go (bind-var c x (evaluate (ctx-env c) a)) (cdr vs)))))))
    (define unsolved (filter (λ (p) (not (meta-solution (cdr p)))) opened))
    (if (null? unsolved)
        (zonked 0 '() t)
        (retry (append generalized
                       (for/list ([p unsolved]) (cons (car p) (string->symbol (format "~a:type" (car p))))))))))

;; --- zonking: substitutes the solved metavariables ---

(define (zonk l env t)
  (match t
    [(or (tmeta _) (timeta _)) (reify l (evaluate env t))]
    [(tapp f u i) (tapp (zonk l env f) (zonk l env u) i)]
    [(tlam x i body) (tlam x i (zonk (+ l 1) (cons (vvar l) env) body))]
    [(tpi x i a b) (tpi x i (zonk l env a) (zonk (+ l 1) (cons (vvar l) env) b))]
    [(tann e ty) (tann (zonk l env e) (zonk l env ty))]
    [_ t]))

(define (has-meta? t)
  (match t
    [(or (tmeta _) (timeta _)) #t]
    [(tapp f u _) (or (has-meta? f) (has-meta? u))]
    [(tlam _ _ body) (has-meta? body)]
    [(tpi _ _ a b) (or (has-meta? a) (has-meta? b))]
    [(tann e ty) (or (has-meta? e) (has-meta? ty))]
    [_ #f]))

;; A hole leaves metavariables: the clause is skipped, and its TODO reported with the others.
(struct todo-pending ())

(define (zonked l env t)
  (define z (zonk l env t))
  (when (and (todos) (pair? (unbox (todos)))) (raise (todo-pending)))
  (when (has-meta? z) (oops "cannot infer the implicit arguments in ~s" (term->sexp '() z)))
  z)

(define (spine-of t)                             ; → (values head arguments)
  (let loop ([t t] [args '()])
    (match t
      [(tapp f u _) (loop f (cons u args))]
      [_ (values t args)])))

;; --- TODO, as in Pie: a hole in a define's body ---

;; Completion asks for the goal at a TODO (banco's Tab, banco/ARCHITECTURE.md R2): with goal-probe
;; on, the first hole raises its context and type, and elaboration stops there.
(define goal-probe (make-parameter #f))
(struct goal-found (ctx type))

;; Whether thunk elaborates, leaving no trace: metavariables and levels as they were (Tab tries
;; each name against the goal).
(define (fits? thunk)
  (define levels (levels-snapshot))
  (define metas (metas-snapshot))
  (begin0 (with-handlers ([unify-failure? (λ (_) #f)] [exn:fail:bottega? (λ (_) #f)]) (thunk) #t)
    (levels-restore! levels)
    (metas-restore! metas)))

;; The checker collects the goal and context of every hole of the define and rejects it with
;; them: a hole is never a postulate. The message is written at the end, when unification has
;; solved what it could.
(define todos (make-parameter #f))              ; box of message thunks, for the define being checked

(define (hole! c ty)
  (when (goal-probe) (raise (goal-found c ty)))
  (unless (todos) (oops "TODO goes in the body of a define"))
  (define p (here))
  (set-box! (todos) (cons (λ () (todo-message p c ty)) (unbox (todos))))
  (timeta (new-meta! 'TODO #f)))

(define (todo-message p c ty)
  (define l (ctx-level c))
  (define names (ctx-names c))
  (define hypotheses
    (for/list ([i (reverse (range l))]
               #:unless (string-prefix? (symbol->string (list-ref names i)) "%"))
      (format "  ~a : ~s" (list-ref names i)
              (term->sexp (list-tail names (+ i 1)) (reify (- l i 1) (list-ref (ctx-types c) i))))))
  (define definitions
    (for/list ([d (reverse (ctx-defs c))])
      (format "  ~a = ~s : ~s" (car d) (show c (cadr d)) (show c (caddr d)))))
  (string-append (if p (string-append (srcloc->string p) ": ") "")
                 "TODO"
                 (apply string-append (map (λ (h) (string-append "\n" h)) (append hypotheses definitions)))
                 "\n  ──────────\n  "
                 (format "~s" (show c ty))))

(define (flush-todos!)
  (define messages (map (λ (k) (k)) (reverse (unbox (todos)))))
  (unless (null? messages)
    (raise (exn:fail:bottega (string-join messages "\n") (current-continuation-marks) #f))))
