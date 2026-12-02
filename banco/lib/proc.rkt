#lang bottega
; banco's descriptions: processes (banco/IDEA.md). Pure data; the plan hands them to the world
; with (ask (process p)) (bottega/lib/plan.rkt).

(require bottega/lib/text)

(record Out (code Nat) (stdout String))

; argv, pipes of bytes between them, and files: (write-to "out.txt" (into (exec "ls" nil) (exec "sort" nil)))
; writes the pipe's output there, append-to adds to the end; (read-from "in.txt" (exec "wc" (list "-l")))
; reads it. (errors-to "err.txt" p) writes the stderr of every program of p there; quiet drops it.
; A path is from the directory the steps run in.
(data Proc
  (exec      String (List String))
  (into      Proc Proc)
  (write-to  String Proc)
  (append-to String Proc)
  (read-from String Proc)
  (errors-to String Proc))

(claim quiet (→ Proc Proc))
(define (quiet p) (errors-to "/dev/null" p))

; The handlers of banco's world (banco/world.rkt) read a Proc by these keys, whatever the names
; are in the module that runs the plan.
(builtin proc-exec exec)
(builtin proc-into into)
(builtin proc-write-to write-to)
(builtin proc-append-to append-to)
(builtin proc-read-from read-from)
(builtin proc-errors-to errors-to)
(builtin proc-out out)
