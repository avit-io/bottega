#lang racket/base
;; Reading a place: a ponteggio.rkt (#lang ponteggio) or a term.rkt (#lang prospettiva), checked,
;; a value of it as JSON data: the-place, or another (converged).

(require json prospettiva/render)
(provide read-place read-value)

(define (read-value file name)
  (string->jsexpr (value-json file name)))

(define (read-place file) (read-value file 'the-place))
