#lang racket/base
;; banco: the prompt, and the world of processes (banco/IDEA.md). A line is a bottega term: it is
;; checked, computed into a value, and only if that value is a plan (Cmd) does apply
;; (bottega/apply.rkt) touch the world. Every run ends in an Outcome, never in an exception.
;; One language, one environment (PRINCIPLES.md L5): the vocabularies of the worlds are in scope
;; from the start, as Lisp's primitives, so a line mixes them with no require: a pipeline of
;; disegno, a process, the place of an issue. Each request goes to its world's handler.
;;   racket banco/main.rkt          the prompt, in Ocra Scura
;;   ,plan e   the plan of e, without running it      ,type e   its type      ,quit or Ctrl-D
;; ponytail: the line is coloured as Racket (expeditor), not yet by what it does (Ocra roles, after the check).

(require racket/match racket/list racket/string racket/port racket/pretty racket/os bottega/apply
         disegno/run ponteggio/world
         bottega/check bottega/core/state bottega/core/surface bottega/core/elab
         bottega/core/eval bottega/core/print bottega/core/term bottega/core/kernel json
         (only-in affresco/ocra colors) expeditor (only-in expeditor/private/param current-expeditor-completer) racket/file racket/path (rename-in file/glob [glob file-glob]))
(provide call-with-session eval-line show-line check-session replay prompt)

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
       (parameterize ([names (for/hasheq ([n '(Proc Out exec into write-to append-to read-from out)]) (values n (resolve n)))])
         (with-plan thunk))))))

(define (N x) (hash-ref (names) x))

;; A line is a bottega term, read as written: no rewriting (PRINCIPLES.md L5). A program is a
;; description, (exec "git" (list "status")), and runs as a step, (run (exec …)). What a line means
;; does not depend on the machine, the directory or the place it is written in, so the saved session
;; is the same program wherever it is checked again.
;; The world answers only when the plan runs: which executable a name is (the place's tools first,
;; PONTEGGIO_PATH, then the home's, BANCO_HOME_PATH, then PATH), and the directory a relative path is from.
(define (in-path p name)                        ; name's executable in the directories of p, or #f
  (for/first ([d (string-split (or p "") ":")]
              #:when (let ([f (build-path d name)]) (and (file-exists? f) (memq 'execute (file-or-directory-permissions f)))))
    (build-path d name)))

(define (locate name)
  (or (in-path (getenv "PONTEGGIO_PATH") name) (in-path (getenv "BANCO_HOME_PATH") name) (find-executable-path name)))

;; Checking only: the lines are checked and computed, and nothing runs (#lang banco, at compile time).
(define check-only? (make-parameter #f))
(define quiet? (make-parameter #f))             ; the init's declarations are not announced

;; One form read from the prompt; it prints. → 'pending (a claim waiting for its define),
;; 'rejected (the checker said no: nothing ran), 'done or 'failed (it ran; the world answered).
;; With #:strict a rejection is raised, not printed.
(define (eval-line stx #:strict [strict? #f])
  (define d (syntax->datum stx))
  (with-handlers ([exn:fail:bottega? (λ (e) (set-box! (pending) (quote ()))
                                       (if strict? (raise e) (begin (fail-line (exn-message e)) (quote rejected))))])

    (match d
      [(list 'claim _ _) (set-box! (pending) (append (unbox (pending)) (list stx))) 'pending]
      [(cons (or 'define 'data 'record 'require) _)
       (define forms (append (unbox (pending)) (list stx)))
       (set-box! (pending) '())
       (parameterize ([current-load-relative-directory (current-directory)])   ; a relative require is from here, as in a shell
         (check-forms #f forms (loaded) #:prelude #f))
       (unless (or (check-only?) (quiet?)) (printf "~a ~a\n" (paint 'terraverde "✓") (declared d)))
       'done]
      [_ (evaluate-line stx)])))

(define (declared d)
  (match d
    [(list* _ (cons name _) _) name]
    [(list* _ (? symbol? name) _) name]
    [_ (car d)]))

(define (fail-line msg) (printf "~a ~a\n" (paint 'cinabro "✗") (paint 'cinabro msg)))

(define (evaluate-line form)
  (define-values (v ty) (compute-step form))
  (cond
    [(check-only?) 'done]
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
;; A step of a pipe: its argv, and the files its stdin and stdout are, if any.
(struct step (argv in out append?))

(define (pipeline p)                            ; a Proc → (step …)
  (define as (explicit p))
  (define h (head p))
  (define (str i) (vstr-s (force (list-ref as i))))
  (cond
    [(eq? h (N 'exec)) (list (step (cons (str 0) (strings (cadr as))) #f #f #f))]
    [(eq? h (N 'into)) (append (pipeline (car as)) (pipeline (cadr as)))]
    [(eq? h (N 'read-from))                     ; the first step reads the file
     (define s (pipeline (cadr as)))
     (cons (struct-copy step (car s) [in (or (step-in (car s)) (str 0))]) (cdr s))]
    [else                                       ; write-to, append-to: the last step writes it
     ;; ponytail: the innermost redirection wins, the outer file is not created (bash creates it empty)
     (define s (pipeline (cadr as)))
     (define l (last s))
     (append (drop-right s 1)
             (list (if (step-out l) l (struct-copy step l [out (str 0)] [append? (eq? h (N 'append-to))]))))]))

(define (shown s)                               ; ls -l < in > out, as a shell would write it
  (string-join (append (step-argv s)
                       (if (step-in s) (list "<" (step-in s)) '())
                       (if (step-out s) (list (if (step-append? s) ">>" ">") (step-out s)) '()))
               " "))

(define (file-stream? p) (and (file-stream-port? p) p))

(define (run-proc r tty?)                       ; (process p)
  (define steps (pipeline (car (explicit r))))
  (define missing (for/first ([s steps] #:unless (locate (car (step-argv s)))) (car (step-argv s))))
  (if missing
      (cons 'failed (failure 'missing missing))
      (spawn steps tty?)))

(define (chdir r _tty?)                         ; (chdir dir)
  (define dir (vstr-s (force (car (explicit r)))))
  (define d (path->complete-path dir))
  (cond [(directory-exists? d) (current-directory (simplify-path d)) (cons 'done (vglob (builtin 'tt) '()))]
        [else (cons 'failed (failure 'refused (format "cd ~a: no such directory" dir)))]))

(define (environment r _tty?)                   ; (environment k v): the processes that follow inherit it
  (define-values (k v) (apply values (map (λ (x) (vstr-s (force x))) (explicit r))))
  (cond [(or (string=? k "") (regexp-match? #rx"=|\0" k) (regexp-match? #rx"\0" v))
         (cons 'failed (failure 'refused (format "setenv ~s: not a variable name" k)))]
        [else (putenv k v) (cons 'done (vglob (builtin 'tt) '()))]))

(define (variable r _tty?)                      ; (variable k): (just v), or nothing if it is not set
  (define k (vstr-s (force (car (explicit r)))))
  (define v (and (not (string=? k "")) (not (regexp-match? #rx"=|\0" k)) (getenv k)))
  (define-values (x _ty) (compute (datum->syntax #f `(the (Maybe String) ,(if v `(just ,v) 'nothing)))))
  (cons 'done x))

(define (matches r _tty?)                       ; (matches pattern): sorted, relative if the pattern is
  (define pattern (vstr-s (force (car (explicit r)))))
  (define relative? (relative-path? pattern))
  (define found
    (sort (for/list ([p (file-glob pattern)])
            (path->string (if relative? (find-relative-path (current-directory) p) p)))
          string<?))
  (define-values (v _ty) (compute (datum->syntax #f `(the (List String) (list ,@found)))))
  (cons 'done v))

(register-request! 'process run-proc)
(register-request! 'chdir chdir)
(register-request! 'environment environment)
(register-request! 'variable variable)
(register-request! 'matches matches)

;; Each step's stdout is the next one's stdin, or its file. The last one writes to the terminal
;; (tty?) or is captured. stderr always goes to the terminal. Like pipefail: the last code ≠ 0 is the
;; outcome. The files are opened before any process starts: one that cannot be opened runs nothing.
(define (spawn steps tty?)
  (flush-output (current-output-port))            ; what banco printed comes before what the process prints
  (define opened '())
  (define (open! s)
    (define in (and (step-in s) (open-input-file (step-in s))))
    (define out (and (step-out s) (open-output-file (step-out s) #:exists (if (step-append? s) 'append 'truncate))))
    (set! opened (append (filter values (list in out)) opened))
    (cons in out))
  (define files
    (with-handlers ([exn:fail:filesystem? (λ (e) (for-each close-port opened) e)])
      (map open! steps)))
  (if (exn? files)
      (cons 'failed (failure 'refused (format "~a: ~a" (string-join (map shown steps) " | ")
                                              (cond [(regexp-match #rx"system error: ([^;\n]*)" (exn-message files)) => cadr]
                                                    [else (car (string-split (exn-message files) "\n"))]))))
      (spawn-open steps files tty? opened)))

(define (close-port p) (if (input-port? p) (close-input-port p) (close-output-port p)))

(define (spawn-open steps files tty? opened)
  (define err (file-stream? (current-error-port)))
  (define out (and tty? (file-stream? (current-output-port))))
  (define-values (procs last-out)
    (for/fold ([procs '()] [in (and tty? (file-stream? (current-input-port)))])
              ([s steps] [f files] [i (in-naturals 1)])
      (define last? (= i (length steps)))
      (define-values (sp o w e)
        (apply subprocess (or (cdr f) (if last? out #f)) (or (car f) in) err (locate (car (step-argv s))) (cdr (step-argv s))))
      (when w (close-output-port w))
      (when (and in (not (eq? in (current-input-port)))) (close-input-port in))
      (when e (thread (λ () (copy-port e (current-error-port)) (close-input-port e))))
      (values (cons sp procs) o)))
  (for-each close-port opened)                    ; the processes have their own copies
  (define text (if last-out (begin0 (port->string last-out) (close-input-port last-out)) ""))
  (when (and tty? last-out) (write-string text))   ; the terminal was not a file stream: copy
  (define code (for/fold ([c 0]) ([sp (reverse procs)])
                 (subprocess-wait sp)
                 (let ([x (subprocess-status sp)]) (if (zero? x) c x))))
  (if (zero? code)
      (cons 'done (mk (N 'out) (vnum 0) (vstr (if tty? "" text))))
      (cons 'failed (failure 'exited code (string-join (map shown steps) " | ")))))

;; --- the session as a module (P4) ---
;; Every line the checker accepts goes, as it was written, into ~/.local/state/banco/<issue or session>-<date>.rkt, a
;; #lang banco module. Compiling it (raco make) checks every line and runs nothing; running it
;; (racket file) checks every line first, then runs them in order, as the prompt did. A line the
;; world made fail does not stop the others, as at the prompt; the exit code says it happened.

(define (session-file)
  (define d (seconds->date (current-seconds)))
  (build-path (or (getenv "XDG_STATE_HOME") (build-path (find-system-path 'home-dir) ".local" "state")) "banco"
              (format "~a-~a-~a-~a-~a~a~a-~a.rkt" (or (getenv "PONTEGGIO_ISSUE") "session") (date-year d) (pad (date-month d)) (pad (date-day d))
                      (pad (date-hour d)) (pad (date-minute d)) (pad (date-second d)) (getpid))))   ; the pid: two sessions in the same second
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


;; ,plan e and ,type e: the plan the line is (its value: nothing runs), or the type of e as written.
(define (show-line cmd e)
  (with-handlers ([exn:fail:bottega? (λ (x) (fail-line (exn-message x)))])
    (define-values (v ty) (if (eq? cmd 'plan) (compute-step e) (compute e)))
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

;; Tab completes a name in scope. The editor hands over the prefix only, not the line, so it cannot
;; yet ask the checker for the type of the hole (TODO.md).
(define (complete prefix)
  (values (hash-keys (current-scope)) '()))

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

;; The init: the lines the home declares, BANCO_INIT, which the flake sets from
;; bottega.lib.banco { init = ./banco.rkt; }. A #lang banco file, so raco make checks it; at the prompt
;; its lines are read before the first one written, as if written there: the vocabulary of the
;; home is the user's own definitions, checked like any other line. They open the saved session too,
;; so the session runs again with what it had in scope. A line of it that does not check is said, and
;; skipped. Only the prompt reads it: a script says what it needs.
(define (init-forms)
  (define f (getenv "BANCO_INIT"))
  (cond
    [(or (not f) (string=? f "")) '()]
    [(not (file-exists? f)) (fail-line (format "init ~a: no such file" f)) '()]
    [else
     (call-with-input-file f
       (λ (in)
         (port-count-lines! in)
         (when (regexp-match-peek #rx"^#lang " in) (read-line in))
         (with-handlers ([exn:fail:read? (λ (e) (fail-line (exn-message e)) '())])
           (let loop () (define s (read-syntax f in)) (if (eof-object? s) '() (cons s (loop)))))))]))

;; Ctrl-C stops the line that is running (its processes get the signal from the terminal), not banco.
(define (repl next)
  (define-values (save! saved-file) (session-writer))
  (define waiting '())                            ; claims, saved with their define
  (define preamble '())                           ; the init's lines, saved before the first one written
  (define (step! stx d keep!)
    (define status (with-handlers ([exn:break? (λ (_) (newline) (fail-line "interrupted") 'failed)])
                     (eval-line stx)))
    (case status
      [(pending) (set! waiting (append waiting (list d)))]
      [(rejected) (set! waiting '())]
      [else (keep! (append waiting (list d))) (set! waiting '())]))
  (parameterize ([quiet? #t])
    (for ([stx (init-forms)])
      (step! stx (syntax->datum stx) (λ (ds) (set! preamble (append preamble ds))))))
  (set! waiting '())
  (define (save-line! ds) (save! (append preamble ds)) (set! preamble '()))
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
          (unless (eof-object? e) (show-line cmd e))
          (loop)]
         [d (step! stx d save-line!) (loop)])])))

(define (loop-end saved-file)
  (when (saved-file) (printf "~a\n" (paint 'ink-muted (format "session: ~a" (saved-file))))))

;;   racket banco/main.rkt           the prompt
;;   racket banco/main.rkt FILE      a #lang banco script: checked whole, then run (also as #!/usr/bin/env banco)
(define (prompt) (call-with-session (λ () (with-reader repl))))

(module+ main
  (match (current-command-line-arguments)
    [(vector) (prompt)]
    [(vector file) (dynamic-require `(submod (file ,(path->string (path->complete-path file))) main) #f)]
    [_ (eprintf "usage: banco [FILE]\n") (exit 2)]))
