#lang bottega
; banco: a command is a plan, not an action (banco/IDEA.md). Computing a Cmd never touches the
; world; the executor (banco/main.rkt) realizes it, and every realization ends in an Outcome.

(require bottega/lib/text)

; --- what the world can answer ---

(data Failure
  (exited Nat String)        ; a process ended with a code ≠ 0: the code, and the command
  (missing String)           ; no such program
  (unreadable String)        ; the output does not have the shape of the type: where, and why
  (no-directory String))     ; cd to a directory that is not there

(data Outcome : (→ Type Type)
  (done   : (→ A (Outcome A)))
  (failed : (→ Failure (Outcome A))))

(record Out (code Nat) (stdout String))

; --- processes: argv, and pipes of bytes between them ---

(data Proc
  (exec String (List String))
  (into Proc Proc))

; --- the plan ---
; Cmd lives one universe up: bind and then hide the type of their first step.
; bind reads its first step's value, so that step's output is captured; then does not, so its
; output goes to the terminal (and an interactive program, vim or less, works).

(data Cmd : (→ Type (Type 1))
  (ret     : (→ A (Cmd A)))
  (run     : (→ Proc (Cmd Out)))
  (bind    : (∀ ((A Type)) (→ (Cmd A) (→ A (Cmd B)) (Cmd B))))
  (then    : (∀ ((A Type)) (→ (Cmd A) (Cmd B) (Cmd B))))
  (attempt : (→ (Cmd A) (Cmd (Outcome A))))
  (read-as : (Π ((A Type)) (→ (Cmd Out) (Cmd A))))   ; the JSON of the output, read as an A
  (cd      : (→ String (Cmd ⊤))))                     ; the directory of the steps that follow

; A program at the prompt is a Cmd Out: (git "status") is (run (exec "git" (list "status"))).
; Only inside into it stays a Proc, a piece of a pipe.

(claim stdout (→ (Cmd Out) (Cmd String)))
(define (stdout c) (bind c (λ (o) (ret (Out.stdout o)))))

(claim succeeds? (∀ ((A Type)) (→ (Cmd A) (Cmd Bool))))
(define (succeeds? c)
  (bind (attempt c)
        (λ (r) (ret (match r
                      ((done _) true)
                      ((failed _) false))))))
