#lang bottega
; banco's requests, as functions of the common plan (bottega/lib/plan.rkt).

(require bottega/lib/text bottega/lib/plan banco/lib/proc disegno/lib/engine)

; A program at the prompt is a Cmd Out: (git "status") is (run (exec "git" (list "status"))).
; Only inside into it stays a Proc, a piece of a pipe.

(claim run (→ Proc (Cmd Out)))
(define (run p) (ask (process p)))

(claim cd (→ String (Cmd ⊤)))              ; the directory of the steps that follow
(define (cd d) (ask (chdir d)))

(claim stdout (→ (Cmd Out) (Cmd String)))
(define (stdout c) (bind c (λ (o) (ret (Out.stdout o)))))

; A directory of the host, for Dagger: (host "src"). At the prompt a relative path is from where
; the line is written (banco makes it absolute, and ,plan shows it).
(claim host (→ String Directory))
(define (host p) (%host-dir p))
