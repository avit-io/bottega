#lang racket/base
;; Who runs a module's main: its type says (PRINCIPLES.md B6), not its #lang. The result of main,
;; after its arguments, in normal form:
;;   (Cmd A)              a plan: the common apply (disegno/run.rkt, Dagger the handler of its effects)
;;   (Program M Msg R)    a program: served (affresco/run.rkt)
;;   anything else        a value: projected as data, one per environment (prospettiva/render.rkt)
;; The runners are loaded when they are needed: bottega does not depend on its worlds.
;; ponytail: a fixed table of three keys; a type that names its runner when a fourth world comes.

(require racket/match "check.rkt" "core/state.rkt" "core/term.rkt" "core/eval.rkt")
(provide run-file)

(define (result-head file)
  (call-with-checked-file file
    (λ ()
      (define main (or (resolve 'main) (oops "main is missing")))
      ;; the type itself, by its key: a type of the module that is also called Cmd is not a plan
      (let peel ([t (force (global-type (lookup main)))] [l 0])
        (match t
          [(vpi _ _ _ _ _) (peel (force (pi-codomain t (vvar l))) (+ l 1))]
          [(vglob n _) (builtin-key n)]
          [_ #f])))))

(define (run-file file)
  (define runner
    (with-handlers ([exn:fail:bottega? (λ (e) (eprintf "~a\n" (exn-message e)) (exit 1))])
      (case (result-head file)
        [(plan-Cmd) 'disegno/run]
        [(program-type) 'affresco/run]
        [else 'prospettiva/render])))
  ((dynamic-require runner 'main-program) file))
