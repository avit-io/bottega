#lang racket/base
;; ponteggio as a world of the common plan (PRINCIPLES.md L4, B5): the handler of (place dir). It
;; runs `ponteggio enter DIR` with the terminal, as a process: entering is an interaction with the
;; world, a leaf, and what happens inside the place is the place's own shell.

(require racket/system racket/path bottega/apply bottega/core/eval bottega/core/term bottega/core/state)

(define (ponteggio)                               ; the command, or racket on this checkout's main
  (define p (or (getenv "PONTEGGIO") (find-executable-path "ponteggio")))
  (if p
      (list (if (path? p) p (string->path p)))
      (list (find-system-path 'exec-file) (collection-file-path "main.rkt" "ponteggio"))))

(register-request! 'place
  (λ (r _tty?)
    (define dir (vstr-s (force (car (explicit r)))))
    (define d (simplify-path (path->complete-path (expand-user-path dir))))
    (cond
      [(not (file-exists? (build-path d "ponteggio.rkt")))
       (cons 'failed (failure 'refused (format "enter ~a: not an issue (no ponteggio.rkt)" dir)))]
      [(apply system* (append (ponteggio) (list "enter" (path->string d))))
       (cons 'done (vglob (builtin 'tt) '()))]
      [else (cons 'failed (failure 'exited 1 (format "ponteggio enter ~a" dir)))])))
