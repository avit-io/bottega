#lang bottega
; The plan, one for every world (PRINCIPLES.md B2, B3). Computing a plan never touches the world;
; apply (bottega/apply.rkt) runs it, and every run ends in an Outcome, never in an exception.
; A world brings only descriptions (a Proc, a Container, a Program) and answers ask with them.

(require bottega/lib/text)

; --- what the world can answer ---

(data Failure
  (exited Nat String)        ; a step ended with a code ≠ 0: the code, and the command
  (missing String)           ; no such program, no world for this request
  (unreadable String)        ; the answer does not have the shape of the type: where, and why
  (refused String))          ; the world said no, and why

(data Outcome : (→ Type Type)
  (done   : (→ A (Outcome A)))
  (failed : (→ Failure (Outcome A))))

; --- the plan ---
; Cmd lives one universe up: bind, then and ask hide a type.
; bind reads its first step's answer; then does not, so the first step may talk to the terminal.
; ask hands a description to the world its type belongs to (B6); that world's answer is checked
; by the kernel against A before the plan goes on, so a world cannot make a type lie.

(data Cmd : (→ Type (Type 1))
  (ret     : (→ A (Cmd A)))
  (bind    : (∀ ((A Type)) (→ (Cmd A) (→ A (Cmd B)) (Cmd B))))
  (then    : (∀ ((A Type)) (→ (Cmd A) (Cmd B) (Cmd B))))
  (attempt : (→ (Cmd A) (Cmd (Outcome A))))
  (ask     : (∀ ((D Type)) (→ D (Cmd A))))
  (read-as : (Π ((A Type)) (→ (Cmd String) (Cmd A)))))   ; JSON, read as an A (B4)

(claim succeeds? (∀ ((A Type)) (→ (Cmd A) (Cmd Bool))))
(define (succeeds? c)
  (bind (attempt c)
        (λ (r) (ret (match r
                      ((done _) true)
                      ((failed _) false))))))
