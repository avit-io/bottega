#lang racket/base
;; Universe levels: trusted, with the kernel (PRINCIPLES.md L3).
;; A level is a natural, or (lvar id k): a level variable plus k. A bare Type in a signature is
;; a variable, so a global is polymorphic in its levels; terms do not carry the instance, the
;; checker finds one at every use (as Coq does for its universes). Universes are cumulative:
;; Type i is in Type j when i ≤ j.
;;
;; A constraint is x + k ≤ y + j, kept as val(x) - val(y) ≤ j - k, between variables and zero.
;; The constraints of the declaration being checked live in its store; they are satisfiable iff
;; the difference graph has no negative cycle. At the end of a declaration the constraints that
;; bind the variables of a global's type become its scheme, renamed afresh at every use.
;; A new constraint is checked by a shortest-path search from one of its ends (Bellman-Ford with
;; a queue): only the variables it reaches are visited.

(require racket/match racket/list data/queue "state.rkt" "term.rkt")
(provide (struct-out lvar) fresh-level level-succ level-max level≤! level=!
         new-level-store current-levels levels-snapshot levels-restore!
         term-levels rename-levels project instantiate-scheme)

(struct lvar (id k) #:transparent)

(define (atom l) (if (lvar? l) (lvar-id l) 'zero))
(define (off l) (if (lvar? l) (lvar-k l) l))

(define (fresh-level) (lvar (fresh-number!) 0))
(define (level-succ l) (if (lvar? l) (lvar (lvar-id l) (+ 1 (lvar-k l))) (+ l 1)))

;; The store: the graph, y → (x → c) for the tightest val(x) - val(y) ≤ c.
(define (new-level-store) (box (hash)))
(define current-levels (make-parameter (new-level-store)))
(define (levels-snapshot) (unbox (current-levels)))
(define (levels-restore! s) (set-box! (current-levels) s))

;; Shortest distances from s: an edge y → x of weight c for every val(x) - val(y) ≤ c, and
;; x → zero of weight 0 (every level is ≥ 0). The graph has no negative cycle. → node → distance
(define (distances g s)
  (define dist (make-hasheqv (list (cons s 0))))
  (define queued (make-hasheqv (list (cons s #t))))
  (define queue (make-queue))
  (enqueue! queue s)
  (define (relax! x d)
    (when (< d (hash-ref dist x +inf.0))
      (hash-set! dist x d)
      (unless (hash-ref queued x #f) (hash-set! queued x #t) (enqueue! queue x))))
  (let loop ()
    (unless (queue-empty? queue)
      (define n (dequeue! queue))
      (hash-remove! queued n)
      (define d (hash-ref dist n))
      (define out (hash-ref g n (hash)))
      (for ([(x c) (in-hash out)]) (relax! x (+ d (if (and (eq? x 'zero) (not (eq? n 'zero))) (min 0 c) c))))
      (unless (or (eq? n 'zero) (hash-has-key? out 'zero)) (relax! 'zero d))
      (loop)))
  dist)

(define (edge g x y) (hash-ref (hash-ref g y (hash)) x +inf.0))
(define (with-edge g x y c) (hash-set g y (hash-set (hash-ref g y (hash)) x c)))

;; Adds val(x) - val(y) ≤ c. → #f, and the store unchanged, if it makes the constraints unsatisfiable.
(define (add! x y c [checked? #t])
  (define g (unbox (current-levels)))
  (cond [(eq? x y) (>= c 0)]
        [(and (eq? x 'zero) (>= c 0)) #t]                           ; 0 ≤ val(y) + c
        [(<= (edge g x y) c) #t]
        [(and checked? (< (+ (hash-ref (distances g x) y +inf.0) c) 0)) #f]   ; a negative cycle through it
        [else (set-box! (current-levels) (with-edge g x y c)) #t]))

;; a ≤ b. → #f if it cannot hold.
(define (level≤! a b) (add! (atom a) (atom b) (- (off b) (off a))))

(define (level=! a b)
  (define s (levels-snapshot))
  (or (and (level≤! a b) (level≤! b a))
      (begin (levels-restore! s) #f)))

;; The least level above a and b. With cumulativity a fresh variable above both is enough.
(define (level-max a b)
  (cond [(and (exact-integer? a) (exact-integer? b)) (max a b)]
        [(and (eq? (atom a) (atom b)) (<= (off a) (off b))) b]
        [(and (eq? (atom a) (atom b))) a]
        [(and (exact-integer? a) (<= a (off b))) b]
        [(and (exact-integer? b) (<= b (off a))) a]
        [else (define m (fresh-level)) (level≤! a m) (level≤! b m) m]))

;; --- schemes ---

;; The level variables of a term, in order.
(define (term-levels t)
  (define found '())
  (let walk ([t t])
    (match t
      [(ttype (lvar id _)) (unless (memv id found) (set! found (cons id found)))]
      [(tapp f u _) (walk f) (walk u)]
      [(tlam _ _ b) (walk b)]
      [(tpi _ _ a b) (walk a) (walk b)]
      [(tann e ty) (walk e) (walk ty)]
      [_ (void)]))
  (reverse found))

(define (rename-levels t ren)                     ; ren: id → id
  (let walk ([t t])
    (match t
      [(ttype (lvar id k)) (ttype (lvar (hash-ref ren id id) k))]
      [(tapp f u i) (tapp (walk f) (walk u) i)]
      [(tlam x i b) (tlam x i (walk b))]
      [(tpi x i a b) (tpi x i (walk a) (walk b))]
      [(tann e ty) (tann (walk e) (walk ty))]
      [_ t])))

;; What the store says about the variables vs: → constraints (x y c) among vs and zero.
(define (project vs)
  (define g (unbox (current-levels)))
  (define nodes (cons 'zero vs))
  (for*/list ([y nodes]
              [dist (in-value (distances g y))]
              [x nodes]
              #:unless (eq? x y)
              #:when (hash-ref dist x #f)
              #:unless (and (eq? x 'zero) (>= (hash-ref dist x) 0)))
    (list x y (hash-ref dist x))))

;; Fresh variables for vs, with the scheme's constraints. → id → fresh id
(define (instantiate-scheme vs constraints)
  (define ren (for/hasheqv ([v vs]) (values v (fresh-number!))))
  (define (r x) (if (eq? x 'zero) x (hash-ref ren x)))
  (for ([c constraints]) (add! (r (car c)) (r (cadr c)) (caddr c) #f))   ; fresh: consistent as they are
  ren)
