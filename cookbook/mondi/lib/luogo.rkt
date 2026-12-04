#lang bottega
; Il mondo «luogo», una prova (MONDI.md §7): si dice come deve essere una directory, non che cosa
; farle. (want luogo ws) fa solo ciò che manca, e riosserva; (missing-of luogo ws) chiede soltanto.
(require bottega/lib/text bottega/lib/plan banco/lib/proc banco/lib/cmd bottega/lib/want)

; ciò che vede chi descrive (M6): gli stati, il mondo, chiedere e volere. exec, holds? e make no
(export Want dir file gone luogo want missing-of)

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

; il mondo, come valore: want e missing-of sono quelli comuni (bottega/lib/want)
(claim luogo (World Want))
(define luogo (world holds? make))

; want è passato da un mondo-valore, e il teorema vede ancora le richieste tipate: ogni mkdir viene
; dopo che si è chiesto se la directory c'è, qualunque sia stata la risposta.
(claim asked-first (So (all (earlier (program? "test" "-d") (program? "mkdir" "-p") false)
                            (histories (want luogo (list (dir "note")))))))
(define asked-first auto)
