#lang banco
; 04 — Le funzioni sono le funzioni del linguaggio, non alias: hanno un tipo, e il checker lo
; controlla prima che parta qualcosa. (rkt-files 3) è un errore prima di eseguire.

(claim rkt-files (→ String Proc))
(define (rkt-files dir) (into (ls "-1" dir) (grep "\\.rkt$")))

(rkt-files ".")
(into (rkt-files ".") (wc "-l"))
