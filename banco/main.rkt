#lang racket/base
;; banco: the prompt, and the world of processes (banco/IDEA.md). A line is a bottega term: it is
;; checked, computed into a value, and only if that value is a plan (Cmd, or a Proc) does apply
;; (bottega/apply.rkt) touch the world. Every run ends in an Outcome, never in an exception.
;;   racket banco/main.rkt          the prompt, in Ocra Scura
;;   ,plan e   the plan of e, without running it      ,type e   its type      ,quit
;; At the prompt a call to a name that is not in scope but is a program, (git "status"), is
;; (run (exec "git" (list "status"))).
;; ponytail: the programs come from PATH; inside a ponteggio place they will be the landing's tools (P5).
;; ponytail: the line is coloured as Racket (expeditor), not yet by what it does (Ocra roles, after the check).

(require racket/match racket/list racket/string racket/port racket/pretty bottega/apply disegno/run
         bottega/check bottega/core/state bottega/core/surface bottega/core/elab
         bottega/core/eval bottega/core/print bottega/core/term bottega/core/kernel json
         (only-in affresco/ocra colors) expeditor racket/file)
(provide call-with-session eval-line check-session replay)

;; --- Ocra Scura, from the one source ---

;; Decided at every print, on the port being written: a string port (a test) or a pipe gets no colour,
;; even when banco was started on a terminal or a pseudo-terminal (the Nix sandbox is one).
(define (color?) (and (terminal-port? (current-output-port)) (not (getenv "NO_COLOR"))))

