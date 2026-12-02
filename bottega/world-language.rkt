#lang racket/base
;; The #lang of a world (disegno, prospettiva, affresco): bottega, read the same way, whose main
;; submodule hands the module to the world's runner (bottega/runner.rkt: check, plan, run). A
;; #lang says how a file is read and what its main does, never what it means (PRINCIPLES.md L5).
;;   (define-syntax (module-begin stx) (world-module-begin stx #'disegno/run))

(require racket/base "check.rkt" (for-template racket/base))   ; the template is read where the module is
(provide world-module-begin)

(define (world-module-begin stx runner)
  (syntax-case stx ()
    [(_ form ...)
     (let* ([forms (syntax->list #'(form ...))]
            [source (and (pair? forms) (path? (syntax-source (car forms))) (syntax-source (car forms)))])
       (define tooltips (check-module source forms))
       (define-values (specs _) (split-requires forms))
       (define has-main? (for/or ([f forms]) (let ([d (syntax->datum f)]) (and (pair? d) (eq? (car d) 'claim) (pair? (cdr d)) (eq? (cadr d) 'main)))))
       (with-syntax ([(spec ...) (cons #'bottega/lib/prelude specs)]
                     [hover (syntax-property #'(void) 'mouse-over-tooltips tooltips)]
                     [file (and source (path->string source))]
                     [runner runner]
                     [main-program (datum->syntax runner 'main-program)])   ; as the runner's require binds it
         (if (and has-main? source)
             #'(#%module-begin
                (require spec ...)
                hover
                (module+ main
                  (require runner)
                  (main-program file)))
             #'(#%module-begin (require spec ...) hover))))]))
