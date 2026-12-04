#lang racket/base
;; banco: the prompt, and the world of processes (banco/IDEA.md). A line is a bottega term: it is
;; checked, computed into a value, and only if that value is a plan (Cmd) does apply
;; (bottega/apply.rkt) touch the world. Every run ends in an Outcome, never in an exception.
;; One language, one environment (PRINCIPLES.md L5): the vocabularies of the worlds are in scope
;; from the start, as Lisp's primitives, so a line mixes them with no require: a pipeline of
;; disegno, a process, the place of an issue. Each request goes to its world's handler.
;;   racket banco/main.rkt          the prompt, in Ocra Scura
;;   ,plan e   the plan of e, without running it      ,type e   its type      ,quit or Ctrl-D
;; The line is coloured by what each word does (the operator, a type, a literal), in Ocra's ANSI slots.

(require racket/match racket/list racket/string racket/port racket/pretty racket/random racket/format bottega/apply
         disegno/run ponteggio/world banco/world   ; the worlds: their handlers
         bottega/check bottega/core/state bottega/core/surface bottega/core/elab bottega/core/ast
         bottega/core/eval bottega/core/print bottega/core/term bottega/core/kernel json
         (only-in ocra colors ansi-roles) expeditor (only-in expeditor/private/param current-expeditor-completer)
         (only-in (submod expeditor configure) expeditor-bind-key! expeditor-set-syntax-color! ee-id-completion/indent
                  ee-insert-self/paren ee-backward-delete-char ee-delete-char ee-eof/delete-char ee-yank-kill-buffer)
         (only-in expeditor/private/ee entry->string entry-row entry-col eestate-last-op insert-string-before move-left delete-forward
                  update-entry-colors)
         racket/file racket/path (rename-in file/glob [glob file-glob]))
(provide painter roles call-with-session say-run! eval-line show-line check-session replay prompt read-forms open-string path-completions
         type-completions roles)

;; --- Ocra Scura, from the one source ---

;; Decided at every print, on the port being written: a string port (a test) or a pipe gets no colour,
;; even when banco was started on a terminal or a pseudo-terminal (the Nix sandbox is one).
(define (color?) (and (terminal-port? (current-output-port)) (not (getenv "NO_COLOR"))))

