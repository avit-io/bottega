#lang racket/base
;; Small tools shared by the pages of bottega's site. The site is in Italian, so the words these
;; functions print are Italian; their names are not.

(require racket/file
         racket/list
         racket/port
         racket/runtime-path
         racket/string
         racket/system
         scribble/manual
         scribble/core)

(provide checked
         compiled
         logo
         headed-table
         garzoncello
         scalpello
         on-github)

;; Bottega is checked and compiled by Emacs: the site asks it, with lisp/ on the load-path, and a
;; module that does not check stops the build with Emacs's message.
(define-runtime-path lisp-directory "../lisp")
(define (emacs . arguments)
  (define program (or (getenv "BOTTEGA_EMACS") "emacs"))
  (define errors (open-output-string))
  (define ok? #f)
  (define output
    (with-output-to-string
      (λ ()
        (parameterize ([current-error-port errors])
          (set! ok? (apply system* (or (find-executable-path program) program)
                           "--batch" "-Q" "-L" (path->string lisp-directory) "-l" "bottega" arguments))))))
  (unless ok? (error 'bottega "~a" (get-output-string errors)))
  output)

;; A module of bottega, shown as it is, after the kernel has checked it while the site is built.
(define (checked file)
  (emacs "-f" "bottega-batch-check" (path->string file))
  (verbatim (string-trim (file->string file) #:left? #f)))

;; The Emacs Lisp that bottega makes of a module, computed while the site is built. Only the
;; definitions: the header, with the theorems, is said in the text.
(define (compiled file feature)
  (define text (emacs "-f" "bottega-batch-compile" (path->string file) feature))
  (define lines (string-split text "\n"))
  (define code (or (member ";;; Code:" lines) lines))
  (define body (takef (cdr code) (λ (l) (not (string-prefix? l "(provide")))))
  (verbatim (string-trim (string-join body "\n"))))

;; The stippled logo, drawn by tools/logo.el.
(define-runtime-path logo-file "../logo.svg")
(define (logo) (centered (image logo-file #:scale 0.75)))

;; A table with a bold header and a border under the first row.
(define (headed-table header . rows)
  (tabular #:style 'boxed
           #:sep (hspace 2)
           #:row-properties '(bottom-border ())
           (cons (map bold header) rows)))

(define (garzoncello)
  (hyperlink "https://avit-io.github.io/garzoncello/" (italic "garzoncello")))

(define (scalpello)
  (hyperlink "https://avit-io.github.io/scalpello/" (italic "Scalpello")))

;; A file of the repository, on GitHub.
(define (on-github path . text)
  (hyperlink (string-append "https://github.com/avit-io/bottega/blob/main/" path)
             (if (null? text) (tt path) text)))
