#lang racket/base
;; banco: the prompt, and the world of processes (banco/IDEA.md). A line is a bottega term: it is
;; checked, computed into a value, and only if that value is a plan (Cmd) does apply
;; (bottega/apply.rkt) touch the world. Every run ends in an Outcome, never in an exception.
;; One language, one environment (PRINCIPLES.md L5): the vocabularies of the worlds are in scope
;; from the start, as Lisp's primitives, so a line mixes them with no require: a pipeline of
;; disegno, a process, the place of an issue. Each request goes to its world's handler.
;;   racket banco/main.rkt          the prompt, in Ocra Scura
;;   ,plan e   the plan of e, without running it      ,type e   its type      ,quit or Ctrl-D
;; ponytail: the line is coloured by kind of word, in Ocra's ANSI slots; by what it does (the operator, a type) after the check.

(require racket/match racket/list racket/string racket/port racket/pretty racket/os bottega/apply
         disegno/run ponteggio/world banco/world (only-in affresco/run)   ; the worlds: their handlers
         bottega/check bottega/core/state bottega/core/surface bottega/core/elab
         bottega/core/eval bottega/core/print bottega/core/term bottega/core/kernel json
         (only-in ocra colors ansi-roles) expeditor (only-in expeditor/private/param current-expeditor-completer)
         (only-in (submod expeditor configure) expeditor-bind-key! expeditor-set-syntax-color! ee-id-completion/indent)
         (only-in expeditor/private/ee entry->string entry-row entry-col eestate-last-op insert-string-before move-left delete-forward) racket/file racket/path (rename-in file/glob [glob file-glob]))
