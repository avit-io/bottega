#lang racket/base
;; Checking a bottega module: the prelude, then its requires (each module once, from its
;; source), then its declarations in order. The modules in a world's lib directory (bottega/lib,
;; disegno/lib…) are the standard library: only there are extern and builtin allowed.
;; ponytail: dependencies are rechecked from source on every check; cache them if it gets slow.
;; ponytail: the first error stops the module.

(require racket/runtime-path racket/path racket/string racket/list racket/match syntax/modresolve
         "core/state.rkt" "core/surface.rkt" "core/define.rkt" "core/ast.rkt" "core/eval.rkt" "core/print.rkt"
         (only-in "core/elab.rkt" infer show empty-ctx) (only-in "core/level.rkt" levels-snapshot levels-restore!))
(provide check-module check-file check-string call-with-checked-file call-with-prelude check-forms
         split-requires spec-module prelude? makes-worlds)

(define-runtime-path lib-dir "lib")
(define-runtime-path prelude-path "lib/prelude.rkt")

(define (normal p) (simplify-path (path->complete-path p)))

(define (prelude? path) (and (path? path) (equal? (normal path) (normal prelude-path))))

;; The curated libraries: the lib directory of every world next to bottega (bottega/lib,
;; disegno/lib, banco/lib…). Nobody registers them: a world is a library (PRINCIPLES.md L5).
(define root (simplify-path (build-path lib-dir 'up 'up)))
(define (in-library? path)
  (and path
       (let*-values ([(dir) (path-only (normal path))]
                     [(world name _) (split-path dir)])
         (and (path? name) (equal? (path->string name) "lib") (path? world)
              (equal? (simplify-path (build-path world 'up)) root)))))


;; --- reading ---

;; The forms of a module file, after its #lang line.
(define (read-module-forms path)
  (call-with-input-file path
    (λ (in)
      (port-count-lines! in)
      (unless (regexp-match? #px"^#lang bottega[ \t]*$" (read-line in)) (error 'bottega "~a: not a bottega module" path))
      (read-forms path in))))

(define (read-forms name in)
  (let loop ([acc '()])
    (define stx (read-syntax name in))
    (if (eof-object? stx) (reverse acc) (loop (cons stx acc)))))

;; (require m …) and (export x …) forms apart from the declarations. → (values module-paths declarations)
(define (headed? name) (λ (f) (let ([d (syntax->datum f)]) (and (pair? d) (eq? (car d) name)))))
(define (split-requires forms)
  (define-values (requires declarations) (partition (headed? 'require) (filter-not (headed? 'export) forms)))
  (values (append-map (λ (r) (cdr (syntax->list r))) requires) declarations))

;; What a world shows to who describes (PRINCIPLES.md M6): (export x …) names its descriptive
;; vocabulary, its own names or ones it requires. A module outside a lib directory that requires it
;; sees those names only; a module in a lib directory, where worlds are made, sees all of it.
;; A type's fields are written short, (from c "alpine") for Container.from, so a world says which
;; of them are vocabulary on the type, once: (export (Container from with-workdir)) shows
;; Container, Container.from and Container.with-workdir, and not Container.with-exec.
;;
;; Who is on the side of who makes worlds: a file in a lib directory, and what a launcher says is
;; (makes-worlds): a test of a world, banco's prompt. It holds for what is launched, not for what
;; that requires.
;; A module in a lib directory that exports nothing shows nothing to who describes: a world says
;; what it shows, and forgetting to is not a way to show it all. (export all-defined) shows what
;; the module defines, and not what it requires: a pure library says so in a line. A module outside
;; a lib directory shows all it sees, which is only what worlds exported to it.
(define (export-names forms)                     ; → the names, or #f: no export form
  (define es (filter (headed? 'export) forms))
  (define (names x)
    (match x
      [(? symbol?) (list x)]
      [(list (? symbol? T) (? symbol? fs) ...) (cons T (for/list ([f fs]) (string->symbol (format "~a.~a" T f))))]
      [_ (oops "export: ~s is not a name, or a type with its fields" x)]))
  (and (pair? es) (append-map names (append-map (λ (e) (cdr (syntax->datum e))) es))))
(define makes-worlds (make-parameter #f))
(define shown (make-weak-hasheq))                ; a module's scope → the part it exports
(define (in-lib-directory? path)
  (and path (let-values ([(_ name __) (split-path (path-only (normal path)))])
              (and (path? name) (equal? (path->string name) "lib")))))

;; A require spec: a module, or a part of what it shows, as in Racket: (only-in m x …),
;; (except-in m x …), (prefix-in p: m). Two libraries may well define the same name.
;; ponytail: not nested ((prefix-in p: (only-in m x)) is not read); when someone needs it.
(define (spec-module d)
  (match d
    [(list* (or 'only-in 'except-in) m _) m]
    [(list 'prefix-in _ m) m]
    [_ d]))

;; The part of a module's scope its spec lets in.
(define (spec-scope d s)
  (define (known! xs)
    (for ([x xs]) (unless (hash-ref s x #f) (oops "require: ~a has no ~a" (spec-module d) x))))
  (match d
    [(list* 'only-in _ xs)   (known! xs) (for/hasheq ([x xs]) (values x (hash-ref s x)))]
    [(list* 'except-in _ xs) (known! xs) (for/hasheq ([(x n) s] #:unless (memq x xs)) (values x n))]
    [(list 'prefix-in p _)   (for/hasheq ([(x n) s]) (values (string->symbol (format "~a~a" p x)) n))]
    [_ s]))

;; --- checking ---

;; path: the module's file, or #f (a string: relative requires resolve from the current directory).
;; → the module's hover tooltips.
(define (check-module path forms)
  (with-fresh-state (λ () (check-module* path forms))))

;; Checks the file, then calls thunk in the checked state: the runner evaluates main there.
(define (call-with-checked-file path thunk)
  (with-fresh-state (λ () (check-module* path (read-module-forms path)) (thunk))))

;; The module is checked in the current scope: after the check it is the module's, for the runner.
(define (check-module* path forms)
  (filter values (check-forms path forms (make-hash))))

;; Every module sees the prelude, and what it requires. A session (banco) checks line after line
;; in one scope: it imports the prelude once, then passes #:prelude #f.
(define (check-forms path forms loaded #:prelude [with-prelude? (not (prelude? path))])
  (define-values (specs declarations) (split-requires forms))
  (define sees-how? (or (makes-worlds) (in-lib-directory? path)))
  (when with-prelude? (import-prelude! loaded))
  (for ([s specs])
    (at (syntax-loc s)
      (define file (with-handlers ([exn:fail? (λ (_) #f)])
                     (resolve-module-path (spec-module (syntax->datum s)) (and path (normal path)))))
      (unless (and file (file-exists? file)) (oops "require: module ~s not found" (spec-module (syntax->datum s))))
      (define all (load-dependency! file loaded))
      (import-scope! (spec-scope (syntax->datum s) (if sees-how? all (hash-ref shown all all))))))
  (parameterize ([privileged (in-library? path)]
                 [module-exports (export-names forms)]
                 [current-origin (if path (path->string (file-name-from-path path)) "<string>")])
    (for/list ([d (with-handlers ([exn:fail:bottega:no-claim? suggest-claim]) (parse-program declarations))])
      (check-declaration d)
      (tooltip d))))

;; A define without its claim: if the body's type can be inferred, the error says the claim to
;; write, (claim x Nat). Only said: the declaration is refused as before, and nothing is kept of
;; the attempt (its level constraints are put back).
(define (suggest-claim e)
  (define body (exn:fail:bottega:no-claim-body e))
  (define levels (levels-snapshot))
  (define type
    (and body (with-handlers ([exn:fail? (λ (_) #f)])
                (let-values ([(_ ty) (infer empty-ctx body)]) (show empty-ctx ty)))))
  (levels-restore! levels)
  (define (unsolved? d)                         ; a metavariable left, ?12: not a claim one can write
    (cond [(symbol? d) (regexp-match? #rx"^\\?" (symbol->string d))]
          [(pair? d) (or (unsolved? (car d)) (unsolved? (cdr d)))]
          [else #f]))
  (if (and type (not (unsolved? type)))
      (let ([name (exn:fail:bottega:no-claim-name e)])
        (at (exn:fail:bottega-where e) (oops "~a: the claim is missing; write (claim ~a ~s)" name name type)))
      (raise e)))

;; What the editor shows on hover over a declaration: the type of the name it declares.
;; → (vector syntax start end text), positions from 0, as DrRacket's check-syntax wants; or #f.
;; ponytail: on the whole declaration; per-name positions when the surface keeps them.
(define (tooltip d)
  (define-values (loc name)
    (match d
      [(d-define loc n _ _ _) (values loc n)]
      [(d-data loc n _ _) (values loc n)]
      [(d-extern loc n _ _) (values loc n)]
      [_ (values #f #f)]))
  (and loc (srcloc-position loc) (srcloc-span loc) (lookup (scope-ref name))
       (vector (datum->syntax #f name loc) (sub1 (srcloc-position loc)) (+ (sub1 (srcloc-position loc)) (srcloc-span loc))
               (format "~a : ~s" name (term->sexp '() (reify 0 (global-type (lookup (scope-ref name)))))))))

;; Checks a required module once, in a scope of its own. → that scope: what it makes visible.
(define (load-dependency! path loaded)
  (define key (normal path))
  (define seen (hash-ref loaded key #f))
  (when (eq? seen 'checking) (oops "require: ~a requires itself" path))
  (or seen
      (parameterize ([current-scope (make-hasheq)] [current-own (make-hasheq)] [makes-worlds #f])
        (hash-set! loaded key 'checking)
        (define forms (read-module-forms path))
        (check-forms path forms loaded)
        (define names (export-names forms))
        (cond
          [names
           (define listed (remq 'all-defined names))
           (hash-set! shown (current-scope)
                      (for/hasheq ([x (if (memq 'all-defined names) (append (hash-keys (current-own)) listed) listed)])
                        (values x (hash-ref (current-scope) x (λ () (oops "export: ~a has no ~a" path x))))))]
          [(and (in-lib-directory? path) (not (prelude? path))) (hash-set! shown (current-scope) (hasheq))])
        (hash-set! loaded key (current-scope))
        (current-scope))))

(define (check-file path) (check-module path (read-module-forms path)))

(define (check-string s) (check-module #f (read-forms "<string>" (let ([in (open-input-string s)]) (port-count-lines! in) in))))

;; For tests that look inside: a fresh state with the prelude loaded.
(define (call-with-prelude thunk)
  (with-fresh-state (λ () (import-prelude! (make-hash)) (thunk))))

;; The prelude comes in sealed: its names cannot be redefined (state.rkt).
(define (import-prelude! loaded)
  (define s (load-dependency! prelude-path loaded))
  (seal! s)
  (import-scope! s))
