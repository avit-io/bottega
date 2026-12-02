#lang racket/base
;; banco: the prompt, and the world of processes (banco/IDEA.md). A line is a bottega term: it is
;; checked, computed into a value, and only if that value is a plan (Cmd, or a Proc) does apply
;; (bottega/apply.rkt) touch the world. Every run ends in an Outcome, never in an exception.
;; One language, one environment (PRINCIPLES.md L5): the vocabularies of the worlds are in scope
;; from the start, as Lisp's primitives, so a line mixes them with no require: a pipeline of
;; disegno, a process, the place of an issue. Each request goes to its world's handler.
;;   racket banco/main.rkt          the prompt, in Ocra Scura
;;   ,plan e   the plan of e, without running it      ,type e   its type      ,quit, exit or Ctrl-D
;; At the prompt a call to a name that is not in scope but is a program, (git "status"), is
;; (run (exec "git" (list "status"))).
;; Inside a ponteggio place the programs are the place's tools, PONTEGGIO_PATH (P5); outside, PATH.
;; ponytail: the line is coloured as Racket (expeditor), not yet by what it does (Ocra roles, after the check).

(require racket/match racket/list racket/string racket/port racket/pretty bottega/apply
         disegno/run ponteggio/world
         bottega/check bottega/core/state bottega/core/surface bottega/core/elab
         bottega/core/eval bottega/core/print bottega/core/term bottega/core/kernel json
         (only-in affresco/ocra colors) expeditor (only-in expeditor/private/param current-expeditor-completer) racket/file racket/path (rename-in file/glob [glob file-glob]))
(provide call-with-session eval-line show-line check-session replay)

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

