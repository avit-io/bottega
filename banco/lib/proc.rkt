#lang bottega
; banco's descriptions: processes (banco/IDEA.md). Pure data; the plan hands them to the world
; with (ask (process p)) (bottega/lib/plan.rkt).

(require bottega/lib/text)

(record Out (code Nat) (stdout String))

; argv, and pipes of bytes between them.
(data Proc
  (exec String (List String))
  (into Proc Proc))
