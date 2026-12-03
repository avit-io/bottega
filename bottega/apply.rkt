#lang racket/base
;; apply: one for every world (PRINCIPLES.md L4, B5, B6). eval computes a plan (bottega/lib/plan.rkt);
;; apply walks it: the control (then, branch, or-else…) is here only, and every request, (ask r),
;; goes to the handler of r's line in the table of primitives (Req). A handler is a leaf: it answers,
;; or it says why not, and decides nothing. The answer goes back to eval through bind.
;;
;;   (with-plan thunk)                          the plan's names, as the scope in use knows them
;;   (register-request! name live [dry])        a handler for the Req constructor name: r tty? → outcome
;;   (apply-plan v tty?)                        → (cons 'done value) or (cons 'failed failure)
;;   (dry thunk #:trace emit)                   apply without touching the world (B7, plan): every
;;                                              request goes to its dry handler; or-else and fail emit
;;
;; tty?: nobody reads this step's answer, so a process may talk to the terminal.
;; ponytail: the reader (B4) lives here until prospettiva's render shares the same rule.

(require racket/match racket/list racket/string racket/port racket/pretty json
         bottega/core/state bottega/core/surface bottega/core/elab bottega/core/eval
         bottega/core/print bottega/core/term bottega/core/kernel bottega/data)
(provide with-plan P register-request! apply-plan dry dry? trace! failure
         head explicit implicit strings mk show-term pretty compute compute-step)

;; --- reading values: one API for every world (B5) ---

(define (head v) (match (force v) [(vglob n _) n] [_ #f]))
(define (explicit v) (match (force v) [(vglob _ sp) (for/list ([a sp] #:when (eq? (cdr a) 'e)) (car a))] [_ '()]))
(define (implicit v) (match (force v) [(vglob _ sp) (for/list ([a sp] #:when (eq? (cdr a) 'i)) (car a))] [_ '()]))
(define (mk c . args) (vglob c (for/list ([a args]) (cons a 'e))))

(define (strings v)                             ; a List String, as Racket strings
  (if (eq? (head v) (builtin 'cons))
      (let ([as (explicit v)]) (cons (vstr-s (force (car as))) (strings (cadr as))))
      '()))

;; A value as a term (L1); lists as (list a b), which reads back like (:: a (:: b nil)).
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
;; A term as text that reads back (L1), as a Lisp lays it out: flat if it fits in the line; else
;; the head and its first argument, then each argument on its own line, under the first. A field
;; and its value, #:name "a", are one argument: they are never split.
(define (pretty d [indent 0])
  (define flat (format "~s" d))
  (define width (pretty-print-columns))
  (cond
    [(or (not (pair? d)) (not (list? d)) (<= (+ indent (string-length flat)) width)) flat]
    [else
     (define head (format "~s" (car d)))
     (define units                                  ; an argument, or a field and its value: (prefix . datum)
       (let loop ([xs (cdr d)])
         (cond [(null? xs) '()]
               [(and (keyword? (car xs)) (pair? (cdr xs)))
                (cons (cons (format "~s " (car xs)) (cadr xs)) (loop (cddr xs)))]
               [else (cons (cons "" (car xs)) (loop (cdr xs)))])))
     (define at (if (and (symbol? (car d)) (<= (string-length head) 12))
                    (+ indent 2 (string-length head))     ; under the first argument
                    (+ indent 1)))                        ; a long head: one column in
     (define (unit u) (string-append (car u) (pretty (cdr u) (+ at (string-length (car u))))))
     (define pad (make-string at #\space))
     (cond
       [(null? units) flat]
       [(and (= at (+ indent 2 (string-length head))) (andmap (λ (u) (and (string=? (car u) "") (not (pair? (cdr u))))) units))
        ;; atoms only, (list "get" "pods" "-o" "json"): the line is filled before it breaks
        (define-values (lines last)
          (for/fold ([lines '()] [line ""]) ([u units])
            (define s (format "~s" (cdr u)))
            (cond [(string=? line "") (values lines s)]
                  [(<= (+ at (string-length line) 1 (string-length s)) width) (values lines (string-append line " " s))]
                  [else (values (cons line lines) s)])))
        (string-append "(" head " " (string-join (reverse (cons last lines)) (string-append "\n" pad)) ")")]
       [else
         (string-append "(" head
                        (if (= at (+ indent 1)) (string-append "\n" pad) " ")
                        (string-join (map unit units) (string-append "\n" pad))
                        ")")])]))

;; eval: a form → (values its value, its type).
(define (compute form)
  (define-values (t ty) (infer empty-ctx (parse-expr form)))
  (values (evaluate '() (zonked 0 '() t)) (force ty)))

;; A line of banco is a step (banco/IDEA.md): a value that is not a plan, but that a declared
;; coercion makes one ((ls "-la"), a Proc, by run), is that plan. Otherwise it is the value.
(define (compute-step form)
  (define-values (t ty) (infer empty-ctx (parse-expr form)))
  (define cmd (resolve 'Cmd))
  (define step
    (and cmd (not (eq? (head ty) cmd))
         (coerce-into empty-ctx t ty (vglob cmd (list (cons (meta-value (new-meta! #f #f)) 'e))))))
  (if step
      (let ([tz (zonked 0 '() step)]) (values (evaluate '() tz) (force (kernel-infer '() '() 0 tz))))
      (values (evaluate '() (zonked 0 '() t)) (force ty))))

;; --- the plan's names ---

(define current-plan (make-parameter #f))
(define (P x) (hash-ref (current-plan) x))

;; The plan's names, by the builtin keys bottega/lib/plan binds (plan-ret, plan-done, …): whatever
;; the module that runs the plan calls its own names, a done of its own does not hide the plan's.
(define plan-names '(Cmd Req ret bind then branch or-else fail attempt ask read-as read-term
                     done failed exited missing unreadable refused
                     process chdir environment variable matches arguments keep effect observation place page))
(define (with-plan thunk)
  (parameterize ([current-plan (for/hasheq ([n plan-names])
                                 (values n (builtin (string->symbol (format "plan-~a" n)))))])
    (thunk)))

(define (failure kind . args)                   ; (failure 'exited 2 "ls x") → a Failure value
  (apply mk (P kind) (for/list ([a args]) (if (string? a) (vstr a) (vnum a)))))

;; --- the handlers: one per line of the table, live and dry (B6: the context chooses) ---

(define handlers (make-hasheq))                 ; Req constructor name → (cons live dry)
(define (register-request! name live [dry #f]) (hash-set! handlers name (cons live dry)))

(define dry? (make-parameter #f))
(define current-trace (make-parameter void))
(define (trace! event) ((current-trace) event))
(define (dry thunk #:trace emit) (parameterize ([dry? #t] [current-trace emit]) (thunk)))

(define (true? v) (eq? (head v) (builtin 'true)))

;; --- apply ---

(define (apply-plan v tty?)
  (define as (explicit v))
  (define h (head v))
  (cond
    [(eq? h (P 'ret)) (cons 'done (car as))]
    [(eq? h (P 'bind))
     (match (apply-plan (car as) #f)
       [(cons 'done x) (apply-plan (apply-value (cadr as) x 'e) tty?)]   ; back to eval
       [failed failed])]
    [(eq? h (P 'then))
     (match (apply-plan (car as) tty?)
       [(cons 'done _) (apply-plan (cadr as) tty?)]
       [failed failed])]
    [(eq? h (P 'branch))
     (match (apply-plan (car as) #f)
       [(cons 'done b) (apply-plan (if (true? b) (cadr as) (caddr as)) tty?)]
       [failed failed])]
    [(eq? h (P 'or-else))                         ; if a fails, b, and b's answer
     (cond
       [(dry?) (apply-plan (car as) tty?) (trace! '(or-else)) (apply-plan (cadr as) tty?)]
       [else (match (apply-plan (car as) tty?)
               [(cons 'failed _) (apply-plan (cadr as) tty?)]
               [done done])])]
    [(eq? h (P 'fail))
     (define msg (vstr-s (force (car as))))
     (when (dry?) (trace! (list 'fails msg)))
     (cons 'failed (failure 'refused msg))]
    [(eq? h (P 'attempt))
     (define A (car (implicit v)))
     (define (outcome c x) (vglob (P c) (list (cons A 'i) (cons x 'e))))
     (match (apply-plan (car as) tty?)
       [(cons 'done x) (cons 'done (outcome 'done x))]
       [(cons 'failed f) (cons 'done (outcome 'failed f))])]
    [(eq? h (P 'read-as))
     (match (apply-plan (cadr as) #f)
       [(cons 'done s) (read-value (car as) (vstr-s (force s)))]
       [failed failed])]
    [(eq? h (P 'read-term))
     (match (apply-plan (cadr as) #f)
       [(cons 'done s) (read-term (car as) (vstr-s (force s)))]
       [failed failed])]
    [(eq? h (P 'ask)) (ask (car as) (car (implicit v)) tty?)]
    [else (raise (exn:fail:bottega (format "not a plan: ~s" (show-term v)) (current-continuation-marks) #f))]))

;; The handler of r's line answers. The type of the answer is r's (Req A): a handler that answers
;; with something else is a failure, not a lie, because the kernel checks it as everything read from
;; the world.
(define (ask r A tty?)
  (define n (display-name (head r)))
  (define h (for/first ([(name h) handlers] #:when (eq? (head r) (P name))) h))
  (define answer (and h (if (dry?) (cdr h) (car h))))
  (cond
    [(not answer) (cons 'failed (failure 'missing (format "nobody answers ~a~a" n (if (dry?) " without running" ""))))]
    [else
     (match (answer r tty?)
       [(cons 'done x)
        (with-handlers ([exn:fail:bottega?
                         (λ (_) (cons 'failed (failure 'refused (format "~a was answered with something that is not a ~s" n (show-term A)))))])
          (kernel-check '() '() 0 (reify 0 x) A)
          (cons 'done x))]
       [failed failed])]))

;; --- the reader: JSON → a value, by the common rule (bottega/data.rkt, B4) ---
;; It writes a term, (the A …): the elaborator checks it and the kernel checks it again, so a
;; value that comes from the world is never trusted, only proved.

(define (read-value A text)
  (with-handlers ([unreadable? (λ (u) (cons 'failed (failure 'unreadable (unreadable-msg u))))])
    (define j (with-handlers ([exn:fail:read? (λ (_) (raise (unreadable "the output is not JSON")))])
                (string->jsexpr text)))
    (when (eof-object? j) (raise (unreadable "the output is empty")))
    (the-value A (json->term A j '()))))

;; (the A d), checked by the elaborator and again by the kernel. → (done value); raises unreadable
(define (the-value A d)
  (define-values (t _ty)                       ; a literal the type refuses: «x» is not a valid Port
    (with-handlers ([exn:fail:bottega? (λ (x) (raise (unreadable (exn-message x))))])
      (infer empty-ctx (parse-expr (datum->syntax #f `(the ,(show-term A) ,d))))))
  (define tz (zonked 0 '() t))
  (kernel-check '() '() 0 tz A)
  (cons 'done (evaluate '() tz)))

;; --- the other reader: a term, as bottega prints it (B8). One term, checked as an A, like a line ---
(define (read-term A text)
  (with-handlers ([unreadable? (λ (u) (cons 'failed (failure 'unreadable (unreadable-msg u))))])
    (define in (open-input-string text))
    (define d (with-handlers ([exn:fail:read? (λ (x) (raise (unreadable (format "not a term: ~a" (exn-message x)))))])
                (read in)))
    (when (eof-object? d) (raise (unreadable "no term")))
    (unless (eof-object? (with-handlers ([exn:fail:read? (λ (_) #f)]) (read in)))
      (raise (unreadable "more than one term")))
    (the-value A d)))

