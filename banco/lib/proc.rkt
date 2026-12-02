#lang bottega
; banco's descriptions: processes (banco/IDEA.md). Pure data; the plan hands them to the world
; with (ask (process p)) (bottega/lib/plan.rkt).

(require bottega/lib/text)

(record Out (code Nat) (stdout String))

; argv, pipes of bytes between them, and files: (write-to "out.txt" (into (exec "ls" nil) (exec "sort" nil)))
; writes the pipe's output there, append-to adds to the end; (read-from "in.txt" (exec "wc" (list "-l")))
; reads it.
; A path is from the directory the steps run in.
(data Proc
  (exec      String (List String))
  (into      Proc Proc)
  (write-to  String Proc)
  (append-to String Proc)
  (read-from String Proc))
