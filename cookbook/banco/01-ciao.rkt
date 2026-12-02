#lang banco
; 01 — Una riga è un termine. Un comando dichiarato è una funzione dei suoi argomenti: echo, ls e
; git li dichiara banco (banco/lib/posix.rkt). Si prova con: racket 01-ciao.rkt

(echo "ciao" "banco")
(ls "-1" ".")
