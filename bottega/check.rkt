#lang racket/base
;; Checking a bottega module: the prelude, then its requires (each module once, from its
;; source), then its declarations in order. The modules in a world's lib directory (bottega/lib,
;; disegno/lib…) are the standard library: only there are extern and builtin allowed.
;; ponytail: dependencies are rechecked from source on every check; cache them if it gets slow.
;; ponytail: the first error stops the module.

(require racket/runtime-path racket/path racket/string racket/list racket/match syntax/modresolve
         "core/state.rkt" "core/surface.rkt" "core/define.rkt" "core/ast.rkt" "core/eval.rkt" "core/print.rkt")
(provide check-module check-file check-string call-with-checked-file call-with-prelude check-forms
         split-requires prelude? current-implicit)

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

;; The modules a dialect's programs require without saying so (affresco: its Html).
(define current-implicit (make-parameter '()))

;; A notation (PRINCIPLES.md L5): #lang X reads a file with X/surface.rkt's surface, a procedure
;; from the module's forms to bottega forms (ponteggio: (tools (go "1.24")) becomes a Place), if
;; X has one. It says how a file is read, never what it means; any module may require any other.
(define (surface-of lang)
  (with-handlers ([exn:fail:filesystem:missing-module? (λ (_) values)]
                  [exn:fail:contract? (λ (_) values)])          ; X/surface.rkt without a surface
    (dynamic-require (string->symbol (format "~a/surface" lang)) 'surface)))

;; --- reading ---

;; The forms of a module file, after its #lang line.
(define (read-module-forms path)
  (call-with-input-file path
    (λ (in)
      (port-count-lines! in)
      (define lang (let ([m (regexp-match #px"^#lang ([a-z]+)[ \t]*$" (read-line in))]) (and m (cadr m))))
      (unless lang (error 'bottega "~a: not a bottega module" path))
      ((surface-of lang) (read-forms path in)))))

(define (read-forms name in)
  (let loop ([acc '()])
    (define stx (read-syntax name in))
    (if (eof-object? stx) (reverse acc) (loop (cons stx acc)))))

;; (require m …) forms apart from the declarations. → (values module-paths declarations)
(define (split-requires forms)
  (define-values (requires declarations)
    (partition (λ (f) (let ([d (syntax->datum f)]) (and (pair? d) (eq? (car d) 'require)))) forms))
  (values (append-map (λ (r) (cdr (syntax->list r))) requires) declarations))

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
  (when with-prelude? (import-scope! (load-dependency! prelude-path loaded)))
  (unless (in-library? path)
    (for ([m (current-implicit)]) (import-scope! (load-dependency! (resolve-module-path m #f) loaded))))
  (for ([s specs])
    (at (syntax-loc s)
      (define file (with-handlers ([exn:fail? (λ (_) #f)])
                     (resolve-module-path (syntax->datum s) (and path (normal path)))))
      (unless (and file (file-exists? file)) (oops "require: module ~s not found" (syntax->datum s)))
      (import-scope! (load-dependency! file loaded))))
  (parameterize ([privileged (in-library? path)]
                 [current-origin (if path (path->string (file-name-from-path path)) "<string>")])
    (for/list ([d (parse-program declarations)])
      (check-declaration d)
      (tooltip d))))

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
      (parameterize ([current-scope (make-hasheq)] [current-own (make-hasheq)])
        (hash-set! loaded key 'checking)
        (check-forms path (read-module-forms path) loaded)
        (hash-set! loaded key (current-scope))
        (current-scope))))

(define (check-file path) (check-module path (read-module-forms path)))

(define (check-string s) (check-module #f (read-forms "<string>" (let ([in (open-input-string s)]) (port-count-lines! in) in))))

;; For tests that look inside: a fresh state with the prelude loaded.
(define (call-with-prelude thunk)
  (with-fresh-state (λ () (import-scope! (load-dependency! prelude-path (make-hash))) (thunk))))
