#lang racket/base
;; What #lang ponteggio adds to bottega: a surface (ponteggio/surface.rkt) that writes a place as
;; sections, and the right to require prospettiva modules, where ponteggio/lib lives.

(require "surface.rkt")
(provide languages surfaces)

(define languages '("bottega" "prospettiva" "ponteggio"))
(define surfaces (hash "ponteggio" ponteggio-surface))
