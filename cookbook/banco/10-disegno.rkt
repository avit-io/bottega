#lang banco
; 10 — disegno in banco: una pipeline di Dagger è un termine come gli altri, e si mescola ai
; processi. La ricetta di disegno (../02-go-build.rkt) costruisce hello in un container e lo
; esporta in bin/; il passo dopo è un processo che lo esegue. Serve un motore Dagger: la sessione
; si apre al primo passo che la chiede, e si chiude alla fine.

(require "../02-go-build.rkt")

(cd "..")
(main (host "hello"))
((command "./bin/hello"))
