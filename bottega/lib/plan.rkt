#lang bottega
; The plan, one for every world (PRINCIPLES.md L4, L5, B2, B3). Computing a plan never touches the
; world; apply (bottega/apply.rkt) runs it, and every run ends in an Outcome, never in an exception.
;
; Req is the table of the environment's primitives, as in Lisp: every request a plan can make of
; the world, each with the type of its answer. A world brings descriptions (a Proc, an Effect of
; Dagger) and a handler for its lines of the table; the control (then, branch, or-else) is here
; only. The table is one closed data because a theorem must look into a request (histories match
; (ask (effect e))): a hidden type, ∀ D. D → Cmd A, cannot be split.
; ponytail: a new world adds its lines here; open data when bottega has them.

(require bottega/lib/text banco/lib/proc disegno/lib/engine affresco/lib/page)

; --- what the world can answer ---

(data Failure
  (exited Nat String)        ; a step ended with a code ≠ 0: the code, and the command
  (missing String)           ; no such program, no world for this request
  (unreadable String)        ; the answer does not have the shape of the type: where, and why
  (refused String))          ; the world said no, and why

(data Outcome : (→ Type Type)
  (done   : (→ A (Outcome A)))
  (failed : (→ Failure (Outcome A))))

; --- the primitives: a request, and the type of its answer ---

(data Req : (→ Type (Type 1))                         ; one universe up: page holds the type of its answer
  (process     : (→ Proc (Req Out)))                 ; banco: a pipe of programs
  (chdir       : (→ String (Req ⊤)))                 ; banco: the directory of the steps that follow
  (environment : (→ String String (Req ⊤)))          ; banco: a variable for the processes that follow
  (variable    : (→ String (Req (Maybe String))))    ; banco: a variable's value, if it has one
  (matches     : (→ String (Req (List String))))     ; banco: the paths a glob pattern matches, from here
  (arguments   : (Req (List String)))                ; banco: the arguments the script was run with
  (keep        : (∀ ((B Type)) (→ String B (Req ⊤)))) ; banco: a value's print, in a file (B8)
  (contents    : (→ String (Req String)))            ; banco: a file's text, as keep wrote it
  (effect      : (→ (Obj Kind.export) (Req ⊤)))      ; disegno: an export, a publish, a command on the world
  (observation : (→ (Obj Kind.bool) (Req Bool)))     ; disegno: a yes or no of the world, when it is reached
  (place       : (→ String (Req ⊤)))                 ; ponteggio: enter the place of an issue's directory
  (page        : (→ (Page A) (Req A))))              ; affresco: serve a program, answer with its result

; --- the plan ---
; Cmd lives one universe up: bind and then hide a type.
; bind reads its first step's answer; then does not, so the first step may talk to the terminal.
; branch decides on a yes or no of the world; without bind the histories of a plan are finite.
; or-else is bash's ||: if the first fails, the second, and its answer; the first talks to the terminal.
; A cleanup that fails again: (or-else a (then cleanup (fail "…"))).

(data Cmd : (→ Type (Type 1))
  (ret       : (→ A (Cmd A)))
  (bind      : (∀ ((A Type)) (→ (Cmd A) (→ A (Cmd B)) (Cmd B))))
  (then      : (∀ ((A Type)) (→ (Cmd A) (Cmd B) (Cmd B))))
  (branch    : (→ (Cmd Bool) (Cmd A) (Cmd A) (Cmd A)))
  (or-else   : (→ (Cmd A) (Cmd A) (Cmd A)))
  (fail      : (→ String (Cmd A)))
  (attempt   : (→ (Cmd A) (Cmd (Outcome A))))
  (ask       : (→ (Req A) (Cmd A)))
  (read-as   : (Π ((A Type)) (→ (Cmd String) (Cmd A))))    ; JSON, read as an A (B4)
  (read-term : (Π ((A Type)) (→ (Cmd String) (Cmd A)))))   ; a term, read as an A (B8)

(claim skip (Cmd ⊤))
(define skip (ret tt))

(claim succeeds? (∀ ((A Type)) (→ (Cmd A) (Cmd Bool))))
(define (succeeds? c)
  (bind (attempt c)
        (λ (r) (ret (match r
                      ((done _) true)
                      ((failed _) false))))))

; The handlers (bottega/apply.rkt) read a plan by these keys, whatever the names are where it runs.
(builtin plan-Cmd Cmd)
(builtin plan-Req Req)
(builtin plan-ret ret)
(builtin plan-bind bind)
(builtin plan-then then)
(builtin plan-branch branch)
(builtin plan-or-else or-else)
(builtin plan-fail fail)
(builtin plan-attempt attempt)
(builtin plan-ask ask)
(builtin plan-read-as read-as)
(builtin plan-read-term read-term)
(builtin plan-done done)
(builtin plan-failed failed)
(builtin plan-exited exited)
(builtin plan-missing missing)
(builtin plan-unreadable unreadable)
(builtin plan-refused refused)
(builtin plan-process process)
(builtin plan-chdir chdir)
(builtin plan-environment environment)
(builtin plan-variable variable)
(builtin plan-matches matches)
(builtin plan-arguments arguments)
(builtin plan-keep keep)
(builtin plan-contents contents)
(builtin plan-effect effect)
(builtin plan-observation observation)
(builtin plan-place place)
(builtin plan-page page)
