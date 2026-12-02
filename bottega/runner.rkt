#lang racket/base
;; The three moments (PRINCIPLES.md B7), with the same names in every world. A module with a main:
;;   racket file.rkt check         types and theorems (compiling the module already checks them)
;;   racket file.rkt plan [args]   main, shown in its world's projection: nothing runs
;;   racket file.rkt run [args]    main, applied
;; A world gives only what plan and run do with its main, and how they read their arguments.

(require racket/match "check.rkt" "core/state.rkt")
(provide run-main usage!)

(define current-usage (make-parameter ""))

;; Wrong arguments to a moment: say how it is called, exit 2.
(define (usage!)
  (eprintf "usage: racket ~a\n" (current-usage))
  (exit 2))

;; file: the module. plan, run: procedures of the arguments after the moment's name, called in
;; the checked module. usage: e.g. "model.rkt check | plan [ENV] | run DIR". default: the moment
;; with no name. around: a procedure of a thunk, for what a world sets up around the whole run.
(define (run-main file #:plan plan #:run run #:usage usage
                  #:default [default 'plan] #:around [around (λ (thunk) (thunk))])
  (parameterize ([current-usage usage])
    (define-values (moment args)
      (match (vector->list (current-command-line-arguments))
        ['() (values default '())]
        [(cons (and m (or "check" "plan" "run")) rest) (values (string->symbol m) rest)]
        [_ (usage!)]))
    (with-handlers ([exn:fail:bottega? (λ (e) (eprintf "~a\n" (exn-message e)) (exit 1))])
      (around
       (λ ()
         (call-with-checked-file file
           (λ ()
             (case moment
               [(check) (if (null? args) (displayln "checked: types and theorems") (usage!))]
               [(plan) (plan args)]
               [(run) (run args)]))))))))
