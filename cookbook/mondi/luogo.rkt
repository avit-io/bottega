#lang bottega
; Il mondo «luogo», una prova (MONDI.md §7): si dice come deve essere una directory, non che cosa
; farle. (want ws) fa solo ciò che manca; (missing-of ws) chiede, e non tocca niente.
(require bottega/lib/text bottega/lib/plan banco/lib/proc banco/lib/cmd)

(data Want
  (dir String)                        ; c'è questa directory
  (file String String)                ; c'è questo file, con questa riga
  (gone String))                      ; questo non c'è

; la riflessione: vale già?
(claim holds? (→ Want (Cmd Bool)))
(define (holds? w)
  (match w
    ((dir p)    (succeeds? (run (quiet (exec "test" (list "-d" p))))))
    ((file p s) (succeeds? (run (quiet (exec "grep" (list "-qxF" s p))))))
    ((gone p)   (fmap not (succeeds? (run (quiet (exec "test" (list "-e" p)))))))))

; il mezzo, usato solo se non vale
(claim make (→ Want (Cmd ⊤)))
(define (make w)
  (match w
    ((dir p)    (then (run (exec "mkdir" (list "-p" p))) skip))
    ((file p s) (then (run (write-to p (exec "echo" (list s)))) skip))
    ((gone p)   (then (run (exec "rm" (list "-rf" p))) skip))))

(claim want (→ (List Want) (Cmd ⊤)))
(define (want ws)
  (match ws
    (nil         skip)
    ((:: w more) (then (branch (holds? w) skip (make w)) (want more)))))

; che cosa manca: una domanda, non tocca niente
(claim missing-of (→ (List Want) (Cmd (List Want))))
(define (missing-of ws)
  (match ws
    (nil         (ret (list)))
    ((:: w more) (bind (holds? w) (λ (ok) (fmap (λ (r) (if ok r (:: w r))) (missing-of more)))))))
