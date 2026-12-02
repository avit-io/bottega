#lang banco
; 10 — disegno in banco: una pipeline di Dagger è un termine come gli altri, senza require, e si
; mescola ai processi. Qui hello si compila in un container e si esporta in bin/; il passo dopo è
; un processo che lo esegue. Serve un motore Dagger: la sessione si apre al primo passo che la
; chiede, e si chiude alla fine.

(cd "..")
(claim go-build (→ Dir Dir))
(define (go-build src)
  (pipe (container)
        (from "golang:1.25-alpine")
        (with-env "CGO_ENABLED" "0")
        (with-dir /src src)
        (with-workdir /src)
        (with-exec (list "go" "build" "-o" "/out/hello" "."))
        (dir-of /out)))
(overlay "bin" (go-build (host "hello")))
((command "./bin/hello"))
