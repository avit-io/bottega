#lang bottega
; Go, for who describes a release: a binary, a check, an image that serves it. Which image, which
; variables and which commands is known here, once: the place of buildGoModule in nixpkgs.
(require "dagger.rkt" "release.rkt")

(export binary vetted linted compiled serving has-go-mod)      ; not from, with-exec, try-exec

(claim golang (→ Dir Container))
(define (golang src) (pipe (container) (from "golang:1.25-alpine") (with-dir /src src) (with-workdir /src)))

; The program's binary, in a directory, as /hello. The module cache is a volume, so a second build
; does not download again.
(claim binary (→ Dir Dir))
(define (binary src)
  (let ((root /src)
        (out /out)
        (bin (/ out "hello")))
    (pipe (container)
          (from "golang:1.25-alpine")
          (with-mounted-cache /go/pkg/mod (cache-volume "go-mod"))
          (with-env "CGO_ENABLED" "0")
          (with-dir root src)
          (with-workdir root)
          (with-exec (list "go" "build" "-o" bin "."))
          (dir-of out))))

(claim vetted (→ Dir Container))                 ; go vet: a failure is an outcome (passing)
(define (vetted src) (pipe (golang src) (try-exec (list "go" "vet" "./..."))))

(claim linted (→ Dir Container))                 ; golangci-lint: a failure is an outcome (passing)
(define (linted src)
  (pipe (container) (from "golangci/golangci-lint:v2.1") (with-dir /src src)
        (try-exec (list "golangci-lint" "run"))))

(claim compiled (→ Dir Dir))                     ; the source, after every package has built
(define (compiled src)
  (pipe (container) (from "golang:1.25-alpine") (with-dir /src src)
        (with-exec (list "go" "build" "./...")) (dir-of /src)))

(claim serving (→ Dir Container))                ; a minimal image that starts the binary
(define (serving bin)
  (pipe (container)
        (from "alpine:3.20")
        (with-dir /app bin)
        (with-entrypoint (list "/app/hello"))))

(claim has-go-mod (→ Dir Check))                 ; the source is a Go module
(define (has-go-mod src)
  (passing (try-exec (pipe (container) (from "busybox@sha256:bdf57e528e45e4433820e045b29b4597825a1c9e38353532d90a01445013f82e")
                           (with-dir /src src))
                     (list "test" "-f" "/src/go.mod"))))
