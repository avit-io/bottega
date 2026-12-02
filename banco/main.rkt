#lang racket/base
;; banco: the prompt and the executor (banco/IDEA.md). A line is a bottega term: it is checked,
;; computed into a value, and only if that value is a plan (Cmd, or a Proc) does the executor
;; touch the world. Every realization ends in an Outcome, never in an exception.
;;   racket banco/main.rkt          the prompt, in Ocra Scura
;;   ,plan e   the plan of e, without running it      ,type e   its type      ,quit
;; At the prompt a call to a name that is not in scope but is a program, (git "status"), is
;; (run (exec "git" (list "status"))).
;; ponytail: the programs come from PATH; inside a ponteggio place they will be the landing's tools (P5).
;; ponytail: the session is not saved yet (step 4); the line is not coloured as it is typed (needs a line editor).

(require racket/match racket/list racket/string racket/port racket/pretty
         bottega/check bottega/core/state bottega/core/surface bottega/core/elab
         bottega/core/eval bottega/core/print bottega/core/term
         (only-in affresco/ocra colors))
(provide call-with-session eval-line)

;; --- Ocra Scura, from the one source ---

(define color? (make-parameter (and (terminal-port? (current-output-port)) (not (getenv "NO_COLOR")))))

(define (paint role s #:italic [italic? #f] #:bold [bold? #f])
  (define hex (caddr (assq role colors)))
  (define (ch i) (string->number (substring hex i (+ i 2)) 16))
  (if (color?)
      (format "\e[~a~a38;2;~a;~a;~am~a\e[0m" (if bold? "1;" "") (if italic? "3;" "") (ch 1) (ch 3) (ch 5) s)
      s))

(define (show-term v) (term->sexp '() (reify 0 v)))
(define (pretty d) (string-trim (with-output-to-string (λ () (pretty-write d))) #:left? #f))

;; --- the session: one scope, line after line ---

(define loaded (make-parameter #f))
(define pending (make-parameter #f))        ; box: claims waiting for their define
(define names (make-parameter #f))          ; the library's names, as the checker knows them

(define (call-with-session thunk)
  (with-fresh-state
   (λ ()
     (parameterize ([loaded (make-hash)] [pending (box '())])
       (check-forms #f (list (datum->syntax #f '(require banco/lib/cmd))) (loaded))
       (parameterize ([names (for/hasheq ([n '(Cmd Proc Out ret run bind then attempt exec into done failed exited missing out)])
                               (values n (resolve n)))])
         (thunk))))))

(define (N x) (hash-ref (names) x))

;; (git "status") → (run (exec "git" (list "status"))), for a head that is a program and not a name.
;; The binders of λ, claim, define, data and record are left alone.
(define (program? x)
  (and (symbol? x) (not (scope-ref x)) (find-executable-path (symbol->string x)) #t))

;; Inside into a program is a Proc, a piece of the pipe; everywhere else it is a Cmd Out.
(define (rewrite d #:proc [proc? #f])
  (match d
    [(list* (and h (or 'λ 'lambda 'claim 'define 'data 'record)) binder rest) (list* h binder (map rewrite rest))]
    [(list 'into a b) `(into ,(rewrite a #:proc #t) ,(rewrite b #:proc #t))]
    [(cons (? program? p) args)
     (define e `(exec ,(symbol->string p) (list ,@(map rewrite args))))
     (if proc? e `(run ,e))]
    [(? list?) (map rewrite d)]
    [_ d]))

;; One form read from the prompt. → nothing; it prints.
(define (eval-line stx)
  (define d (rewrite (syntax->datum stx)))
  (define form (datum->syntax #f d stx))
  (with-handlers ([exn:fail:bottega? (λ (e) (set-box! (pending) '()) (fail-line (exn-message e)))])
    (match d
      [(list 'claim _ _) (set-box! (pending) (append (unbox (pending)) (list form)))]
      [(cons (or 'define 'data 'record 'require) _)
       (define forms (append (unbox (pending)) (list form)))
       (set-box! (pending) '())
       (check-forms #f forms (loaded) #:prelude #f)
       (printf "~a ~a\n" (paint 'terraverde "✓") (declared d))]
      [_ (evaluate-line form)])))

(define (declared d)
  (match d
    [(list* _ (cons name _) _) name]
    [(list* _ (? symbol? name) _) name]
    [_ (car d)]))

(define (fail-line msg) (printf "~a ~a\n" (paint 'cinabro "✗") (paint 'cinabro msg)))

;; → (values the value, its type), both values of the checker.
(define (compute form)
  (define-values (t ty) (infer empty-ctx (parse-expr form)))
  (values (evaluate '() (zonked 0 '() t)) (force ty)))

(define (head v) (match (force v) [(vglob n _) n] [_ #f]))
(define (explicit v) (match (force v) [(vglob _ sp) (for/list ([a sp] #:when (eq? (cdr a) 'e)) (car a))] [_ '()]))
(define (implicit v) (match (force v) [(vglob _ sp) (for/list ([a sp] #:when (eq? (cdr a) 'i)) (car a))] [_ '()]))

(define (evaluate-line form)
  (define-values (v ty) (compute form))
  (cond
    [(eq? (head ty) (N 'Proc)) (report (realize (mk (N 'run) v) #t) #f)]
    [(eq? (head ty) (N 'Cmd))
     (define a (car (explicit ty)))
     (report (realize v #t) (and (not (eq? (head a) (N 'Out))) a))]
    [else (print-value v ty)]))

(define (mk c . args) (vglob c (for/list ([a args]) (cons a 'e))))

(define (print-value v ty)
  (printf "~a ~a ~a\n" (paint 'syn-value (pretty (show-term v))) (paint 'ink-muted ":")
          (paint 'syn-type (pretty (show-term ty)) #:italic #t)))

;; The prompt always handles the outcome, both cases.
(define (report outcome type-or-silent)
  (match outcome
    [(cons 'done v) (when type-or-silent (print-value v type-or-silent))]
    [(cons 'failed f) (fail-line (failure-text f))]))

(define (failure-text f)
  (define as (explicit f))
  (cond
    [(eq? (head f) (N 'exited))
     (format "~a: exit ~a" (vstr-s (force (cadr as))) (vnum-n (force (car as))))]
    [(eq? (head f) (N 'missing)) (format "~a: no such program" (vstr-s (force (car as))))]
    [else (format "~s" (show-term f))]))

;; --- the executor: the only piece that touches the world ---

;; tty?: nobody reads this step's output, so it goes to the terminal.
;; → (cons 'done value) or (cons 'failed failure), values of the checker.
(define (realize v tty?)
  (define as (explicit v))
  (define h (head v))
  (cond
    [(eq? h (N 'ret)) (cons 'done (car as))]
    [(eq? h (N 'run)) (run-proc (car as) tty?)]
    [(eq? h (N 'bind))
     (match (realize (car as) #f)
       [(cons 'done x) (realize (apply-value (cadr as) x 'e) tty?)]
       [failed failed])]
    [(eq? h (N 'then))
     (match (realize (car as) tty?)
       [(cons 'done _) (realize (cadr as) tty?)]
       [failed failed])]
    [(eq? h (N 'attempt))
     (define A (car (implicit v)))
     (define (outcome c x) (vglob (N c) (list (cons A 'i) (cons x 'e))))
     (match (realize (car as) tty?)
       [(cons 'done x) (cons 'done (outcome 'done x))]
       [(cons 'failed f) (cons 'done (outcome 'failed f))])]
    [else (raise (exn:fail:bottega (format "not a plan: ~s" (show-term v)) (current-continuation-marks) #f))]))

(define (strings v)                             ; a List String, as Racket strings
  (if (eq? (head v) (builtin 'cons))
      (let ([as (explicit v)]) (cons (vstr-s (force (car as))) (strings (cadr as))))
      '()))

(define (pipeline p)                            ; a Proc → ((program arg …) …)
  (define as (explicit p))
  (if (eq? (head p) (N 'exec))
      (list (cons (vstr-s (force (car as))) (strings (cadr as))))
      (append (pipeline (car as)) (pipeline (cadr as)))))

(define (file-stream? p) (and (file-stream-port? p) p))

(define (run-proc p tty?)
  (define steps (pipeline p))
  (define missing (for/first ([s steps] #:unless (find-executable-path (car s))) (car s)))
  (if missing
      (cons 'failed (mk (N 'missing) (vstr missing)))
      (spawn steps tty?)))

;; Each step's stdout is the next one's stdin. The last one writes to the terminal (tty?) or is
;; captured. stderr always goes to the terminal. Like pipefail: the last code ≠ 0 is the outcome.
(define (spawn steps tty?)
  (define err (file-stream? (current-error-port)))
  (define out (and tty? (file-stream? (current-output-port))))
  (define-values (procs last-out)
    (for/fold ([procs '()] [in (and tty? (file-stream? (current-input-port)))])
              ([s steps] [i (in-naturals 1)])
      (define last? (= i (length steps)))
      (define-values (sp o w e)
        (apply subprocess (if last? out #f) in err (find-executable-path (car s)) (cdr s)))
      (when w (close-output-port w))
      (when (and in (not (eq? in (current-input-port)))) (close-input-port in))
      (when e (thread (λ () (copy-port e (current-error-port)) (close-input-port e))))
      (values (cons sp procs) o)))
  (define text (if last-out (begin0 (port->string last-out) (close-input-port last-out)) ""))
  (when (and tty? last-out) (write-string text))   ; the terminal was not a file stream: copy
  (define code (for/fold ([c 0]) ([sp (reverse procs)])
                 (subprocess-wait sp)
                 (let ([x (subprocess-status sp)]) (if (zero? x) c x))))
  (if (zero? code)
      (cons 'done (mk (N 'out) (vnum 0) (vstr (if tty? "" text))))
      (cons 'failed (mk (N 'exited) (vnum code) (vstr (string-join (map (λ (s) (string-join s " ")) steps) " | "))))))

;; --- the prompt ---

(define (prompt)
  (define-values (_ name __) (split-path (current-directory)))
  (printf "~a ~a " (paint 'ink-muted (format "[~a]" (if (path? name) (path->string name) "/")))
          (paint 'ocra "banco>" #:bold #t))
  (flush-output))

(define (repl)
  (define in (current-input-port))
  (port-count-lines! in)
  (let loop ()
    (prompt)
    (define stx (with-handlers ([exn:fail:read? (λ (e) (fail-line (exn-message e)) #f)]) (read-syntax 'banco in)))
    (cond
      [(eof-object? stx) (newline)]
      [(not stx) (loop)]
      [else
       (match (syntax->datum stx)
         [(list 'unquote 'quit) (void)]
         [(list 'unquote (and cmd (or 'plan 'type)))
          (define e (read-syntax 'banco in))
          (unless (eof-object? e)
            (with-handlers ([exn:fail:bottega? (λ (x) (fail-line (exn-message x)))])
              (define-values (v ty) (compute (datum->syntax #f (rewrite (syntax->datum e)) e)))
              (displayln (if (eq? cmd 'plan) (pretty (show-term v)) (paint 'syn-type (pretty (show-term ty)) #:italic #t)))))
          (loop)]
         [_ (eval-line stx) (loop)])])))

(module+ main
  (call-with-session repl))
