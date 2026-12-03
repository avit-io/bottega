#lang racket/base
;; banco: the world of processes (PRINCIPLES.md B5: only handlers). The handlers of banco.s lines
;; of the table of primitives: (process p), (chdir d), (environment k v), (variable k), (matches p),
;; (keep f v), (contents f).
;; A Proc is read by the builtin keys its library binds (banco/lib/proc.rkt), so any module that
;; runs a plan with processes can load this world: the prompt, an affresco program.

(require racket/match racket/list racket/string racket/port racket/path racket/file bottega/apply
         bottega/core/state bottega/core/eval bottega/core/term
         (rename-in file/glob [glob file-glob]))
(provide locate)

(define (N x) (or (builtin (string->symbol (format "proc-~a" x))) (oops "banco: ~a is not bound" x)))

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


;; --- banco's world: processes, and the directory they run in (B5: only handlers) ---
;; A step of a pipe: its argv, and the files its stdin, stdout and stderr are, if any.
(struct step (argv in out append? err))

(define (pipeline p)                            ; a Proc → (step …)
  (define as (explicit p))
  (define h (head p))
  (define (str i) (vstr-s (force (list-ref as i))))
  (cond
    [(eq? h (N 'exec)) (list (step (cons (str 0) (strings (cadr as))) #f #f #f #f))]
    [(eq? h (N 'into)) (append (pipeline (car as)) (pipeline (cadr as)))]
    [(eq? h (N 'read-from))                     ; the first step reads the file
     (define s (pipeline (cadr as)))
     (cons (struct-copy step (car s) [in (or (step-in (car s)) (str 0))]) (cdr s))]
    [(eq? h (N 'errors-to))                     ; every step writes its stderr there
     (for/list ([s (pipeline (cadr as))]) (if (step-err s) s (struct-copy step s [err (str 0)])))]
    [else                                       ; write-to, append-to: the last step writes it
     ;; ponytail: the innermost redirection wins, the outer file is not created (bash creates it empty)
     (define s (pipeline (cadr as)))
     (define l (last s))
     (append (drop-right s 1)
             (list (if (step-out l) l (struct-copy step l [out (str 0)] [append? (eq? h (N 'append-to))]))))]))

(define (shown s)                               ; ls -l < in > out, as a shell would write it
  (string-join (append (step-argv s)
                       (if (step-in s) (list "<" (step-in s)) '())
                       (if (step-out s) (list (if (step-append? s) ">>" ">") (step-out s)) '())
                       (if (step-err s) (list "2>" (step-err s)) '()))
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

(define (arguments _r _tty?)                    ; (arguments): the script's, from the command line
  (define-values (v _ty)
    (compute (datum->syntax #f `(the (List String) (list ,@(vector->list (current-command-line-arguments)))))))
  (cons 'done v))

(define (keep r _tty?)                          ; (keep file v): v's print, which reads back (B8)
  (define-values (file v) (apply values (explicit r)))
  (define f (vstr-s (force file)))
  (with-handlers ([exn:fail:filesystem? (λ (e) (cons 'failed (failure 'refused (format "save ~a: ~a" f (cond [(regexp-match #rx"system error: ([^;\n]*)" (exn-message e)) => cadr] [else (car (string-split (exn-message e) "\n"))])))))])
    (call-with-output-file f #:exists 'truncate
      (λ (o) (fprintf o "; ~s, saved by banco: (load ~s ~s)\n~a\n"
                      (show-term (car (implicit r))) (show-term (car (implicit r))) f
                      (pretty (show-term v)))))
    (cons 'done (vglob (builtin 'tt) '()))))

(define (contents r _tty?)                      ; (contents file): its text
  (define f (vstr-s (force (car (explicit r)))))
  (with-handlers ([exn:fail:filesystem? (λ (_) (cons 'failed (failure 'refused (format "load ~a: no such file" f))))])
    (cons 'done (vstr (file->string f)))))

(register-request! 'keep keep)
(register-request! 'contents contents)
(register-request! 'process run-proc)
(register-request! 'chdir chdir)
(register-request! 'environment environment)
(register-request! 'variable variable)
(register-request! 'matches matches)
(register-request! 'arguments arguments)

;; Each step's stdout is the next one's stdin, or its file. The last one writes to the terminal
;; (tty?) or is captured. stderr goes to the terminal, or to its file. Like pipefail: the last code ≠ 0 is the
;; outcome. The files are opened before any process starts: one that cannot be opened runs nothing.
(define (spawn steps tty?)
  (flush-output (current-output-port))            ; what banco printed comes before what the process prints
  (define opened '())
  (define errs (make-hash))                       ; one port per stderr file, shared by its steps
  (define (open! s)
    (define in (and (step-in s) (open-input-file (step-in s))))
    (define out (and (step-out s) (open-output-file (step-out s) #:exists (if (step-append? s) 'append 'truncate))))
    (define err (and (step-err s)
                     (hash-ref! errs (step-err s) (λ () (open-output-file (step-err s) #:exists 'truncate)))))
    (set! opened (remove-duplicates (append (filter values (list in out err)) opened) eq?))
    (list in out err))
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
        (apply subprocess (or (cadr f) (if last? out #f)) (or (car f) in) (or (caddr f) err) (locate (car (step-argv s))) (cdr (step-argv s))))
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