(provide call-with-session eval-line show-line check-session replay prompt read-forms open-string path-completions)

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
(define vocabulary '(bottega/lib/plan banco/lib/proc banco/lib/cmd banco/lib/posix disegno/lib/dagger ponteggio/lib/place))

(define (call-with-session thunk)
  (with-fresh-state
   (λ ()
     (parameterize ([loaded (make-hash)] [pending (box '())])
       (check-forms #f (list (datum->syntax #f `(require ,@vocabulary))) (loaded))
       (parameterize ([names (for/hasheq ([n '(Proc Out exec into write-to append-to read-from out)]) (values n (resolve n)))])
         (with-plan thunk))))))

(define (N x) (hash-ref (names) x))

;; Checking only: the lines are checked and computed, and nothing runs (a script, before its first line).
(define check-only? (make-parameter #f))
(define quiet? (make-parameter #f))             ; the init's declarations are not announced

;; One form read from the prompt; it prints. → 'pending (a claim waiting for its define),
;; 'rejected (the checker said no: nothing ran), 'done or 'failed (it ran; the world answered).
;; With #:strict a rejection is raised, not printed.
(define (eval-line stx #:strict [strict? #f])
  (define d (syntax->datum stx))
  (with-handlers ([exn:fail:bottega? (λ (e) (set-box! (pending) (quote ()))
                                       (if strict? (raise e) (begin (fail-line (exn-message e)) (quote rejected))))]
                  ;; a fault of banco itself, not of the line: said, and the session goes on
                  [exn:fail? (λ (e) (if strict? (raise e) (begin (fail-line (format "internal error: ~a" (exn-message e))) 'failed)))])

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

;; --- the session as a module (P4) ---
;; Every line the checker accepts goes, as it was written, into ~/.local/state/banco/<issue or session>-<date>.banco,
;; a banco script: running it (banco file) checks every line first, then runs them in order, as the prompt did. A line the
;; world made fail does not stop the others, as at the prompt; the exit code says it happened.

(define (session-file)
  (define d (seconds->date (current-seconds)))
  (build-path (or (getenv "XDG_STATE_HOME") (build-path (find-system-path 'home-dir) ".local" "state")) "banco"
              (format "~a-~a-~a-~a-~a~a~a-~a.banco" (or (getenv "PONTEGGIO_ISSUE") "session") (date-year d) (pad (date-month d)) (pad (date-day d))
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
       (call-with-output-file file (λ (o) (fprintf o "#!/usr/bin/env banco\n; a banco session, as it was written at the prompt\n")))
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

;; Inside a string Tab completes a path, from the directory of the steps (cd): expeditor's own is
;; switched off, so Tab is ours there, and elsewhere still expeditor's. A directory gets its /, a
;; file closes the string. Several: their common part, then one at a time at each Tab.
;; ponytail: the line before the cursor only, read by quotes; a ; comment or #\" can fool it.

;; The text before the cursor. → what the string open there has so far, or #f outside a string.
(define (open-string before)
  (let loop ([cs (string->list before)] [in? #f] [acc '()])
    (cond
      [(null? cs) (and in? (list->string (reverse acc)))]
      [(not in?) (loop (cdr cs) (char=? (car cs) #\") '())]
      [(char=? (car cs) #\") (loop (cdr cs) #f '())]
      [(and (char=? (car cs) #\\) (pair? (cdr cs))) (loop (cddr cs) #t (cons (cadr cs) acc))]
      [else (loop (cdr cs) #t (cons (car cs) acc))])))

;; → what can follow p, sorted: the rest of each name that starts as p ends, with / or ".
(define (path-completions p)
  (define cut (let ([m (regexp-match-positions #rx".*/" p)]) (if m (cdar m) 0)))
  (define dir (if (zero? cut) (current-directory) (substring p 0 cut)))
  (define base (substring p cut))
  (sort (for/list ([f (with-handlers ([exn:fail? (λ (_) '())]) (directory-list dir))]
                   #:when (string-prefix? (path->string f) base)
                   #:unless (and (string=? base "") (regexp-match? #rx"^[.]" (path->string f))))
          (string-append (substring (path->string f) (string-length base))
                         (if (directory-exists? (build-path dir f)) "/" "\"")))
        string<?))

(define (common-prefix ss)
  (for/fold ([c (car ss)]) ([s (cdr ss)])
    (let loop ([i 0])
      (if (and (< i (string-length c)) (< i (string-length s)) (char=? (string-ref c i) (string-ref s i)))
          (loop (add1 i))
          (substring c 0 i)))))

(define cycling (box '()))                        ; the completions Tab goes through, the shown one first

(define (tab ee entry c)
  (define rows (regexp-split #rx"\n" (entry->string entry)))
  (define before (string-append (string-join (take rows (entry-row entry)) "\n") (if (zero? (entry-row entry)) "" "\n")
                                (substring (list-ref rows (entry-row entry)) 0 (entry-col entry))))
  (define p (open-string before))
  (define (put! s) (insert-string-before ee entry s))
  (cond
    [(not p) (ee-id-completion/indent ee entry c)]
    [(and (eq? (eestate-last-op ee) tab) (pair? (unbox cycling)) (pair? (cdr (unbox cycling))))
     (define shown (car (unbox cycling)))
     (move-left ee entry (string-length shown))
     (delete-forward ee entry (entry-row entry) (+ (entry-col entry) (string-length shown)))
     (set-box! cycling (append (cdr (unbox cycling)) (list shown)))
     (put! (car (unbox cycling)))
     entry]
    [else
     (define cs (path-completions p))
     (define common (if (null? cs) "" (common-prefix cs)))
     (set-box! cycling '())
     (cond
       [(null? cs) (void)]
       [(not (string=? common "")) (put! common)]
       [else (set-box! cycling cs) (put! (car cs))])
     entry]))

(define (with-reader k)
  (define in (current-input-port))
  (cond
    [(and (terminal-port? in) (terminal-port? (current-output-port)))
     (current-expeditor-history (with-handlers ([void (λ (_) '())]) (file->value history-file)))
     (expeditor-configure)
     (current-expeditor-reader read-entry)
     ;; expeditor names the sixteen slots its own way; identifiers stay ink (its default)
     (define slots '#(black red green yellow blue magenta cyan light-gray dark-gray light-red light-green
                      light-yellow light-blue light-magenta light-cyan white))
     (for ([r '((literal syn-value) (paren syn-paren) (comment syn-comment) (error cinabro))])
       (expeditor-set-syntax-color! (car r) (vector-ref slots (cadr (assq (cadr r) ansi-roles)))))
     (expeditor-set-syntax-color! 'identifier 'default)
     (current-expeditor-completer complete)
     (expeditor-bind-key! "\t" tab)
     ;; ponytail: a plain prompt; expeditor pads the rows after the first with the prompt's raw
     ;; length, escapes included (ee.rkt, phantom-prompt), and the line breaks. Colour it when fixed there.
     (define (plain s) (regexp-replace* #rx"\033\\[[0-9;]*m" s ""))
     (call-with-expeditor (λ (read) (k (λ () (read #:prompt (plain (prompt-text)))))))
     (with-handlers ([exn:fail:filesystem? void])
       (define h (current-expeditor-history))
       (write-to-file (take h (min 1000 (length h))) history-file #:exists 'truncate))]
    [else
     (port-count-lines! in)
     (k (λ () (display (prompt-text)) (flush-output) (read-entry in)))]))

;; A form of the prompt. ,plan e and ,type e are one entry: e is read from the same line, so the
;; editor does not ask for it again. → (unquote plan e), or a form
(define (read-entry in)
  (define s (read-syntax 'banco in))
  (match (and (syntax? s) (syntax->datum s))
    [(list 'unquote (or 'plan 'type))
     (define e (read-syntax 'banco in))
     (if (eof-object? e) s (datum->syntax #f (list 'unquote (cadr (syntax->datum s)) e) s))]
    [_ s]))

;; The init: the lines the home declares, BANCO_INIT, which the flake sets from
;; bottega.lib.banco { init = ./init.banco; }. A banco file; at the prompt
;; its lines are read before the first one written, as if written there: the vocabulary of the
;; home is the user's own definitions, checked like any other line. They open the saved session too,
;; so the session runs again with what it had in scope. A line of it that does not check is said, and
;; skipped. Only the prompt reads it: a script says what it needs.
(define (init-forms)
  (define f (getenv "BANCO_INIT"))
  (cond
    [(or (not f) (string=? f "")) '()]
    [(not (file-exists? f)) (fail-line (format "init ~a: no such file" f)) '()]
    [else (with-handlers ([exn:fail:read? (λ (e) (fail-line (exn-message e)) '())]) (read-forms f))]))

;; The forms of a banco file (the init, a script, a saved session): a first line #! is skipped.
(define (read-forms f)
  (call-with-input-file f
    (λ (in)
      (port-count-lines! in)
      (when (regexp-match-peek #rx"^#!" in) (read-line in))
      (let loop () (define s (read-syntax f in)) (if (eof-object? s) '() (cons s (loop)))))))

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
         [(list 'unquote (and cmd (or 'plan 'type)) _)
          (show-line cmd (caddr (syntax-e stx)))
          (loop)]
         [(list 'unquote (or 'plan 'type)) (fail-line ",plan e, ,type e: e on the same line") (loop)]
         [d (step! stx d save-line!) (loop)])])))

(define (loop-end saved-file)
  (when (saved-file) (printf "~a\n" (paint 'ink-muted (format "session: ~a" (saved-file))))))

;;   racket banco/main.rkt           the prompt
;;   racket banco/main.rkt FILE ARG… a script: checked whole, then run (also as #!/usr/bin/env banco);
;;                                   the ARGs are the script's (args)
(define (prompt) (call-with-session (λ () (with-reader repl))))

(module+ main
  (match (current-command-line-arguments)
    [(vector) (prompt)]
    [(vector file args ...)
     (define forms (with-handlers ([exn:fail? (λ (e) (fail-line (exn-message e)) (exit 1))]) (read-forms file)))
     (parameterize ([current-command-line-arguments (list->vector args)])
       (exit (with-handlers ([exn:fail:bottega? (λ (e) (fail-line (exn-message e)) 1)])   ; a line that does not check: nothing ran
               (if (replay forms) 0 1))))]))