(define (paint role s #:italic [italic? #f] #:bold [bold? #f])
  (define hex (caddr (assq role colors)))
  (define (ch i) (string->number (substring hex i (+ i 2)) 16))
  (if (color?)
      (format "\e[~a~a38;2;~a;~a;~am~a\e[0m" (if bold? "1;" "") (if italic? "3;" "") (ch 1) (ch 3) (ch 5) s)
      s))

;; --- the session: one scope, line after line ---

(define loaded (make-parameter #f))
(define pending (make-parameter #f))        ; box: claims waiting for their define
(define names (make-parameter #f))          ; banco's world's names, as the checker knows them

(define (call-with-session thunk)
  (with-fresh-state
   (λ ()
     (parameterize ([loaded (make-hash)] [pending (box '())])
       (current-languages (list "bottega" "disegno"))   ; a line may require a disegno module, and run it
       (check-forms #f (list (datum->syntax #f '(require bottega/lib/plan banco/lib/cmd))) (loaded))
       (parameterize ([names (for/hasheq ([n '(Proc Out Chdir exec into out)]) (values n (resolve n)))])
         (with-plan thunk))))))

(define (N x) (hash-ref (names) x))

;; (git "status") → (run (exec "git" (list "status"))), for a head that is a program and not a name.
;; A call that gives a disegno Export, (build (host ".")), → (the (Cmd ⊤) (ask (build …))): a step
;; of the plan that disegno answers (B6: the type says who runs it, nobody writes it).
;; (host "dir") → the host directory dir, from here: the one way a line reads the host for Dagger.
;; The binders of λ, claim, define, data and record are left alone.
(define (core-name? x) (and (symbol? x) (regexp-match? #rx"^%" (symbol->string x))))

(define (program? x)
  (and (symbol? x) (not (scope-ref x)) (find-executable-path (symbol->string x)) #t))

(define (gives-export? x)                       ; a name in scope whose type ends in an Export
  (define g (and (symbol? x) (scope-ref x)))
  (define gl (and g (not (core-name? g)) (lookup g)))
  (and gl (global-type gl)
       (let loop ([t (force (global-type gl))] [l 0])
         (match t
           [(vpi _ _ _ _ _) (loop (force (pi-codomain t (vvar l))) (+ l 1))]
           [_ (export-type? t)]))))

(define (hosts d)                               ; (host "dir") → (%host-dir "/abs/dir")
  (match d
    [(list 'host (? string? p)) `(%host-dir ,(path->string (simplify-path (path->complete-path (expand-user-path p)))))]
    [(? list?) (map hosts d)]
    [_ d]))

(define (reserved d)                            ; a % name written by hand is refused: only (host …) makes one
  (match d
    [(? symbol?) (and (core-name? d) d)]
    [(? list?) (ormap reserved d)]
    [_ #f]))

;; A line as written → the line the checker sees. A % name written by hand stops it here.
(define (prepare written)
  (let ([r (reserved written)]) (when r (oops "~a is reserved to the core" r)))
  (hosts (rewrite written)))

;; Inside into a program is a Proc, a piece of the pipe; everywhere else it is a Cmd Out.
(define (rewrite d #:proc [proc? #f])
  (match d
    [(cons (or 'claim 'data 'record 'require) _) d]   ; shapes and types: there are no commands in them
    [(list 'cd) '(cd "~")]                             ; (cd) is home, as in every shell
    [(list* (and h (or 'λ 'lambda 'define)) binder rest) (list* h binder (map rewrite rest))]
    [(list 'into a b)
     (define e `(into ,(rewrite a #:proc #t) ,(rewrite b #:proc #t)))
     (if proc? e `(run ,e))]
    [(cons (? program? p) args)
     (define e `(exec ,(symbol->string p) (list ,@(map rewrite args))))
     (if proc? e `(run ,e))]
    [(cons (? gives-export? f) args) `(the (Cmd ⊤) (ask ,(hosts d)))]   ; its arguments are disegno's
    [(? list?) (map rewrite d)]
    [_ d]))

;; Checking only: the lines are checked and computed, and nothing runs (#lang banco, at compile time).
(define check-only? (make-parameter #f))

;; One form read from the prompt; it prints. → 'pending (a claim waiting for its define),
;; 'rejected (the checker said no: nothing ran), 'done or 'failed (it ran; the world answered).
;; With #:strict a rejection is raised, not printed.
(define (eval-line stx #:strict [strict? #f])
  (define written (syntax->datum stx))
  (with-handlers ([exn:fail:bottega? (λ (e) (set-box! (pending) (quote ()))
                                       (if strict? (raise e) (begin (fail-line (exn-message e)) (quote rejected))))])
    (define d (prepare written))
    (define form (datum->syntax #f d stx))
    (parameterize ([privileged (not (and (pair? d) (eq? (car d) (quote require))))])   ; the % names here come from (host …) only; a required module is checked as it is
    (match d
      [(list 'claim _ _) (set-box! (pending) (append (unbox (pending)) (list form))) 'pending]
      [(cons (or 'define 'data 'record 'require) _)
       (define forms (append (unbox (pending)) (list form)))
       (set-box! (pending) '())
       (parameterize ([current-load-relative-directory (current-directory)])   ; a relative require is from here, as in a shell
         (check-forms #f forms (loaded) #:prelude #f))
       (unless (check-only?) (printf "~a ~a\n" (paint 'terraverde "✓") (declared d)))
       'done]
      [_ (evaluate-line form)]))))

(define (declared d)
  (match d
    [(list* _ (cons name _) _) name]
    [(list* _ (? symbol? name) _) name]
    [_ (car d)]))

(define (fail-line msg) (printf "~a ~a\n" (paint 'cinabro "✗") (paint 'cinabro msg)))

(define (evaluate-line form)
  (define-values (v ty) (compute form))
  (cond
    [(check-only?) 'done]
    [(eq? (head ty) (N 'Proc)) (evaluate-line (datum->syntax #f `(run ,(syntax->datum form))))]   ; a pipe at the prompt runs
    [(export-type? ty) (evaluate-line (datum->syntax #f `(the (Cmd ⊤) (ask ,(syntax->datum form)))))]   ; a pipeline at the prompt runs
    [(eq? (head ty) (P 'Cmd))
     (define a (car (explicit ty)))
     (report (apply-plan v #t) (and (not (memq (head a) (list (N 'Out) (builtin 'unit)))) a))]
    [else (print-value v ty) 'done]))

(define (print-value v ty)
  (printf "~a ~a ~a\n" (paint 'syn-value (pretty (show-term v))) (paint 'ink-muted ":")
          (paint 'syn-type (pretty (show-term ty)) #:italic #t)))

;; The prompt always handles the outcome, both cases. → 'done or 'failed
(define (report outcome type-or-silent)
  (match outcome
    [(cons 'done v) (when type-or-silent (print-value v type-or-silent)) 'done]
    [(cons 'failed f) (fail-line (failure-text f)) 'failed]))

(define (failure-text f)
  (define as (explicit f))
  (define (s i) (vstr-s (force (list-ref as i))))
  (cond
    [(eq? (head f) (P 'exited)) (format "~a: exit ~a" (s 1) (vnum-n (force (car as))))]
    [(eq? (head f) (P 'missing)) (format "~a: no such program" (s 0))]
    [(eq? (head f) (P 'unreadable)) (format "unreadable: ~a" (s 0))]
    [(eq? (head f) (P 'refused)) (s 0)]
    [else (format "~s" (show-term f))]))

;; --- banco's world: processes, and the directory they run in (B5: only handlers) ---

(define (pipeline p)                            ; a Proc → ((program arg …) …)
  (define as (explicit p))
  (if (eq? (head p) (N 'exec))
      (list (cons (vstr-s (force (car as))) (strings (cadr as))))
      (append (pipeline (car as)) (pipeline (cadr as)))))

(define (file-stream? p) (and (file-stream-port? p) p))

(define (run-proc p _A tty?)
  (define steps (pipeline p))
  (define missing (for/first ([s steps] #:unless (find-executable-path (car s))) (car s)))
  (if missing
      (cons 'failed (failure 'missing missing))
      (spawn steps tty?)))

(define (chdir c _A _tty?)
  (define dir (vstr-s (force (car (explicit c)))))
  (define d (path->complete-path (expand-user-path dir)))
  (cond [(directory-exists? d) (current-directory (simplify-path d)) (cons 'done (vglob (builtin 'tt) '()))]
        [else (cons 'failed (failure 'refused (format "cd ~a: no such directory" dir)))]))

;; The names are the session's: a world owns a type by its head, looked up when asked.
(register-world! (λ (D) (and (names) (eq? (head D) (N 'Proc)))) run-proc)
(register-world! (λ (D) (and (names) (eq? (head D) (N 'Chdir)))) chdir)

;; Each step's stdout is the next one's stdin. The last one writes to the terminal (tty?) or is
;; captured. stderr always goes to the terminal. Like pipefail: the last code ≠ 0 is the outcome.
(define (spawn steps tty?)
  (flush-output (current-output-port))            ; what banco printed comes before what the process prints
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
      (cons 'failed (failure 'exited code (string-join (map (λ (s) (string-join s " ")) steps) " | ")))))

;; --- the session as a module (P4) ---
;; Every line the checker accepts goes, as it was written, into ~/.local/state/banco/<issue or session>-<date>.rkt, a
;; #lang banco module. Compiling it (raco make) checks every line and runs nothing; running it
;; (racket file) checks every line first, then runs them in order, as the prompt did. A line the
;; world made fail does not stop the others, as at the prompt; the exit code says it happened.

(define (session-file)
  (define d (seconds->date (current-seconds)))
  (build-path (or (getenv "XDG_STATE_HOME") (build-path (find-system-path 'home-dir) ".local" "state")) "banco"
              (format "~a-~a-~a-~a-~a~a~a.rkt" (or (getenv "PONTEGGIO_ISSUE") "session") (date-year d) (pad (date-month d)) (pad (date-day d))
                      (pad (date-hour d)) (pad (date-minute d)) (pad (date-second d)))))
(define (pad n) (if (< n 10) (format "0~a" n) (number->string n)))

;; → a procedure that appends forms to the session, creating the file the first time; and the file.
(define (session-writer)
  (define file (session-file))
  (define started? #f)
  (values
   (λ (data)
     (unless started?
       (make-directory* (let-values ([(dir _ __) (split-path file)]) dir))
       (call-with-output-file file (λ (o) (fprintf o "#lang banco\n; a banco session, as it was written at the prompt\n")))
       (set! started? #t))
     (call-with-output-file file #:exists 'append
       (λ (o) (for ([d data]) (newline o) (pretty-write d o)))))
   (λ () (and started? file))))


;; Checks every form, runs nothing. Raises the first rejection.
(define (check-session forms)
  (parameterize ([check-only? #t])
    (call-with-session (λ () (for ([f forms]) (eval-line f #:strict #t))))))

;; Checks every form, then runs them all. → #t if the world made none fail.
(define (replay forms)
  (check-session forms)
  (call-with-session
   (λ () (for/fold ([ok? #t]) ([f forms]) (and (not (eq? (eval-line f) 'failed)) ok?)))))

;; --- the prompt ---

;; [issue] dir banco>  — the issue when banco is the door of a ponteggio place.
(define (prompt-text)
  (define-values (_ name __) (split-path (current-directory)))
  (define issue (getenv "PONTEGGIO_ISSUE"))
  (format "~a~a ~a " (if issue (paint 'ocra (format "[~a] " issue)) "")
          (paint 'ink-muted (if (path? name) (path->string name) "/"))
          (paint 'ocra "banco>" #:bold #t)))

;; On a terminal the line is edited with expeditor (the editor of racket's own REPL): history across
;; sessions in ~/.banco_history, Racket colours, matching parentheses. Elsewhere (a pipe) it is read plainly.
(define history-file (build-path (find-system-path 'home-dir) ".banco_history"))

(define (with-reader k)
  (define in (current-input-port))
  (cond
    [(and (terminal-port? in) (terminal-port? (current-output-port)))
     (current-expeditor-history (with-handlers ([void (λ (_) '())]) (file->value history-file)))
     (expeditor-configure)
     (current-expeditor-reader (λ (in) (read-syntax 'banco in)))
     (call-with-expeditor (λ (read) (k (λ () (read #:prompt (prompt-text))))))
     (with-handlers ([exn:fail:filesystem? void])
       (define h (current-expeditor-history))
       (write-to-file (take h (min 1000 (length h))) history-file #:exists 'truncate))]
    [else
     (port-count-lines! in)
     (k (λ () (display (prompt-text)) (flush-output) (read-syntax 'banco in)))]))

;; Ctrl-C stops the line that is running (its processes get the signal from the terminal), not banco.
(define (repl next)
  (define-values (save! saved-file) (session-writer))
  (define waiting '())                            ; claims, saved with their define
  (let loop ()
    (define stx (with-handlers ([exn:fail:read? (λ (e) (fail-line (exn-message e)) #f)]
                                [exn:break? (λ (_) (newline) #f)])
                  (next)))
    (cond
      [(eof-object? stx)
       (newline)
       (when (saved-file) (printf "~a\n" (paint 'ink-muted (format "session: ~a" (saved-file)))))]
      [(not stx) (loop)]
      [else
       (match (syntax->datum stx)
         [(list 'unquote 'quit) (loop-end saved-file)]
         [(list 'unquote (and cmd (or 'plan 'type)))
          (define e (next))
          (unless (eof-object? e)
            (with-handlers ([exn:fail:bottega? (λ (x) (fail-line (exn-message x)))])
              (define-values (v ty) (parameterize ([privileged #t]) (compute (datum->syntax #f (prepare (syntax->datum e)) e))))
              (displayln (if (eq? cmd 'plan) (pretty (show-term v)) (paint 'syn-type (pretty (show-term ty)) #:italic #t)))))
          (loop)]
         [d
          (define status (with-handlers ([exn:break? (λ (_) (newline) (fail-line "interrupted") 'failed)])
                           (eval-line stx)))
          (case status
            [(pending) (set! waiting (append waiting (list d)))]
            [(rejected) (set! waiting '())]
            [else (save! (append waiting (list d))) (set! waiting '())])
          (loop)])])))

(define (loop-end saved-file)
  (when (saved-file) (printf "~a\n" (paint 'ink-muted (format "session: ~a" (saved-file))))))

;;   racket banco/main.rkt           the prompt
;;   racket banco/main.rkt FILE      a #lang banco script: checked whole, then run (also as #!/usr/bin/env banco)
(module+ main
  (match (current-command-line-arguments)
    [(vector) (call-with-session (λ () (with-reader repl)))]
    [(vector file) (dynamic-require `(submod (file ,(path->string (path->complete-path file))) main) #f)]
    [_ (eprintf "usage: banco [FILE]\n") (exit 2)]))
