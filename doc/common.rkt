#lang racket/base
;; Small tools shared by the pages of bottega's site. The site is in Italian, so the words these
;; functions print are Italian; their names are not.

(require racket/file
         racket/list
         racket/runtime-path
         racket/string
         scribble/manual
         scribble/core
         bottega/elisp)

(provide checked
         compiled
         logo
         headed-table
         garzoncello
         scalpello
         on-github)

;; A module of bottega, shown as it is, after the kernel has checked it: the module is required
;; while the site is built, and a module that does not check stops the build.
(define (checked file)
  (dynamic-require file #f)
  (verbatim (string-trim (file->string file) #:left? #f)))

;; The Emacs Lisp that bottega/elisp.rkt makes of a module, computed while the site is built. Only
;; the definitions: the header, with the theorems, is said in the text.
(define (compiled file feature)
  (define text (module->elisp file feature))
  (define lines (string-split text "\n"))
  (define code (or (member ";;; Code:" lines) lines))
  (define body (takef (cdr code) (λ (l) (not (string-prefix? l "(provide")))))
  (verbatim (string-trim (string-join body "\n"))))

;; The stippled logo, drawn by tools/logo.rkt.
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
