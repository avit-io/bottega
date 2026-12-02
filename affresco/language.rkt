#lang racket/base
;; #lang affresco: bottega, whose main is a Program (affresco/run.rkt). Html and Program come
;; from (require affresco/lib/html), as any library:
;;   racket app.rkt check | plan | run PORT   the initial view, as HTML; the program, on localhost:PORT

(require (for-syntax racket/base bottega/world-language))
(provide (rename-out [module-begin #%module-begin]) require)

(define-syntax (module-begin stx) (world-module-begin stx #'affresco/run))