;; The environment of the prompt: the plan, and every world's vocabulary.
(define vocabulary '(bottega/lib/plan banco/lib/proc banco/lib/cmd disegno/lib/dagger ponteggio/lib/place))

(define (call-with-session thunk)
  (with-fresh-state
   (λ ()
     (parameterize ([loaded (make-hash)] [pending (box '())])
       (check-forms #f (list (datum->syntax #f `(require ,@vocabulary))) (loaded))
       (parameterize ([names (for/hasheq ([n '(Proc Out exec into out)]) (values n (resolve n)))])
         (with-plan thunk))))))

(define (N x) (hash-ref (names) x))

;; The sugar of the prompt, a function from term to term that ,plan shows (L1):
;;   (git "status")   → (run (exec "git" (list "status"))), for a head that is a program and not a name
;;   (host "src")     → (host "/abs/src"): a host path is from where the line is written
;;   (cd)             → (cd "~")
;;   clear            → (run (exec "clear" (list))): a line that is only a program
;;   (ls (glob "*.go")) → the glob first, its paths spliced in (argv, below)
;; The binders of λ, claim, define, data and record are left alone. Nothing else: which world
;; answers a step is said by its request, in the plan (B6).
;; Inside a ponteggio place the programs are its tools (P5): those in PONTEGGIO_PATH, the landing's
;; PATH, which the door exports; and the home's, BANCO_HOME_PATH, which the flake sets from the
;; packages the home declares (bottega.lib.banco { home = [ … ]; }). The place is home, and what is
;; not mounted does not exist: a program neither declares is not a name, and the line is refused
;; before anything runs. (exec "name" …) is the service door, explicit. Outside a place: PATH.
(define (place-path) (getenv "PONTEGGIO_PATH"))

(define (in-path p name)                        ; name's executable in the directories of p, or #f
  (for/first ([d (string-split (or p "") ":")]
              #:when (let ([f (build-path d name)]) (and (file-exists? f) (memq 'execute (file-or-directory-permissions f)))))
    (build-path d name)))

(define (bin-names p)                           ; the executables in the directories of p
  (for*/list ([d (string-split (or p "") ":")]
              #:when (directory-exists? d)
              [f (with-handlers ([exn:fail? (λ (_) '())]) (directory-list d))])
    (string->symbol (path->string f))))

(define (tool-path name)
  (define p (place-path))
  (if p
      (or (in-path p name) (in-path (getenv "BANCO_HOME_PATH") name))
      (find-executable-path name)))

(define (locate name) (or (tool-path name) (find-executable-path name)))   ; the place's first, for exec too

(define (program? x)
  (and (symbol? x) (not (scope-ref x))
       (let ([name (symbol->string x)])
         (cond [(tool-path name) #t]
               [(find-executable-path name)
                (raise (exn:fail:bottega (format "~a: not a tool of this place, nor of banco's home, or (exec ~s …)" name name)
                                         (current-continuation-marks) #f))]
               [else #f]))))

(define (hosts d)
  (match d
    [(list 'host (? string? p)) `(host ,(path->string (simplify-path (path->complete-path (expand-user-path p)))))]
    [(? list?) (map hosts d)]
    [_ d]))

;; A line that is only a program's name runs it: clear, ls, pwd.
(define (prepare written)
  (hosts (rewrite (if (program? written) (list written) written))))

;; Inside into a program is a Proc, a piece of the pipe; everywhere else it is a Cmd Out.
(define (rewrite d #:proc [proc? #f])
  (match d
    [(cons (or 'claim 'data 'record 'require) _) d]   ; shapes and types: there are no commands in them
    [(list 'cd) '(cd "~")]                             ; (cd) is home, as in every shell
    [(list* (and h (or 'λ 'lambda 'define)) binder rest) (list* h binder (map rewrite rest))]
    [(list 'into a b)
     (piped proc? (λ () `(into ,(rewrite a #:proc #t) ,(rewrite b #:proc #t))))]
    [(cons (? program? p) args)
     (piped proc? (λ () `(exec ,(symbol->string p) ,(argv (map rewrite args)))))]
    [(? list?) (map rewrite d)]
    [_ d]))

;; (ls "-l" (glob "*.go")) → (bind (glob "*.go") (λ (%g1) (run (exec "ls" (++ (list "-l") %g1))))):
;; a glob among a program's arguments is asked first, and its paths are spliced in.
(define globs (make-parameter #f))              ; box: ((var pattern) …) of the pipe being written

(define (piped proc? build)
  (cond
    [proc? (build)]
    [else
     (parameterize ([globs (box '())])
       (define e `(run ,(build)))
       (for/fold ([e e]) ([g (unbox (globs))])       ; the last one found is the innermost
         `(bind (glob ,(cadr g)) (λ (,(car g)) ,e))))]))

(define (argv args)
  (define (glob-arg a)
    (match a
      [(list 'glob p)
       (define v (string->symbol (format "%g~a" (add1 (length (unbox (globs)))))))
       (set-box! (globs) (cons (list v p) (unbox (globs))))
       v]
      [_ #f]))
  (define parts                                  ; runs of plain arguments, and globs
    (for/fold ([acc '()] #:result (reverse acc)) ([a args])
      (define g (glob-arg a))
      (cond [g (cons g acc)]
            [(and (pair? acc) (pair? (car acc))) (cons (append (car acc) (list a)) (cdr acc))]
            [else (cons (list 'list a) acc)])))
  (match parts
    ['() '(list)]
    [_ (let loop ([ps parts]) (if (null? (cdr ps)) (car ps) `(++ ,(car ps) ,(loop (cdr ps)))))]))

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
    (match d
      [(list 'claim _ _) (set-box! (pending) (append (unbox (pending)) (list form))) 'pending]
      [(cons (or 'define 'data 'record 'require) _)
       (define forms (append (unbox (pending)) (list form)))
       (set-box! (pending) '())
       (parameterize ([current-load-relative-directory (current-directory)])   ; a relative require is from here, as in a shell
         (check-forms #f forms (loaded) #:prelude #f))
       (unless (check-only?) (printf "~a ~a\n" (paint 'terraverde "✓") (declared d)))
       'done]
      [_ (evaluate-line form)])))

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

(define (run-proc r tty?)                       ; (process p)
  (define steps (pipeline (car (explicit r))))
  (define missing (for/first ([s steps] #:unless (locate (car s))) (car s)))
  (if missing
      (cons 'failed (failure 'missing missing))
      (spawn steps tty?)))

(define (chdir r _tty?)                         ; (chdir dir)
  (define dir (vstr-s (force (car (explicit r)))))
  (define d (path->complete-path (expand-user-path dir)))
  (cond [(directory-exists? d) (current-directory (simplify-path d)) (cons 'done (vglob (builtin 'tt) '()))]
        [else (cons 'failed (failure 'refused (format "cd ~a: no such directory" dir)))]))

(define (environment r _tty?)                   ; (environment k v): the processes that follow inherit it
  (define-values (k v) (apply values (map (λ (x) (vstr-s (force x))) (explicit r))))
  (cond [(or (string=? k "") (regexp-match? #rx"=|\0" k) (regexp-match? #rx"\0" v))
         (cons 'failed (failure 'refused (format "setenv ~s: not a variable name" k)))]
        [else (putenv k v) (cons 'done (vglob (builtin 'tt) '()))]))

(define (matches r _tty?)                       ; (matches pattern): sorted, relative if the pattern is
  (define pattern (vstr-s (force (car (explicit r)))))
  (define relative? (relative-path? pattern))
  (define found
    (sort (for/list ([p (file-glob (path->string (expand-user-path pattern)))])
            (path->string (if relative? (find-relative-path (current-directory) p) p)))
          string<?))
  (define-values (v _ty) (compute (datum->syntax #f `(the (List String) (list ,@found)))))
  (cons 'done v))

(register-request! 'process run-proc)
(register-request! 'chdir chdir)
(register-request! 'environment environment)
(register-request! 'matches matches)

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
        (apply subprocess (if last? out #f) in err (locate (car s)) (cdr s)))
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


;; ,plan e and ,type e: e's plan (its value: nothing runs) or its type.
(define (show-line cmd e)
  (with-handlers ([exn:fail:bottega? (λ (x) (fail-line (exn-message x)))])
    (define-values (v ty) (compute (datum->syntax #f (prepare (syntax->datum e)) e)))
    (displayln (if (eq? cmd 'plan) (pretty (show-term v)) (paint 'syn-type (pretty (show-term ty)) #:italic #t)))))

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

;; Tab completes a name: the names in scope, then the programs in PATH. The editor hands over the
;; prefix only, not the line, so it cannot yet ask the checker for the type of the hole (TODO.md).
;; ponytail: PATH is read once per session.
(define programs
  (let ([found #f])
    (λ ()
      (unless found
        (set! found
              (if (place-path)
                  (append (bin-names (place-path)) (bin-names (getenv "BANCO_HOME_PATH")))
                  (bin-names (getenv "PATH")))))
      found)))

(define (complete prefix)
  (values (remove-duplicates (append (hash-keys (current-scope)) (programs))) '()))

(define (with-reader k)
  (define in (current-input-port))
  (cond
    [(and (terminal-port? in) (terminal-port? (current-output-port)))
     (current-expeditor-history (with-handlers ([void (λ (_) '())]) (file->value history-file)))
     (expeditor-configure)
     (current-expeditor-reader (λ (in) (read-syntax 'banco in)))
     (current-expeditor-completer complete)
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
         [(or (list 'unquote 'quit) 'exit '(exit)) (loop-end saved-file)]   ; exit, as in every shell
         [(list 'unquote (and cmd (or 'plan 'type)))
          (define e (next))
          (unless (eof-object? e) (show-line cmd e))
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
