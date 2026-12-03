#lang racket/base
;; #lang bottega: a module of bottega declarations. It is checked when it is compiled, so an
;; error stops compilation at its position (raco make, DrRacket, racket-langserver).
;; Racket only sees the requires: bottega modules compile in dependency order and recompile
;; when a dependency changes.

(require (for-syntax racket/base "check.rkt"))
(provide (rename-out [module-begin #%module-begin]) require)

(define-syntax (module-begin stx)
  (syntax-case stx ()
    [(_ form ...)
     (let* ([forms (syntax->list #'(form ...))]
            [source (and (pair? forms) (syntax-source (car forms)))])
       (define tooltips (check-module (and (path? source) source) forms))
       ;; the prelude is implicit; requiring it too makes a change to it recompile every module
       (let-values ([(specs _) (split-requires forms)])
         ;; the hover tooltips ride on an expression of the body, where check-syntax finds them
         (with-syntax ([(spec ...) (let ([paths (map (λ (s) (datum->syntax s (spec-module (syntax->datum s)) s)) specs)])   ; Racket sees the module: names are bottega's
                                      (if (prelude? source) paths (cons #'bottega/lib/prelude paths)))]
                       [hover (syntax-property #'(void) 'mouse-over-tooltips tooltips)]
                       [file (and (path? source) (path->string source))])
           ;; a module with a main is a program: running it hands it to whom main's type says
           (if (and (path? source) (has-main? forms))
               #'(#%module-begin (require spec ...) hover
                  (module+ main (require bottega/run) (run-file file)))
               #'(#%module-begin (require spec ...) hover)))))]))

(define-for-syntax (has-main? forms)
  (for/or ([f forms])
    (let ([d (syntax->datum f)]) (and (pair? d) (eq? (car d) 'claim) (pair? (cdr d)) (eq? (cadr d) 'main)))))
