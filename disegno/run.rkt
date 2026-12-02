#lang racket/base
;; The three moments of a disegno program, Zuccari's: the inner design (check: types and
;; theorems), the outer design (plan: the GraphQL, one per outcome of the branches), the work
;; (run: the execution on Dagger). A program's main submodule calls main-program.
;;   racket prog.rkt [check|plan|run]    default: run under a Dagger session, plan otherwise
;;
;; main is a plan of the common kind (bottega/lib/plan.rkt), and run is the common apply of it
;; (PRINCIPLES.md L4): the same as a line of banco that uses it. Disegno is only the handler of two
;; lines of the table of primitives, (effect e) and (observation o): it turns the description into
;; GraphQL and sends it, live; dry (plan), it prints it, and answers each observation both ways.

(require racket/match racket/list racket/path racket/port racket/string
         bottega/check bottega/core/state bottega/core/eval bottega/core/term bottega/apply
         "plan.rkt" "graphql.rkt" "session.rkt")
(provide main-program plan-text)

(define (main-program file)
  (define args (vector->list (current-command-line-arguments)))
  (define mode (match args
                 ['() (if (session?) 'run 'plan)]
                 [(list (and m (or "check" "plan" "run"))) (string->symbol m)]
                 [_ (eprintf "usage: racket program.rkt [check|plan|run]\n") (exit 2)]))
  (with-handlers ([exn:fail:bottega? (λ (e) (eprintf "~a\n" (exn-message e)) (exit 1))])
    (parameterize ([program-dir (path-only (simplify-path (path->complete-path file)))])
      (call-with-checked-file file
        (λ ()
          (with-plan
            (λ ()
              (case mode
                [(check) (displayln "checked: types and theorems")]
                [(plan) (print-plans (all-plans 'main))]
                [(run) (match (apply-plan (entry-value 'main) #t)
                         [(cons 'done _) (void)]
                         [(cons 'failed f) (eprintf "✗ ~a\n" (show-term f)) (exit 1)])]))))))))

;; For each outcome of the branches: the observations taken, and the outputs in order.
(define (print-plans plans)
  (for ([p plans] [i (in-naturals)])
    (when (> i 0) (newline))
    (for ([ev (cdr p)])
      (match ev
        [(list 'if ch b) (printf "# if ~a → ~a\n" (chain->graphql ch) (if b "true" "false"))]
        [(list 'otherwise) (displayln "# if something before fails:")]
        [(list 'fails msg) (printf "# fails: ~a\n" msg)]
        [(list 'output ch) (displayln (chain->graphql ch))]))))

;; Every outcome of the branches, dry: the common apply, with each observation answered from
;; prefix (then #t), again and again until every answer has been tried.
;; → ((taken . events) …), events (if chain bool), (output chain), (fails message), (otherwise).
(define answers (make-parameter #f))              ; dry: a procedure, the chain of an observation → bool

(define (all-plans entry)
  (let explore ([prefix '()])
    (define taken '())
    (define events '())
    (define (emit ev) (set! events (cons ev events)))
    (parameterize ([answers (λ (ch)
                              (define b (if (< (length taken) (length prefix)) (list-ref prefix (length taken)) #t))
                              (set! taken (append taken (list (cons ch b))))
                              (emit (list 'if ch b))
                              b)])
      (dry (λ () (apply-plan (entry-value entry) #f)) #:trace emit))
    (cons (cons taken (reverse events))
          (append* (for/list ([i (reverse (range (length taken)))] #:when (>= i (length prefix)))
                     (explore (append (map cdr (take taken i)) '(#f))))))))

;; --- the handlers of disegno's lines ---
;; Live: objects resolve to IDs, observations to booleans (an exit code is true if 0), and every
;; effect runs when it is reached. An engine error is a failure, not an exception (B3).

(define (resolve-live ch) (query (format "{ ~a }" (chain->graphql (append ch '((id)))))))

(define tt (λ () (vglob (builtin 'tt) '())))

(define (live thunk)
  (cond
    [(not (open-session!)) (cons 'failed (failure 'refused "no Dagger session: dagger is not in PATH, or the engine did not start"))]
    [else
     (with-handlers ([exn:engine? (λ (e) (define x (exn:engine-extensions e))
                                    (cons 'failed (failure 'exited (hash-ref x 'exitCode 1) (exn-message e))))]
                     [exn:fail:bottega? (λ (e) (cons 'failed (failure 'refused (exn-message e))))])
       (parameterize ([read-secret (λ (ch) (timed "reading a secret" (λ () (query (format "{ ~a }" (chain->graphql ch))))))]
                      [run-id (or (run-id*) (number->string (current-milliseconds)))])
         (cons 'done (thunk))))]))
(define run-id* (make-parameter #f))

(define (described r) (car (explicit r)))         ; (effect e), (observation o) → e, o

(register-request! 'effect
  (λ (r _tty?)
    (live (λ ()
            (define ch (effect-chain (described r) resolve-live))
            (define t (timed (outcome ch) (λ () (query (format "{ ~a }" (chain->graphql ch)))) #:seconds #t))
            (printf "✓ ~a  ~as\n" (outcome ch) t)
            (tt))))
  (λ (r _tty?)
    (trace! (list 'output (effect-chain (described r) resolve-dry)))
    (cons 'done (tt))))

(register-request! 'observation
  (λ (r _tty?)
    (live (λ ()
            (define ch (chain (described r) resolve-live))
            (define b (match (timed (command ch) (λ () (query (format "{ ~a }" (chain->graphql ch)))))
                        [(? boolean? b) b]
                        [(? number? n) (= n 0)]
                        [x (oops "observation not boolean: ~s" x)]))
            (printf "↳ ~a → ~a\n" (command ch) (if b "yes" "no"))
            (vglob (builtin (if b 'true 'false)) '()))))
  (λ (r _tty?)
    (define ask (or (answers) (λ (_) #t)))
    (cons 'done (vglob (builtin (if (ask (chain (described r) resolve-dry)) 'true 'false)) '()))))

;; Runs thunk; on an engine error prints ✗ what, the exit code and the last lines of stderr.
;; → the result, or with #:seconds the time it took.
(define (timed what thunk #:seconds [seconds? #f])
  (define t0 (current-inexact-milliseconds))
  (define r (with-handlers ([exn:engine? (λ (e) (report-failure what e) (raise e))]) (thunk)))
  (if seconds? (/ (round (/ (- (current-inexact-milliseconds) t0) 100)) 10.) r))

(define (report-failure what e)
  (define x (exn:engine-extensions e))
  (printf "✗ ~a~a\n" what (let ([c (hash-ref x 'exitCode #f)]) (if c (format "  exit ~a" c) "")))
  (define lines (string-split (hash-ref x 'stderr "") "\n"))
  (for ([l (take-right lines (min 20 (length lines)))]) (printf "  │ ~a\n" l)))

(define (command ch)                              ; the last command of a chain
  (match (filter (λ (f) (eq? (car f) 'withExec)) ch)
    ['() (chain->graphql (list (last ch)))]
    [es (string-join (map (λ (a) (if (string? a) a (format "~a" a))) (cadr (assq 'args (cdr (last es))))) " ")]))

(define (outcome ch)                              ; what an output did, in words
  (match (last ch)
    [(list 'export (list 'path p) _) (format "exported ~a" p)]
    [(list 'publish (list 'address a)) (format "published ~a" a)]
    [_ (command ch)]))

;; The dry plan of a program, as text: what `racket prog.rkt plan` prints.
(define (plan-text file)
  (parameterize ([program-dir (path-only (simplify-path (path->complete-path file)))])
    (call-with-checked-file file (λ () (with-plan (λ () (with-output-to-string (λ () (print-plans (all-plans 'main))))))))))
