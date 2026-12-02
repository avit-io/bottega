#lang racket/base
;; #lang prospettiva: bottega, whose main is a model: a value for every environment
;; (prospettiva/render.rkt):
;;   racket model.rkt check | plan [ENV] | run DIR   the YAML, on stdout; DIR/<env>/values.yaml

(require (for-syntax racket/base bottega/world-language))
(provide (rename-out [module-begin #%module-begin]) require)

(define-syntax (module-begin stx) (world-module-begin stx #'prospettiva/render))
