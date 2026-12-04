#lang bottega
; Il mondo «go», una prova (MONDI.md §7): chi ha un programma Go dice che cosa vuole, un binario,
; un controllo, un'immagine che lo serve. Quale immagine, quali variabili e quali comandi lo sa
; questo file, una volta. È il posto di buildGoModule in nixpkgs.
(require disegno/lib/dagger)

(export vetted binary serving)      ; ciò che vede chi descrive (M6): pipe, from e with-exec no

(claim golang (→ Dir Container))
(define (golang src) (pipe (container) (from "golang:1.25-alpine") (with-dir /src src) (with-workdir /src)))

(claim vetted (→ Dir Container))                 ; il sorgente passa go vet
(define (vetted src) (pipe (golang src) (try-exec (list "go" "vet" "./..."))))

(claim binary (→ Dir Dir))                       ; il binario del programma, in una directory
(define (binary src)
  (pipe (golang src)
        (with-env "CGO_ENABLED" "0")
        (with-exec (list "go" "build" "-o" /out/hello "."))
        (dir-of /out)))

(claim serving (→ Dir Container))                ; un'immagine minima che lo avvia
(define (serving bin)
  (pipe (container)
        (from "alpine:3.20")
        (with-dir /app bin)
        (with-entrypoint (list "/app/hello"))))
