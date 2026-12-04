#lang racket/base
;; The checker's state: errors with positions, globals, builtins and metavariables.
;; Everything lives in parameters, so every check starts from a clean slate (with-fresh-state).

(require racket/list racket/string)
(provide (struct-out exn:fail:bottega) here at oops
         (struct-out global) lookup define-global! global-kind? constructor?
         current-scope current-own current-origin resolve scope-ref declare! import-scope! display-name
         name-of builtin-name seal!
         builtin-key-kind builtin builtin? builtin-key bind-builtin!
         coercions add-coercion! module-exports kept-coercion?
         privileged
         new-meta! meta-solution meta-name meta-type solve-meta! metas-snapshot metas-restore!
         record-signature! signature-of
         current-schemes current-declared
         fresh-number!
         open-data? mark-open! prop-data? mark-prop!
         with-fresh-state)

;; --- errors ---------------------------------------------------------------------------------

;; A language error. It carries the source location, so DrRacket and raco show where it is.
(struct exn:fail:bottega exn:fail (where)
  #:property prop:exn:srclocs
  (λ (e) (if (exn:fail:bottega-where e) (list (exn:fail:bottega-where e)) '())))

(define here (make-parameter #f))          ; srcloc of the form being elaborated, or #f

(define-syntax-rule (at loc body ...)      ; elaborate body with loc as the current position
  (let ([l loc]) (if l (parameterize ([here l]) body ...) (let () body ...))))

(define (oops fmt . args)
  (define msg (apply format fmt args))
  (define loc (here))
  (define where (and loc (srcloc->string loc)))  ; a term built by a program has a position without a source
  (raise (exn:fail:bottega (if where (string-append where ": " msg) msg)
                           (current-continuation-marks)
                           loc)))

;; --- globals --------------------------------------------------------------------------------

;; kind  'data    info: the names of its constructors
;;       'con     info: the name of its data
;;       'def     info: (arity . run-time clauses), #f while the define is being checked
;;       'extern  info: (spec . explicit argument names)
(struct global (kind type [info #:mutable]))

(define current-globals (make-parameter (make-hasheq)))

(define (lookup name) (and (symbol? name) (hash-ref (current-globals) name #f)))
(define (define-global! name g)
  (hash-set! (current-globals) name g)
  (when (current-declared) (set-box! (current-declared) (cons name (unbox (current-declared))))))

;; The level scheme of a global whose type has level variables (level.rkt): name → (vars
;; constraints type-term). current-declared: the globals the declaration being checked defines.
(define current-schemes (make-parameter (make-hasheq)))
(define current-declared (make-parameter #f))
(define (global-kind? name kind) (let ([g (lookup name)]) (and g (eq? (global-kind g) kind))))
(define (constructor? name) (global-kind? name 'con))

;; An open data: other modules add constructors to it (extend), so a match on it always needs a
;; case _ (define.rkt, cover), and it is never empty.
(define current-open (make-parameter (make-hasheq)))
(define (open-data? name) (hash-ref (current-open) name #f))
(define (mark-open! name) (hash-set! (current-open) name #t))

;; A data written with Prop where its signature ends, (data ≤ : (→ Nat Nat Prop) …): its values are
;; proofs. Prop is Type with this mark: no proof irrelevance, no universe of its own. What is a
;; proposition is said in one place, proposition? (eval.rkt).
(define current-props (make-parameter (make-hasheq)))
(define (prop-data? name) (hash-ref (current-props) name #f))
(define (mark-prop! name) (hash-set! (current-props) name #t))

;; --- names: every module has its own ---------------------------------------------------------

;; A global has an internal name, unique; a module's scope maps the names written in it to the
;; internal ones: its own, and those of the modules it requires (and they require). A name keeps
;; itself as internal name the first time it is defined; one that hides another, from a required
;; module, becomes %name~n, and is printed as name. Two required modules with the same name
;; leave it ambiguous: a list of internal names, an error only where it is used.
(define current-scope (make-parameter (make-hasheq)))   ; name → internal name, or a list if ambiguous
(define current-own (make-parameter (make-hasheq)))     ; the names this module defines
(define current-origin (make-parameter "<string>"))     ; the module being checked, for messages
(define current-names (make-parameter (make-hasheq)))   ; internal name → (name . module)

;; The internal name of a name written in this module; #f if unknown, an error if ambiguous.
(define (resolve x)
  (define n (scope-ref x))
  (if (pair? n)
      (oops "~a is ambiguous: ~a" x (string-join (sort (map origin-of n) string<?) ", "))
      n))
;; What the core writes for a global when it makes up syntax (cond, string-append, a list, auto):
;; a name no module can write, so nothing in scope hides it, neither a define nor a variable.
(define written (make-weak-hasheq))               ; that name → the internal name
(define (name-of n)
  (define s (string->uninterned-symbol (symbol->string (display-name n))))
  (hash-set! written s n)
  s)
(define (builtin-name key what)
  (name-of (or (builtin key) (oops "~a: the library that defines it is not required" what))))

(define (scope-ref x)
  (or (hash-ref written x #f) (hash-ref (current-scope) x (λ () (and (core-name? x) x)))))
(define (core-name? x) (and (symbol? x) (regexp-match? #rx"^%" (symbol->string x))))

(define (display-name n) (car (hash-ref (current-names) n (λ () (list n)))))
(define (origin-of n) (cdr (hash-ref (current-names) n (λ () (cons n "?")))))

;; A new name of this module: → its internal name.
;; The names of the prelude, and those the core knows by a key, are the notation of the logic:
;; a module that hid ≡, refl or So could show a theorem that says something else.
(define current-sealed (make-parameter (make-hasheq)))   ; internal name → #t
(define (seal! scope) (for ([n (in-hash-values scope)] #:when (symbol? n)) (hash-set! (current-sealed) n #t)))
(define (sealed? n) (and (symbol? n) (or (hash-ref (current-sealed) n #f) (builtin-key-kind (builtin-key n)))))

(define (declare! x)
  (when (hash-ref (current-own) x #f) (oops "~a is already defined" x))
  (when (sealed? (hash-ref (current-scope) x #f)) (oops "~a is a name of the core: it cannot be redefined" x))
  (define n (if (lookup x) (string->symbol (format "%~a~~~a" x (fresh-number!))) x))
  (hash-set! (current-own) x #t)
  (hash-set! (current-scope) x n)
  (hash-set! (current-names) n (cons x (current-origin)))
  n)

;; What a required module sees becomes visible here.
(define (import-scope! s)
  (define (names v) (if (pair? v) v (list v)))
  (for ([(x n) s])
    (define old (hash-ref (current-scope) x #f))
    (hash-set! (current-scope) x
               (cond [(or (not old) (equal? old n)) n]
                     [else (remove-duplicates (append (names old) (names n)))]))))

;; --- builtins -------------------------------------------------------------------------------

;; The library names the core knows about, like Agda's BUILTIN. The core's keys are a closed list;
;; the library binds each key to one of its names with (builtin key name). So the checker never
;; names the library: numerals, strings, paths, lists, auto and acceleration go through here.
;; key → the kind of global it must name. A library may also bind a key of its own (disegno: Obj,
;; affresco: the view's nodes), so that its handler finds a constructor whatever it is called: the
;; core does not know those keys, and checks no kind for them (PRINCIPLES.md L5).
(define (builtin-key-kind key) (hash-ref builtin-keys key #f))
(define builtin-keys
  (make-hasheq
   '((nat . data) (zero . con) (suc . con)
    (bool . data) (true . con) (false . con)
    (unit . data) (tt . con) (empty . data) (eq . data) (refl . con) (sigma . data)
    (list . data) (nil . con) (cons . con) (nothing . con) (just . con)
    (string . extern)
    (abs . data) (root . con) (slash . con) (rel . data) (here . con) (step . con) (segment . data)
    (duration . data) (instant . data) (ip . data) (cidr . data)
    (if . def) (concat . extern)
    (plus . def) (monus . def) (times . def) (leq? . def) (lt? . def) (nat-eq? . def) (pow2 . def))))

(define current-builtins (make-parameter (make-hasheq)))     ; key → name
(define current-builtin-of (make-parameter (make-hasheq)))   ; name → key

(define (builtin key) (hash-ref (current-builtins) key #f))
(define (builtin? name key) (and name (eq? name (builtin key))))
(define (builtin-key name) (hash-ref (current-builtin-of) name #f))
(define (bind-builtin! key name)
  (hash-set! (current-builtins) key name)
  (hash-set! (current-builtin-of) name key))

;; The declared coercions, (coercion run): functions the elaborator inserts where their domain is
;; found and their codomain expected (elab.rkt), as Lean's Coe. Newest first.
(define current-coercions (make-parameter (box '())))
(define (coercions) (unbox (current-coercions)))
(define (add-coercion! f)
  (set-box! (current-coercions) (cons f (coercions)))
  (define shows (or (module-exports) (quote ())))    ; a library that exports nothing keeps it too
  (unless (or (memq (quote all-defined) shows) (memq (display-name f) shows)) (hash-set! (current-kept) f #t)))
;; A coercion its module does not export is kept for who makes worlds: it is inserted only where
;; its name could be written (elab.rkt). module-exports: what the module being checked exports,
;; or #f if it says nothing (check.rkt).
(define module-exports (make-parameter #f))
(define current-kept (make-parameter (make-hasheq)))
(define (kept-coercion? f) (hash-ref (current-kept) f #f))

;; extern and builtin are reserved to the standard library.
(define privileged (make-parameter #f))

;; --- metavariables --------------------------------------------------------------------------

;; A hole the elaborator fills by unification. name and type are known for pattern variables.
(struct hole ([solution #:mutable] name type))

(define current-metas (make-parameter (make-hasheqv)))   ; id → hole

(define (new-meta! name type)
  (define id (+ 1 (hash-count (current-metas))))
  (hash-set! (current-metas) id (hole #f name type))
  id)

(define (meta-solution id) (hole-solution (hash-ref (current-metas) id)))
(define (meta-name id) (hole-name (hash-ref (current-metas) id)))
(define (meta-type id) (hole-type (hash-ref (current-metas) id)))
(define (solve-meta! id v) (set-hole-solution! (hash-ref (current-metas) id) v))
(define (metas-snapshot) (for/list ([h (in-hash-values (current-metas))]) (cons h (hole-solution h))))
(define (metas-restore! s) (for ([p s]) (set-hole-solution! (car p) (cdr p))))

;; --- signatures, as written ------------------------------------------------------------------

;; A define's elaborated signature, not reduced: (Host ".") stays Host, not Directory. The
;; runner reads main's inputs from it.
(define current-signatures (make-parameter (make-hasheq)))
(define (record-signature! name t) (hash-set! (current-signatures) name t))
(define (signature-of name) (hash-ref (current-signatures) name #f))

;; --- fresh names ----------------------------------------------------------------------------

(define current-counter (make-parameter (box 0)))
(define (fresh-number!)
  (define b (current-counter))
  (set-box! b (+ 1 (unbox b)))
  (unbox b))

(define (with-fresh-state thunk)
  (parameterize ([current-globals (make-hasheq)]
                 [current-open (make-hasheq)]
                 [current-props (make-hasheq)]
                 [current-builtins (make-hasheq)]
                 [current-builtin-of (make-hasheq)]
                 [current-coercions (box '())]
                 [current-kept (make-hasheq)]
                 [current-metas (make-hasheqv)]
                 [current-signatures (make-hasheq)]
                 [current-schemes (make-hasheq)]
                 [current-counter (box 0)]
                 [current-scope (make-hasheq)]
                 [current-own (make-hasheq)]
                 [current-sealed (make-hasheq)]
                 [current-names (make-hasheq)])
    (thunk)))