;; Elsewhere than a terminal (the site, docs/doc.rkt) a painter says the role in its own way.
(define painter (make-parameter #f))           ; #f, or role s → string

(define (paint role s #:italic [italic? #f] #:bold [bold? #f])
  (define hex (caddr (assq role colors)))
  (define (ch i) (string->number (substring hex i (+ i 2)) 16))
  (cond
    [(painter) ((painter) role s)]
    [(color?) (format "\e[~a~a38;2;~a;~a;~am~a\e[0m" (if bold? "1;" "") (if italic? "3;" "") (ch 1) (ch 3) (ch 5) s)]
    [else s]))

;; --- the session: one scope, line after line ---

(define loaded (make-parameter #f))
(define pending (make-parameter #f))        ; box: claims waiting for their define
(define names (make-parameter #f))          ; banco's world's names, as the checker knows them

;; The environment of the prompt: the plan, and every world's vocabulary.
;; The pure libraries first (text, paths, net, argv): a describing prompt sees what a module
;; exports, so what came along with a world before is named here.
;; affresco's handler, loaded at the first page: its web server is half of banco's start.
(register-request! 'page (λ (r tty?) ((dynamic-require 'affresco/run 'serve-page) r tty?)))

(define vocabulary '(bottega/lib/text bottega/lib/paths bottega/lib/net bottega/lib/argv bottega/lib/plan bottega/lib/want banco/lib/proc banco/lib/cmd banco/lib/posix banco/lib/files banco/lib/git banco/lib/prompt disegno/lib/dagger ponteggio/lib/place))

;; A session describes or makes worlds (PRINCIPLES.md M6). The prompt and a file describe: they see
;; what each world exports (questions, states, descriptions) and not what a plan is made with.
;; One name more is the prompt's only, run, which makes the description of a process a step: it
;; is said (say-run!) after the home's init is read, so no file has it: not a script, not the init,
;; not a saved session. A test of banco itself still makes worlds: it sees all of it.
(define internal-names '(Proc Out exec into write-to append-to read-from out cwd git-branch place-issue last-status last-duration ink muted accent good bad))
(define (call-with-session thunk #:describes? [describes? #f])
  (define all (list (datum->syntax #f `(require ,@vocabulary))))
  (with-fresh-state
   (λ ()
     (parameterize ([loaded (make-hash)] [pending (box '())])
       ;; The names the session reads terms by (exec, out, the parts of the prompt's line) are not
       ;; all in its scope: a describing session is not shown exec. They are taken from the
       ;; libraries as they were loaded, where each module sees all it defines: one import.
       (define (read-names)
         (for/hasheq ([n internal-names])
           (define found (remove-duplicates (for*/list ([s (in-hash-values (loaded))] #:when (hash? s)
                                                        [v (in-value (hash-ref s n #f))] #:when (symbol? v))
                                              v)))
           (unless (= (length found) 1) (error 'banco "the session's name ~a: ~a" n (if (null? found) "not found" "ambiguous")))
           (values n (car found))))
       (parameterize ([makes-worlds (not describes?)])
         (check-forms #f all (loaded))
         (parameterize ([names (read-names)]) (with-plan thunk)))))))

;; The gesture of the prompt: from here on, in this session, run can be written.
(define (say-run!)
  (parameterize ([makes-worlds #t])
    (check-forms #f (list (datum->syntax #f '(require (only-in banco/lib/cmd run)))) (loaded) #:prelude #f)))

(define (N x) (hash-ref (names) x))

;; Checking only: the lines are checked and computed, and nothing runs (a script, before its first line).
(define check-only? (make-parameter #f))
(define quiet? (make-parameter #f))             ; the init's declarations are not announced
;; A relative require is from the file it is written in: a script's directory. A line of the
;; prompt (or of the init, which opens the saved session) has none: it is saved elsewhere, and
;; there the same require would name another file. So it names a library by name (collections,
;; in bottega.lib.banco) or by an absolute path.
(define script-directory (make-parameter #f))
(define (relative-require? d)
  (let walk ([x (cdr d)]) (cond [(string? x) (relative-path? x)] [(pair? x) (or (walk (car x)) (walk (cdr x)))] [else #f])))

;; One form read from the prompt; it prints. → 'pending (a claim waiting for its define),
;; 'rejected (the checker said no: nothing ran), 'done or 'failed (it ran; the world answered).
;; With #:strict a rejection is raised, not printed.
(define (eval-line stx #:strict [strict? #f])
  (define d (syntax->datum stx))
  (with-handlers ([exn:fail:bottega? (λ (e) (set-box! (pending) (quote ()))
                                       (if strict? (raise e) (begin (reject-line e stx) (quote rejected))))]
                  ;; a fault of banco itself, not of the line: said, and the session goes on
                  [exn:fail? (λ (e) (if strict? (raise e) (begin (fail-line (format "internal error: ~a" (exn-message e))) 'failed)))])

    (match d
      [(list 'claim _ _) (set-box! (pending) (append (unbox (pending)) (list stx))) 'pending]
      [(cons (or 'define 'data 'record 'require) _)
       (define forms (append (unbox (pending)) (list stx)))
       (set-box! (pending) '())
       (when (and (eq? (car d) 'require) (relative-require? d) (not (script-directory)))
         (raise (exn:fail:bottega "a relative require at the prompt: the session is saved elsewhere, and there it would name another file; require a library by name (collections, in bottega.lib.banco) or by an absolute path, (file \"/…\")" (current-continuation-marks) #f)))
       (parameterize ([current-directory (or (script-directory) (current-directory))])   ; where resolve-module-path starts
         (check-forms #f forms (loaded) #:prelude #f))
       (unless (or (check-only?) (quiet?)) (printf "~a ~a\n" (paint 'terraverde "✓") (declared d)))
       'done]
      [_ (evaluate-line stx)])))

(define (declared d)
  (match d
    [(list* 'require spec _) (spec-module spec)]          ; (require (prefix-in os: m)) names m
    [(list* _ (cons name _) _) name]
    [(list* _ (? symbol? name) _) name]
    [_ (car d)]))

(define (fail-line msg) (printf "~a ~a\n" (paint 'cinabro "✗") (paint 'cinabro msg)))

;; A line the checker refused. At the terminal, where it was just written, the place is marked
;; under it, after the indicator; elsewhere (a script, a pipe) it is file:line:column.
;;   ❯ (git 3)
;;   ✗      ^ 3: expected Argv (or String, Abs, (List String)), found Nat
;; ponytail: on the entry's first line only; a later line keeps line:column.
(define (reject-line e stx)
  (define loc (exn:fail:bottega-where e))
  (define msg (exn-message e))
  (cond
    [(and loc (terminal-port? (current-output-port)) (eq? (srcloc-source loc) 'banco)
          (equal? (srcloc-line loc) (syntax-line stx)) (srcloc-column loc))
     (define prefix (string-append (srcloc->string loc) ": "))
     (define col (+ (string-length indicator) (- (srcloc-column loc) (or (syntax-column stx) 0))))
     (define span (let ([s (or (srcloc-span loc) 1)]) (if (< 0 s 60) s 1)))
     (printf "~a~a~a ~a\n" (paint 'cinabro "✗") (make-string (max 1 (- col 1)) #\space)
             (paint 'cinabro (make-string span #\^))
             (paint 'cinabro (if (string-prefix? msg prefix) (substring msg (string-length prefix)) msg)))]
    [else (fail-line msg)]))

(define (evaluate-line form)
  (define-values (v ty) (compute-step form))
  (cond
    [(check-only?) 'done]
    [(eq? (head ty) (P 'Cmd))
     (define a (car (explicit ty)))
     (report (apply-plan v #t) (and (not (memq (head a) (list (N 'Out) (builtin 'unit)))) a))]
    [else (print-value v ty) 'done]))

;; A description of a process is shown as it is written, folded back on the names in scope (as
;; ,plan does): (git "status"), not (exec "git" …), which the prompt could not read back (B8).
(define (print-value v ty)
  (printf "~a ~a ~a\n" (paint 'syn-value (pretty (if (eq? (head ty) (N 'Proc)) (show-plan v) (show-term v)))) (paint 'ink-muted ":")
          (paint 'syn-type (pretty (show-term ty)) #:italic #t)))

;; The prompt always handles the outcome, both cases. → 'done or 'failed
(define (report outcome type-or-silent)
  (match outcome
    [(cons 'done v) (when type-or-silent (print-value v type-or-silent)) 'done]
    [(cons 'failed f) (fail-line (failure-text f)) 'failed]))

;; A failure is a value (B3), and the line ✗ is its print (B8): what (attempt …) would answer.
(define (failure-text f) (pretty (show-term f) 2))

;; --- the session as a module (P4) ---
;; Every line the checker accepts goes, as it was written, into ~/.local/state/banco/<issue or session>-<date>.banco,
;; a banco script: running it (banco file) checks every line first, then runs them in order, as the prompt did. A line the
;; world made fail does not stop the others, as at the prompt; the exit code says it happened.

(define (session-file)
  (define d (seconds->date (current-seconds)))
  (build-path (or (getenv "XDG_STATE_HOME") (build-path (find-system-path 'home-dir) ".local" "state")) "banco"
              (format "~a-~a-~a-~a-~a~a~a-~a.banco" (or (getenv "PONTEGGIO_ISSUE") "session") (date-year d) (pad (date-month d)) (pad (date-day d))
                      (pad (date-hour d)) (pad (date-minute d)) (pad (date-second d)) (random-tag))))   ; two sessions in the same second
;; Not the pid: in the pid namespace of a ponteggio place every banco is 2.
(define (random-tag) (string-append* (for/list ([b (crypto-random-bytes 3)]) (~r b #:base 16 #:min-width 2 #:pad-string "0"))))
(define (pad n) (if (< n 10) (format "0~a" n) (number->string n)))

;; → a procedure that appends forms to the session, creating the file the first time; and the file.
(define (mentions-run? d) (or (eq? d 'run) (and (pair? d) (or (mentions-run? (car d)) (mentions-run? (cdr d))))))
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
       (λ (o) (for ([d data])
                (newline o)
                (if (mentions-run? d)             ; an act said at the prompt: kept as what was said, not run again
                    (write-string (string-append "; said at the prompt:\n; " (string-replace (pretty d) "\n" "\n; ")) o)
                    (write-string (pretty d) o))
                (newline o)))))
   (λ () (and started? file))))


;; ,plan e and ,type e: the plan the line is (its value: nothing runs), or the type of e as written.
(define (show-line cmd e)
  (with-handlers ([exn:fail:bottega? (λ (x) (fail-line (exn-message x)))])
    (define-values (v ty) (if (eq? cmd 'plan) (compute-step e) (compute e)))
    (displayln (if (eq? cmd 'plan) (pretty (show-plan v)) (paint 'syn-type (pretty (show-term ty)) #:italic #t)))))

;; Checks every form, runs nothing. Raises the first rejection.
(define (check-session forms)
  (parameterize ([check-only? #t])
    (call-with-session #:describes? #t (λ () (for ([f forms]) (eval-line f #:strict #t))))))

;; Checks every form, then runs them all. → #t if the world made none fail.
(define (replay forms)
  (check-session forms)
  (call-with-session #:describes? #t
   (λ () (for/fold ([ok? #t]) ([f forms]) (and (not (eq? (eval-line f) 'failed)) ok?)))))

;; --- the prompt ---

;; As nu's and starship's: a line of context, then the indicator the line is written after.
;;   ~/personal/bottega  main  [42]  ✗ 2.3s
;;   ❯
;; The context line is printed before the editor starts, the indicator is the editor's prompt:
;; expeditor pads the rows after the first with the prompt's raw length, escapes included
;; (ee.rkt, phantom-prompt), so a coloured prompt would break a line of several rows.
(define indicator "❯ ")
(define last-step #f)                             ; the last line: (status . seconds)

;; The line of context is prompt-line, a term (banco/lib/prompt.rkt): the home redefines it in its
;; init. It runs as a step, captured; a part banco knows it fills here, from the world as it is now.
(define (prompt-info)
  (define-values (status secs) (if last-step (values (car last-step) (cdr last-step)) (values #f 0)))
  (define (text v) (vstr-s (force v)))
  (define tones '((ink . ink) (muted . ink-muted) (accent . ocra) (good . terraverde) (bad . cinabro)))
  (define (part p)
    (define h (head p))
    (cond
      [(eq? h (N 'cwd))
       (define home (path->string (find-system-path 'home-dir)))
       (define dir (path->string (simplify-path (current-directory))))
       (define here (if (string-prefix? dir home) (string-append "~/" (substring dir (string-length home))) dir))
       (paint 'ocra (let ([t (string-trim here "/" #:left? #f)]) (if (string=? t "") "/" t)) #:bold #t)]
      [(eq? h (N 'git-branch)) (let ([b (git-branch)]) (and b (paint 'terraverde b)))]
      [(eq? h (N 'place-issue)) (let ([i (getenv "PONTEGGIO_ISSUE")]) (and i (paint 'syn-type (format "[~a]" i))))]
      [(eq? h (N 'last-status)) (and (memq status '(failed rejected)) (paint 'cinabro "✗"))]
      [(eq? h (N 'last-duration)) (and (>= secs 1) (paint 'ink-muted (format "~as" (/ (round (* secs 10)) 10.))))]
      [else                                         ; (painted tone s)
       (define as (explicit p))
       (define tone (for/first ([t tones] #:when (eq? (head (force (car as))) (N (car t)))) (cdr t)))
       (define s (text (cadr as)))
       (and (not (string=? s "")) (if (eq? tone 'ink) s (paint tone s)))]))
  (define (parts v) (if (eq? (head v) (builtin 'cons)) (let ([as (explicit v)]) (cons (force (car as)) (parts (force (cadr as))))) '()))
  (define shown
    (with-handlers ([exn:fail? (λ (e) (fail-line (format "prompt-line: ~a" (exn-message e))) '())])
      (define-values (v _ty) (compute-step (datum->syntax #f 'prompt-line)))
      (match (apply-plan v #f)
        [(cons 'done l) (filter values (map part (parts l)))]
        [(cons 'failed f) (fail-line (format "prompt-line: ~a" (failure-text f))) '()])))
  (string-join shown "  "))

;; The branch of the repository the steps are in, from .git/HEAD: no process at each prompt.
(define (git-branch)
  (let up ([d (simplify-path (current-directory))])
    (define g (build-path d ".git"))
    (define head
      (cond [(directory-exists? g) (build-path g "HEAD")]
            [(file-exists? g)                             ; a worktree: gitdir: …
             (define m (regexp-match #rx"gitdir: *([^\n]*)" (file->string g)))
             (and m (build-path d (cadr m) "HEAD"))]
            [else #f]))
    (cond
      [(and head (file-exists? head))
       (define s (string-trim (file->string head)))
       (cond [(regexp-match #rx"^ref: refs/heads/(.*)$" s) => cadr]
             [else (substring s 0 (min 7 (string-length s)))])]
      [else (define-values (parent _ __) (split-path d)) (and (path? parent) (up parent))])))

;; On a terminal the line is edited with expeditor (the editor of racket's own REPL): history across
;; sessions in ~/.banco_history, Racket colours, matching parentheses. Elsewhere (a pipe) it is read plainly.
(define history-file (build-path (find-system-path 'home-dir) ".banco_history"))

;; expeditor's completion: every name in scope. Tab falls back to it where the type says nothing.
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

;; The forms of a line being written, closed: the string and the lists still open. → #f if it does not read.
(define (read-closed s)
  (let retry ([s (if (open-string s) (string-append s "\"") s)] [k 0])
    (with-handlers ([exn:fail:read:eof? (λ (_) (and (< k 64) (retry (string-append s ")") (add1 k))))]
                    [exn:fail:read? (λ (_) #f)])
      (define in (open-input-string s))
      (port-count-lines! in)
      (let loop () (define x (read-syntax 'line in)) (if (eof-object? x) '() (cons x (loop)))))))

;; Tab by type (ARCHITECTURE.md R2): a TODO where the word being written is, and the checker says
;; the goal there; the candidates are the names, in scope or bound in the line, that check against
;; it (a coercion counts: a String is a piece of argv), then the functions that check applied to
;; one, two or three arguments, written "(f ", once a word is begun (with none, a polymorphic
;; function fits anywhere, and the list says nothing). → what replaces the word: the names, sorted, then the
;; functions, sorted; #f if the line has no goal there (not an expression, or the type there is not known).
(define (type-completions before after)
  (define word (car (regexp-match #px"[^\\s()\\[\\]\"';]*$" before)))
  (define forms (read-closed (string-append (substring before 0 (- (string-length before) (string-length word))) "TODO " after)))
  (define found
    (and (pair? forms)
         (with-handlers ([goal-found? values] [exn:fail? (λ (_) #f)])
           (parameterize ([goal-probe #t]) (infer empty-ctx (parse-expr (car forms))) #f))))
  (and found
       (let* ([c (goal-found-ctx found)] [goal (goal-found-type found)]
              [xs (remove-duplicates
                   (for/list ([x (append (ctx-names c) (hash-keys (current-scope)))]
                              #:when (string-prefix? (symbol->string x) word)
                              #:unless (regexp-match? #rx"^%" (symbol->string x)))
                     x))]
              [fits-as? (λ (x k)                  ; x applied to k arguments (holes) checks against the goal
               (fits? (λ () (parameterize ([todos (box '())])
                              (check c (if (zero? k) (s-name #f x) (s-app #f (s-name #f x) (for/list ([_ k]) (s-hole #f)))) goal)))))]
              [names (filter (λ (x) (fits-as? x 0)) xs)]
              [functions (for/list ([x (if (string=? word "") '() xs)] #:unless (memq x names)
                                    #:when (for/or ([k '(1 2 3)]) (fits-as? x k)))
                           x)])
         (append (sort (map symbol->string names) string<?)
                 (sort (map (λ (x) (format "(~a " x)) functions) string<?)))))

(define cycling (box '()))                        ; the completions Tab goes through, the shown one first

;; Tab: a path inside a string; elsewhere the names and functions of the goal's type, or, when the type says
;; nothing (no goal, or no name fits), every name in scope (expeditor's).
(define (tab ee entry c)
  (define rows (regexp-split #rx"\n" (entry->string entry)))
  (define row (entry-row entry))
  (define before (string-append (string-join (take rows row) "\n") (if (zero? row) "" "\n")
                                (substring (list-ref rows row) 0 (entry-col entry))))
  (define after (string-join (cons (substring (list-ref rows row) (entry-col entry)) (drop rows (add1 row))) "\n"))
  (define p (open-string before))
  (define (put! s) (insert-string-before ee entry s))
  (cond
    [(and (eq? (eestate-last-op ee) tab-key) (pair? (unbox cycling)) (pair? (cdr (unbox cycling))))
     (define shown (car (unbox cycling)))
     (move-left ee entry (string-length shown))
     (delete-forward ee entry (entry-row entry) (+ (entry-col entry) (string-length shown)))
     (set-box! cycling (append (cdr (unbox cycling)) (list shown)))
     (put! (car (unbox cycling)))
     entry]
    [else
     (define word (car (regexp-match #px"[^\\s()\\[\\]\"';]*$" before)))
     (define full (if p '() (or (type-completions before after) '())))
     (define rests? (andmap (λ (s) (string-prefix? s word)) full))   ; else a "(f " replaces the word
     (define cs (cond [p (path-completions p)]
                      [rests? (map (λ (s) (substring s (string-length word))) full)]
                      [else full]))
     (define common (if (null? cs) "" (common-prefix cs)))
     (set-box! cycling '())
     (cond
       [(and (null? cs) (not p)) (ee-id-completion/indent ee entry c)]
       [(null? cs) (void)]
       [(not rests?)
        (move-left ee entry (string-length word))
        (delete-forward ee entry (entry-row entry) (+ (entry-col entry) (string-length word)))
        (set-box! cycling cs) (put! (car cs))]
       [(not (string=? common "")) (put! common)]
       [else (set-box! cycling cs) (put! (car cs))])
     entry]))

;; --- the line's colours, by role ---
;; What each word does, from the scope the line is checked in, in Ocra's ANSI slots (ansi-roles):
;; the operator of a call syn-apply, a type syn-type, a literal syn-value, TODO syn-special,
;; parentheses and comments syn-paren (one slot), a name and a special form ink.
;; → a vector of expeditor colours, one per character; #f if the line does not read.
;; ponytail: a name not in scope stays ink, not cinabro: a short name (T.f written f) and a λ's
;; variable are not in the scope, and only the elaborator knows them.
(define binding-forms '(define λ lambda let let* data record))
(define keywords (append binding-forms '(claim require the match match* cond else pipe auto)))

(define (slot role) (cadr (assq role ansi-roles)))

(define (type-name? x)                            ; a name whose values are types: Nat, List, Cmd
  (define g (let ([n (scope-ref x)]) (and (symbol? n) (lookup n))))
  (or (memq x '(Type Π ∀ →))
      (and g (let loop ([t (reify 0 (global-type g))])
               (match t [(tpi _ _ _ cod) (loop cod)] [(ttype _) #t] [_ #f])))))

(define (roles s)
  (define forms (read-closed s))
  (define v (make-vector (string-length s) (slot 'syn-paren)))
  (define (paint! stx color)
    (define p (syntax-position stx))
    (when (and p (syntax-span stx))
      (for ([i (in-range (sub1 p) (min (string-length s) (+ p -1 (syntax-span stx))))]) (vector-set! v i color))))
  (define (name x head?)
    (cond [(eq? x 'TODO) (slot 'syn-special)]
          [(memq x keywords) -1]
          [(type-name? x) (slot 'syn-type)]
          [head? (slot 'syn-apply)]
          [(regexp-match? #rx"^/." (symbol->string x)) (slot 'syn-value)]   ; a path literal
          [else -1]))
  (define (walk stx head? binders?)
    (define e (syntax-e stx))
    (cond
      [(symbol? e) (paint! stx (if binders? -1 (name e head?)))]
      [(and (pair? e) (eq? (syntax-e (car e)) 'quote)) (paint! stx (slot 'syn-value))]
      [(pair? e)
       (define l (or (syntax->list stx) '()))
       (define binding? (and (pair? l) (memq (syntax-e (car l)) binding-forms)))
       (for ([x l] [i (in-naturals)])
         (walk x (and (zero? i) (not binders?)) (or binders? (and binding? (= i 1)))))]
      [(or (string? e) (number? e) (boolean? e) (char? e)) (paint! stx (slot 'syn-value))]
      [else (void)]))
  (and forms (for ([f forms]) (walk f #f #f)) v))

(define (recolor! ee entry)
  (define v (and (current-expeditor-color-enabled) (roles (entry->string entry))))
  (when v (update-entry-colors ee entry v)))

;; The keys that change the line repaint it by role, after expeditor's own lexical colour.
(define ((and-recolor cmd) ee entry c) (begin0 (cmd ee entry c) (recolor! ee entry)))
(define (bind-recoloring!)
  (for ([c " !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~"])
    (expeditor-bind-key! c (and-recolor ee-insert-self/paren)))
  (for ([k+cmd (list (cons #\rubout ee-backward-delete-char) (cons "^H" ee-backward-delete-char)
                     (cons "\\e[3~" ee-delete-char) (cons "^D" ee-eof/delete-char) (cons "^Y" ee-yank-kill-buffer))])
    (expeditor-bind-key! (car k+cmd) (and-recolor (cdr k+cmd))))
  (expeditor-bind-key! "\t" tab-key))
(define tab-key (and-recolor tab))                 ; Tab is the last op while it cycles

(define (with-reader k)
  (define in (current-input-port))
  (cond
    [(and (terminal-port? in) (terminal-port? (current-output-port)))
     (current-expeditor-history (with-handlers ([void (λ (_) '())]) (file->value history-file)))
     (expeditor-configure)
     (current-expeditor-color-enabled (not (getenv "NO_COLOR")))
     (current-expeditor-reader read-entry)
     ;; expeditor names the sixteen slots its own way; identifiers stay ink (its default)
     (define slots '#(black red green yellow blue magenta cyan light-gray dark-gray light-red light-green
                      light-yellow light-blue light-magenta light-cyan white))
     (for ([r '((literal syn-value) (paren syn-paren) (comment syn-comment) (error cinabro))])
       (expeditor-set-syntax-color! (car r) (vector-ref slots (cadr (assq (cadr r) ansi-roles)))))
     (expeditor-set-syntax-color! 'identifier 'default)
     (current-expeditor-completer complete)
     (bind-recoloring!)
     (call-with-expeditor (λ (read) (k (λ () (displayln (prompt-info)) (read #:prompt indicator)))))
     (with-handlers ([exn:fail:filesystem? void])
       (define h (current-expeditor-history))
       (write-to-file (take h (min 1000 (length h))) history-file #:exists 'truncate))]
    [else
     (port-count-lines! in)
     (k (λ () (printf "~a\n~a" (prompt-info) indicator) (flush-output) (read-entry in)))]))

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

;; The place (P5): inside a ponteggio place (PONTEGGIO_TERM, which the door exports) the place is a
;; value of the session, the-place, and each tool it declares is a command: (jq "-r" ".a" "f.json").
;; A tool the place does not declare is not a name. From the term come the names the prompt does not
;; have (the-place, Place.tools, converged…); one it has stays the prompt's: Service and Secret are
;; Dagger's too, enter is the request's, and a require of the whole term would leave them ambiguous.
;; ponytail: the new names taken by hand: the clashing ones depend on the prompt's scope, so they
;; are not a list an (except-in …) could spell out.
;; → the tools' defines, read before the init and saved with it (the term's names are not: outside
;; the place a line that names the-place does not check).
(define (place-forms)
  (define f (getenv "PONTEGGIO_TERM"))
  (cond
    [(not (and f (file-exists? f))) '()]
    [else
     (define-values (term tools)
       (parameterize ([current-scope (hash-copy (current-scope))] [quiet? #t])
         (eval-line (datum->syntax #f `(require (file ,f))) #:strict #t)
         (define-values (v _ty) (compute (datum->syntax #f '(map Tool.name (Place.tools the-place)))))
         (values (current-scope) (strings v))))
     (for ([(x n) term] #:unless (hash-ref (current-scope) x #f)) (hash-set! (current-scope) x n))
     (for*/list ([t tools] [d `((claim ,(string->symbol t) Command) (define ,(string->symbol t) (command ,t)))]) (datum->syntax #f d))]))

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
    (define t0 (current-inexact-milliseconds))
    (define status (with-handlers ([exn:break? (λ (_) (newline) (fail-line "interrupted") 'failed)])
                     (eval-line stx)))
    (set! last-step (cons status (/ (- (current-inexact-milliseconds) t0) 1000)))
    (case status
      [(pending) (set! waiting (append waiting (list d)))]
      [(rejected) (set! waiting '())]
      [else (keep! (append waiting (list d))) (set! waiting '())]))
  (define place (with-handlers ([exn:fail? (λ (e) (fail-line (format "the place: ~a" (exn-message e))) '())]) (place-forms)))
  (parameterize ([quiet? #t])
    (for ([stx (append place (init-forms))])
      (step! stx (syntax->datum stx) (λ (ds) (set! preamble (append preamble ds))))))
  (set! waiting '()) (set! last-step #f)
  (say-run!)                                     ; after the init: a file does not have it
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
(define (prompt) (call-with-session (λ () (with-reader repl)) #:describes? #t))

(module+ main
  (match (current-command-line-arguments)
    [(vector) (prompt)]
    [(vector file args ...)
     (define forms (with-handlers ([exn:fail? (λ (e) (fail-line (exn-message e)) (exit 1))]) (read-forms file)))
     (parameterize ([current-command-line-arguments (list->vector args)]
                    [script-directory (let-values ([(dir _ __) (split-path (path->complete-path file))]) dir)])
       (exit (with-handlers ([exn:fail:bottega? (λ (e) (fail-line (exn-message e)) 1)])   ; a line that does not check: nothing ran
               (if (replay forms) 0 1))))]))
