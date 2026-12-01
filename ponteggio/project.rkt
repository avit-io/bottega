#lang racket/base
;; racket ponteggio/project.rkt FILE: a place (a repo's ponteggio.rkt, or an issue's term.rkt) as
;; JSON on stdout. Checking the file checks its types and proofs; bottega.lib.ponteggio reads it.

(require json "read.rkt" bottega/core/state)

(module+ main
  (define file (path->complete-path (vector-ref (current-command-line-arguments) 0)))
  (with-handlers ([exn:fail:bottega? (λ (e) (eprintf "~a\n" (exn-message e)) (exit 1))])
    (write-json (read-place file))
    (newline)))
