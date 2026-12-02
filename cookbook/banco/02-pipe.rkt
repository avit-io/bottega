#lang banco
; 02 — Un programma è una descrizione, e si compone: into è la pipe, write-to e append-to sono > e >>,
; read-from è <. Niente parte finché la riga non è un passo.

(into (ls "-1" ".") (grep "rkt"))
(write-to "/tmp/banco-ricette.txt" (echo "prima riga"))
(append-to "/tmp/banco-ricette.txt" (echo "seconda riga"))
(read-from "/tmp/banco-ricette.txt" (wc "-l"))
