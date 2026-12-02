#lang racket/base
;; apply: one for every world (PRINCIPLES.md L4, B5, B6). eval computes a plan (bottega/lib/plan.rkt);
;; apply walks it: the control (then, branch, otherwise…) is here only, and every request, (ask r),
;; goes to the handler of r's line in the table of primitives (Req). A handler is a leaf: it answers,
;; or it says why not, and decides nothing. The answer goes back to eval through bind.
;;
;;   (with-plan thunk)                          the plan's names, as the scope in use knows them
;;   (register-request! name live [dry])        a handler for the Req constructor name: r tty? → outcome
;;   (apply-plan v tty?)                        → (cons 'done value) or (cons 'failed failure)
;;   (dry thunk #:trace emit)                   apply without touching the world (B7, plan): every
;;                                              request goes to its dry handler; otherwise and fail emit
;;
;; tty?: nobody reads this step's answer, so a process may talk to the terminal.
;; ponytail: the reader (B4) lives here until prospettiva's render shares the same rule.

(require racket/match racket/list racket/string racket/port racket/pretty json
         bottega/core/state bottega/core/surface bottega/core/elab bottega/core/eval
         bottega/core/print bottega/core/term bottega/core/kernel)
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
(define (pretty d) (string-trim (with-output-to-string (λ () (pretty-write d))) #:left? #f))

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

;; bottega/lib/plan must be in scope (required by the session).
(define (with-plan thunk)
  (parameterize ([current-plan (for/hasheq ([n '(Cmd Req ret bind then branch otherwise fail attempt ask read-as
                                                   done failed exited missing unreadable refused
                                                   process chdir environment variable matches effect observation place)])
                                 (values n (resolve n)))])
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
    [(eq? h (P 'otherwise))                       ; if a fails, b; then a's failure
     (cond
       [(dry?) (begin0 (apply-plan (car as) tty?) (trace! '(otherwise)) (apply-plan (cadr as) tty?))]
       [else (match (apply-plan (car as) tty?)
               [(cons 'failed f) (apply-plan (cadr as) tty?) (cons 'failed f)]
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

;; --- the reader: JSON → a value, led by the type (B4) ---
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
  (with-handlers ([unreadable? (λ (u) (cons 'failed (failure 'unreadable (unreadable-msg u))))])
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
    [else (raise (unreadable (format "~a: cannot read a ~s yet" (where path) (show-term a))))]))
