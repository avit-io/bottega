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
; bind reads its first step's answer to choose what follows; fmap only transforms it, so what a plan
; with fmap asks is known before running (its histories); then does not read it, so the first step
; may talk to the terminal.
; branch decides on a yes or no of the world; without bind the histories of a plan are finite.
; or-else is bash's ||: if the first fails, the second, and its answer; the first talks to the terminal.
; A cleanup that fails again: (or-else a (then cleanup (fail "…"))).

(data Cmd : (→ Type (Type 1))
  (ret       : (→ A (Cmd A)))
  (bind      : (∀ ((A Type)) (→ (Cmd A) (→ A (Cmd B)) (Cmd B))))
  (fmap      : (∀ ((A Type)) (→ (→ A B) (Cmd A) (Cmd B))))   ; the answer, transformed: it chooses no step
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
  (fmap (λ (r) (match r
                 ((done _) true)
                 ((failed _) false)))
        (attempt c)))


; --- order properties: the histories of a plan (PRINCIPLES.md B2) ---
; A plan, followed for each outcome of its branches, is a history: the requests it makes, in the
; order they are made. A request is did when it succeeded (then, bind and branch go on only
; on done: B3), tried where it failed and the plan went on (attempt, the first of or-else).
; A branch on an observation puts seen in its yes branch: that test answered yes at that moment,
; which is that test's truth, not the world's. A bind reads an answer to choose what follows,
; which is not known before running: unknown, which no order property allows (such plans are
; proved by hand, by structure). Descriptions are not entered, so a property holds for an
; abstract input too: (Π ((src Dir)) (Before … (release src))).

(data Event : (Type 1)
  (did     : (∀ ((A Type)) (→ (Req A) Event)))
  (tried   : (∀ ((A Type)) (→ (Req A) Event)))
  (seen    : (→ (Obj Kind.bool) Event))
  (unknown : Event))

(claim after (→ (List (List Event)) (List (List Event)) (List (List Event))))
(define (after hs ks) (concat-map (λ (h) (map (++ h) ks)) hs))

; Where a history can fail: each request that succeeds as a step (did) may fail instead, and then
; it is the last, tried; the ones before it succeeded. A tried request does not fail the plan (an
; attempt, or-else, already caught it); a bind's unknown may.
(claim failing (→ Event (List (List Event))))
(define (failing e)
  (match e
    ((did r)   (list (list (tried r))))
    ((tried _) nil)
    ((seen _)  nil)
    (unknown   (list (list unknown)))))

(claim failures (→ (List Event) (List (List Event))))
(define (failures h)
  (match h
    (nil       nil)
    ((:: x xs) (++ (failing x) (map (:: x) (failures xs))))))

; The observation a branch decides on, if its condition is one. On any (Cmd A): a type former is
; not a constructor, so a match on a (Cmd Bool) could not tell whether (attempt _) is possible.
(claim observed (∀ ((A Type)) (→ (Cmd A) (Maybe (Obj Kind.bool)))))
(define (observed c)
  (match c
    ((ask (observation o)) (just o))
    (_                     nothing)))

; A branch: on an observation, yes (seen) then a, or b; on another plan, its histories then a or b.
(claim chosen (→ (Maybe (Obj Kind.bool)) (List (List Event)) (List (List Event)) (List (List Event)) (List (List Event))))
(define (chosen o hc ha hb)
  (match o
    ((just x) (++ (map (:: (seen x)) ha) hb))
    (nothing  (after hc (++ ha hb)))))

(claim histories (∀ ((A Type)) (→ (Cmd A) (List (List Event)))))
(define (histories n)
  (match n
    ((ask r)           (list (list (did r))))
    ((then a b)        (after (histories a) (histories b)))
    ((branch c a b)    (chosen (observed c) (histories c) (histories a) (histories b)))
    ((or-else a b)     (++ (histories a) (after (concat-map failures (histories a)) (histories b))))   ; a; or a failed, then b
    ((attempt a)       (++ (histories a) (concat-map failures (histories a))))                     ; a, or a failed
    ((fmap _ a)        (histories a))
    ((read-as _ a)     (histories a))
    ((read-term _ a)   (histories a))
    ((bind _ _)        (list (list unknown)))
    (_                 (list (list)))))

; (earlier w? e? g h): in h, every event satisfying e? comes after an event satisfying w?; g: one has.
(claim allowed? (→ (→ Event Bool) Bool Event Bool))
(define (allowed? e? g n)
  (match n
    (unknown false)
    ((did r)   (if (e? (did r)) g true))
    ((tried r) (if (e? (tried r)) g true))
    ((seen o)  (if (e? (seen o)) g true))))

(claim earlier (→ (→ Event Bool) (→ Event Bool) Bool (List Event) Bool))
(define (earlier w? e? g n)
  (match n
    (nil       true)
    ((:: x xs) (and (allowed? e? g x) (earlier w? e? (or g (w? x)) xs)))))

(claim seen? (→ (→ (Obj Kind.bool) Bool) Event Bool))
(define (seen? t? n)
  (match n
    ((seen c) (t? c))
    (_        false)))

(claim succeeded? (→ (→ Event Bool) Event Bool))   ; s? holds, and the request succeeded
(define (succeeded? s? n)
  (match n
    ((did r) (s? (did r)))
    (_       false)))

; (Before t? e? p): every request satisfying e? is made after a test satisfying t? answered yes.
(claim Before (∀ ((A Type)) (→ (→ (Obj Kind.bool) Bool) (→ Event Bool) (Cmd A) Type)))
(define (Before t? e? p) (So (all (earlier (seen? t?) e? false) (histories p))))

; (Precedes s? e? p): every request satisfying e? is made after one satisfying s? succeeded.
(claim Precedes (∀ ((A Type)) (→ (→ Event Bool) (→ Event Bool) (Cmd A) Type)))
(define (Precedes s? e? p) (So (all (earlier (succeeded? s?) e? false) (histories p))))

; An event that asks an effect f says yes to, done or tried: (effect? publish!? n).
(claim effect? (→ (→ (Obj Kind.export) Bool) Event Bool))
(define (effect? f n)
  (match n
    ((did (effect e))   (f e))
    ((tried (effect e)) (f e))
    (_                  false)))

; An event that runs a pipe p says yes to, done or tried: (process? (runs? "go" "test") n).
(claim process? (→ (→ Proc Bool) Event Bool))
(define (process? f n)
  (match n
    ((did (process p))   (f p))
    ((tried (process p)) (f p))
    (_                   false)))
; The handlers (bottega/apply.rkt) read a plan by these keys, whatever the names are where it runs.
(builtin plan-Cmd Cmd)
(builtin plan-Req Req)
(builtin plan-ret ret)
(builtin plan-bind bind)
(builtin plan-fmap fmap)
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
