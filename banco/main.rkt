#lang racket/base
;; banco: the prompt and the executor (banco/IDEA.md). A line is a bottega term: it is checked,
;; computed into a value, and only if that value is a plan (Cmd, or a Proc) does the executor
;; touch the world. Every realization ends in an Outcome, never in an exception.
;;   racket banco/main.rkt          the prompt, in Ocra Scura
;;   ,plan e   the plan of e, without running it      ,type e   its type      ,quit
;; At the prompt a call to a name that is not in scope but is a program, (git "status"), is
;; (run (exec "git" (list "status"))).
;; ponytail: the programs come from PATH; inside a ponteggio place they will be the landing's tools (P5).
;; ponytail: the line is coloured as Racket (expeditor), not yet by what it does (Ocra roles, after the check).

(require racket/match racket/list racket/string racket/port racket/pretty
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

;; A value as a term; lists as (list a b), which reads back at the prompt like (:: a (:: b nil)).
(define (show-term v) (listify (term->sexp '() (reify 0 v))))

(define (listify d)
  (define cons-name (display-name (builtin 'cons)))
  (define nil-name (display-name (builtin 'nil)))
  (let walk ([d d])
    (match d
      [(list (== cons-name) x rest)
       (match (walk rest)
         [(== nil-name) `(list ,(walk x))]
         [(cons 'list xs) `(list ,(walk x) ,@xs)]
         [r `(,cons-name ,(walk x) ,r)])]
      [(? list?) (map walk d)]
      [_ d])))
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
       (parameterize ([names (for/hasheq ([n '(Cmd Proc Out ret run bind then attempt exec into done failed exited missing unreadable no-directory read-as cd out)])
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
    [(cons (or 'claim 'data 'record 'require) _) d]   ; shapes and types: there are no commands in them
    [(list 'cd) '(cd "~")]                             ; (cd) is home, as in every shell
    [(list* (and h (or 'λ 'lambda 'define)) binder rest) (list* h binder (map rewrite rest))]
    [(list 'into a b)
     (define e `(into ,(rewrite a #:proc #t) ,(rewrite b #:proc #t)))
     (if proc? e `(run ,e))]
    [(cons (? program? p) args)
     (define e `(exec ,(symbol->string p) (list ,@(map rewrite args))))
     (if proc? e `(run ,e))]
    [(? list?) (map rewrite d)]
    [_ d]))

;; Checking only: the lines are checked and computed, and nothing runs (#lang banco, at compile time).
(define check-only? (make-parameter #f))

;; One form read from the prompt; it prints. → 'pending (a claim waiting for its define),
;; 'rejected (the checker said no: nothing ran), 'done or 'failed (it ran; the world answered).
;; With #:strict a rejection is raised, not printed.
(define (eval-line stx #:strict [strict? #f])
  (define d (rewrite (syntax->datum stx)))
  (define form (datum->syntax #f d stx))
  (with-handlers ([exn:fail:bottega? (λ (e) (set-box! (pending) '())
                                       (if strict? (raise e) (begin (fail-line (exn-message e)) 'rejected)))])
    (match d
      [(list 'claim _ _) (set-box! (pending) (append (unbox (pending)) (list form))) 'pending]
      [(cons (or 'define 'data 'record 'require) _)
       (define forms (append (unbox (pending)) (list form)))
       (set-box! (pending) '())
       (check-forms #f forms (loaded) #:prelude #f)
       (unless (check-only?) (printf "~a ~a\n" (paint 'terraverde "✓") (declared d)))
       'done]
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
    [(check-only?) 'done]
    [(eq? (head ty) (N 'Proc)) (report (realize (mk (N 'run) v) #t) #f)]
    [(eq? (head ty) (N 'Cmd))
     (define a (car (explicit ty)))
     (report (realize v #t) (and (not (memq (head a) (list (N 'Out) (builtin 'unit)))) a))]
    [else (print-value v ty) 'done]))

(define (mk c . args) (vglob c (for/list ([a args]) (cons a 'e))))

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
  (cond
    [(eq? (head f) (N 'exited))
     (format "~a: exit ~a" (vstr-s (force (cadr as))) (vnum-n (force (car as))))]
    [(eq? (head f) (N 'missing)) (format "~a: no such program" (vstr-s (force (car as))))]
    [(eq? (head f) (N 'unreadable)) (format "unreadable: ~a" (vstr-s (force (car as))))]
    [(eq? (head f) (N 'no-directory)) (format "cd ~a: no such directory" (vstr-s (force (car as))))]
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
    [(eq? h (N 'read-as))
     (match (realize (cadr as) #f)
       [(cons 'done o) (read-value (car as) (vstr-s (force (cadr (explicit o)))))]
       [failed failed])]
    [(eq? h (N 'cd))
     (define d (path->complete-path (expand-user-path (vstr-s (force (car as))))))
     (cond [(directory-exists? d) (current-directory (simplify-path d)) (cons 'done (vglob (builtin 'tt) '()))]
           [else (cons 'failed (mk (N 'no-directory) (car as)))])]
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
      (cons 'failed (mk (N 'exited) (vnum code) (vstr (string-join (map (λ (s) (string-join s " ")) steps) " | "))))))

;; --- the reader: JSON → a value, led by the type ---
;; The rule of prospettiva/render.rkt, read backwards. It knows no tool, only types:
;;   String, Nat, Bool    a JSON string, a natural, a boolean
;;   (List A)             an array
;;   (Maybe A)            null or a missing key is nothing, anything else (just x)
;;   an enumeration       a string, the constructor's name: case, - and _ do not count (Running is running)
;;   a record             an object, by field name: last-modified is the key last-modified, lastModified or last_modified
;; Extra keys are ignored. The reader writes a term, (the A …): the elaborator checks it and the
;; kernel checks it again, so a value that comes from the world is never trusted, only proved.
;; ponytail: data with more than one constructor with fields, and fields that are proofs, are not read.

(struct unreadable (msg))

(define (read-value A text)
  (with-handlers ([unreadable? (λ (u) (cons 'failed (mk (N 'unreadable) (vstr (unreadable-msg u)))))])
    (define j (with-handlers ([exn:fail:read? (λ (_) (raise (unreadable "the output is not JSON")))])
                (string->jsexpr text)))
    (when (eof-object? j) (raise (unreadable "the output is empty")))
    (define e `(the ,(show-term A) ,(json->term A j '())))
    (define-values (t _ty) (infer empty-ctx (parse-expr (datum->syntax #f e))))
    (define tz (zonked 0 '() t))
    (kernel-check '() '() 0 tz A)
    (cons 'done (evaluate '() tz))))

(define (where path)
  (if (null? path) "the output"
      (string-append* (for/list ([p (reverse path)] [i (in-naturals)])
                        (if (number? p) (format "[~a]" p) (format "~a~a" (if (zero? i) "" ".") p))))))

(define (fields k)                              ; a constructor → ((name . type) …), its explicit fields
  (let loop ([t (force (global-type (lookup k)))] [l 0])
    (match t
      [(vpi x vis dom _ _)
       (define rest (loop (force (pi-codomain t (vvar l))) (+ l 1)))
       (if (eq? vis 'e) (cons (cons x dom) rest) rest)]
      [_ '()])))

(define (plain s) (string-downcase (regexp-replace* #rx"[^A-Za-z0-9]" s "")))

(define (camel s)
  (define parts (string-split s "-"))
  (if (null? parts) s (string-append* (car parts) (map string-titlecase (cdr parts)))))

(define (key-of obj field)                      ; (box value) of a field in a JSON object, or #f
  (define s (symbol->string field))
  (for/first ([k (list s (camel s) (string-replace s "-" "_"))] #:when (hash-has-key? obj (string->symbol k)))
    (box (hash-ref obj (string->symbol k)))))

(define (maybe-data) (global-info (lookup (builtin 'just))))

(define (json->term A j path)
  (define a (force A))
  (define d (head a))
  (define (bad want) (raise (unreadable (format "~a: expected ~a, found ~a" (where path) want (jsexpr->string j)))))
  (cond
    [(eq? d (builtin 'string)) (if (string? j) j (bad "a string"))]
    [(eq? d (builtin 'nat)) (if (exact-nonnegative-integer? j) j (bad "a natural number"))]
    [(eq? d (builtin 'bool)) (if (boolean? j) (display-name (builtin (if j 'true 'false))) (bad "true or false"))]
    [(eq? d (builtin 'list))
     (if (list? j)
         `(list ,@(for/list ([x j] [i (in-naturals)]) (json->term (car (explicit a)) x (cons i path))))
         (bad "an array"))]
    [(eq? d (maybe-data))
     (if (eq? j 'null)
         (display-name (builtin 'nothing))
         `(,(display-name (builtin 'just)) ,(json->term (car (explicit a)) j path)))]
    [(and d (global-kind? d 'data))
     (define ks (global-info (lookup d)))
     (cond
       [(andmap (λ (k) (null? (fields k))) ks)        ; an enumeration
        (define names (map display-name ks))
        (or (and (string? j) (for/first ([n names] #:when (equal? (plain (symbol->string n)) (plain j))) n))
            (bad (format "one of ~a" (string-join (map symbol->string names) ", "))))]
       [(= (length ks) 1)                             ; a record
        (unless (hash? j) (bad "an object"))
        `(,(display-name (car ks))
          ,@(for/list ([f (fields (car ks))])
              (define v (key-of j (car f)))
              (cond
                [v (json->term (cdr f) (unbox v) (cons (car f) path))]
                [(eq? (head (cdr f)) (maybe-data)) (display-name (builtin 'nothing))]
                [else (raise (unreadable (format "~a: the field ~a is missing" (where path) (car f))))])))]
       [else (raise (unreadable (format "~a: cannot read a ~s yet" (where path) (show-term a))))])]
    [else (raise (unreadable (format "~a: cannot read a ~s" (where path) (show-term a))))]))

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
              (define-values (v ty) (compute (datum->syntax #f (rewrite (syntax->datum e)) e)))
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
