#lang racket/base
;; #lang ponteggio: a place (ARCHITECTURE.md §3), written as sections. The module is rewritten by
;; the surface and checked when it is compiled; ponteggio/compose.rkt and bottega.lib.ponteggio
;; read its value, the-place.

(require (for-syntax racket/base bottega/check "dialect.rkt" "surface.rkt"))
(provide (rename-out [module-begin #%module-begin]))

(define-syntax (module-begin stx)
  (syntax-case stx ()
    [(_ form ...)
     (let* ([forms (syntax->list #'(form ...))]
            [source (and (pair? forms) (path? (syntax-source (car forms))) (syntax-source (car forms)))]
            [tooltips (parameterize ([current-languages languages] [current-surfaces surfaces])
                        (check-module source (ponteggio-surface forms)))])
       (with-syntax ([hover (syntax-property #'(void) 'mouse-over-tooltips tooltips)])
         #'(#%module-begin
            (require bottega/lib/prelude ponteggio/lib)
            hover)))]))
