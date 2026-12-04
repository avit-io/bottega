#lang bottega
; The prompt's line of context, as data: banco shows its parts before the line is written, two
; spaces apart, a part with nothing to say left out. The home writes its own in init.banco:
;   (claim prompt-line (Cmd (List Part)))
;   (define prompt-line
;     (bind (getenv "AWS_PROFILE")
;           (λ (p) (ret (match p
;                         (nothing (list cwd git-branch last-status))
;                         ((just x) (list (painted accent "aws") (painted muted x) cwd git-branch last-status)))))))
; A Cmd, so a part may come from the world; the parts banco knows it fills when it shows them.

(require bottega/lib/text bottega/lib/plan)

(export Tone ink muted accent good bad Part cwd git-branch place-issue last-status last-duration painted prompt-line)

(data Tone (ink) (muted) (accent) (good) (bad))   ; Ocra's roles: ink, ink-muted, ocra, terraverde, cinabro

(data Part
  (cwd)                     ; the directory of the steps, ~ for the home
  (git-branch)              ; the branch of the repository there, if any
  (place-issue)             ; the issue, when banco is the door of a ponteggio place
  (last-status)             ; ✗ if the last line failed
  (last-duration)           ; how long the last line took, from a second up
  (painted Tone String))    ; a text of the home's own

(claim prompt-line (Cmd (List Part)))
(define prompt-line (ret (list cwd git-branch place-issue last-status last-duration)))
