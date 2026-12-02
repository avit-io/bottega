#lang racket/base
;; #lang banco: a session saved by the prompt (banco/main.rkt, P4), or a script. Compiling the
;; module checks every line and runs nothing, so raco make is the check. Running it (racket file,
;; banco file, or the file itself with #!/usr/bin/env banco) checks every line again, then runs
;; them in order; the exit code is 1 if the world made one fail. A line that does not check stops
;; the whole module before anything runs.

(require (for-syntax racket/base bottega/core/state banco/main))
(provide (rename-out [module-begin #%module-begin]))

(define-syntax (module-begin stx)
  (syntax-case stx ()
    [(_ form ...)
     (begin
       (with-handlers ([exn:fail:bottega? (λ (e) (raise-user-error (string-append "✗ " (exn-message e))))])
         (check-session (syntax->list #'(form ...))))
       #'(#%module-begin
          (module+ main
            (require banco/main)
            (exit (if (replay (list (quote-syntax form) ...)) 0 1)))))]))
