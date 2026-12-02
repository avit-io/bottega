#lang bottega
; banco's world: processes (banco/IDEA.md). Only descriptions and the requests that hand them to
; the world: the plan itself is bottega's (bottega/lib/plan.rkt).

(require bottega/lib/text bottega/lib/plan)

(record Out (code Nat) (stdout String))

; --- processes: argv, and pipes of bytes between them ---

(data Proc
  (exec String (List String))
  (into Proc Proc))

(record Chdir (dir String))

; A program at the prompt is a Cmd Out: (git "status") is (run (exec "git" (list "status"))).
; Only inside into it stays a Proc, a piece of a pipe.

(claim run (→ Proc (Cmd Out)))
(define (run p) (ask p))

(claim cd (→ String (Cmd ⊤)))              ; the directory of the steps that follow
(define (cd d) (ask (chdir d)))

(claim stdout (→ (Cmd Out) (Cmd String)))
(define (stdout c) (bind c (λ (o) (ret (Out.stdout o)))))
