#lang bottega
; Un mondo del cookbook: quante righe ha ogni file che combacia con un modello. Sta in una
; cartella lib, quindi qui il come si può scrivere (PRINCIPLES.md M6): glob chiede i percorsi,
; bind ne legge la risposta, each fa un passo per file. Chi lo richiede vede solo la domanda.
(require bottega/lib/text bottega/lib/plan banco/lib/proc banco/lib/cmd)

(export (Count file lines) lines-in)

(record Count
  (file String)
  (lines Nat))

(claim count-of (→ String (Cmd Count)))
(define (count-of f)
  (fmap (λ (s) (count f (length (lines s)))) (stdout (run (exec "cat" (list "--" f))))))

(claim lines-in (→ String (Cmd (List Count))))
(define (lines-in pattern) (bind (glob pattern) (each count-of)))
