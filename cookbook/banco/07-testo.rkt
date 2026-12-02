#lang banco
; 07 — Il $(…) di bash: stdout legge l'uscita di un passo come String, bind la passa avanti.
; lines e trim lavorano sul testo, e il risultato è un valore del linguaggio.

(bind (stdout (ls "-1" "."))
      (λ (s) (echo "file qui:" (show (length (lines s))))))
(bind (stdout (echo "  con gli spazi  "))
      (λ (s) (echo (concat "[" (concat (trim s) "]")))))
