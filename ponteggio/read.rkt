#lang racket/base
;; Reading a place: a ponteggio.rkt (#lang ponteggio) or a term.rkt (#lang prospettiva), checked,
;; a value of it as JSON data: the-place, or another (converged).

(require json bottega/check prospettiva/render "dialect.rkt")
(provide read-place read-value)

(define (read-value file name)
  (parameterize ([current-surfaces surfaces])
    (string->jsexpr (value-json file name #:languages languages))))

(define (read-place file) (read-value file 'the-place))
