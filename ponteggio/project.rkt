#lang racket/base
;; racket ponteggio/project.rkt FILE: the needs of a repo, its ponteggio.rkt, as JSON on stdout.
;; Checking the file checks its types and proofs; bottega.lib.ponteggio reads the JSON.

(require prospettiva/render bottega/core/state)

(module+ main
  (define file (path->complete-path (vector-ref (current-command-line-arguments) 0)))
  (with-handlers ([exn:fail:bottega? (λ (e) (eprintf "~a\n" (exn-message e)) (exit 1))])
    (displayln (value-json file 'needs))))
