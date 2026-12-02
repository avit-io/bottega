#lang racket/base
;; #lang disegno: bottega, whose main is a plan for Dagger (disegno/run.rkt):
;;   racket prog.rkt check | plan | run      the plan as GraphQL, one per outcome of the branches; the work
;; With no moment: run under `dagger api with-session`, plan otherwise.

(require (for-syntax racket/base bottega/world-language))
(provide (rename-out [module-begin #%module-begin]) require)

(define-syntax (module-begin stx) (world-module-begin stx #'disegno/run))
