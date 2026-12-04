#lang bottega
; La ricetta 03 (cookbook/03-release.rkt), descritta nel mondo di rilascio.rkt: gli artefatti sono
; gli stessi, parola per parola. Cambia solo il fondo: niente branch, niente publish in fila.
;
;   racket cookbook/mondi/hello.rkt plan

(require disegno/lib/dagger "rilascio.rkt")

(claim golang (→ Dir Container))
(define (golang src) (pipe (container) (from "golang:1.25-alpine") (with-dir /src src) (with-workdir /src)))

(claim test (→ Dir Container))                  ; try-exec: un fallimento è un esito, non un errore
(define (test src) (pipe (golang src) (try-exec (list "go" "vet" "./..."))))

(claim build (→ Dir Dir))
(define (build src)
  (pipe (golang src)
        (with-env "CGO_ENABLED" "0")
        (with-exec (list "go" "build" "-o" /out/hello "."))
        (dir-of /out)))

(claim app-image (→ Dir Container))
(define (app-image src)
  (pipe (container)
        (from "alpine:3.20")
        (with-dir /app (build src))
        (with-entrypoint (list "/app/hello"))))

(claim report (→ Dir Dir))
(define (report src) (with-file empty /report.txt "go vet non passa\n"))

; --- la descrizione: che cosa deve passare, che cosa si vuole, che cosa resta ---
(claim hello (→ Dir Release))
(define (hello src)
  (release #:passing   (list (test src))
           #:wants     (list (image-at (app-image src) "registry.example.com/hello:1"))
           #:otherwise (list (dir-at "reports" (report src)))))

(claim main (Π ((src (Host "../hello"))) (Export Dir)))
(define (main src) (realize (hello src)))

; Lo stesso teorema della ricetta 03, su un piano che nessuno ha scritto.
(claim test-prima-di-publish (Π ((src Dir)) (Before test? publish? (realize (hello src)))))
(define (test-prima-di-publish src) auto)
