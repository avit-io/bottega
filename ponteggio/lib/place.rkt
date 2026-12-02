#lang bottega
; ponteggio's request, as a step of the common plan (bottega/lib/plan.rkt): entering the place of
; an issue, its door and its shell (ponteggio/ARCHITECTURE.md §6). From banco, (enter "~/issues/x");
; with PONTEGGIO_SHELL=banco the shell inside is banco again.

(require bottega/lib/text bottega/lib/plan)

(claim enter (→ String (Cmd ⊤)))           ; the issue's directory
(define (enter dir) (ask (place dir)))
