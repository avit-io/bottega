#lang bottega
; A word of a command line, for every world that runs one: disegno in a container, banco on the
; host. The command line stays the chisel: the values interpolated into it are typed, not its
; syntax. A literal is checked by what it is: in (list "-l" /out), "-l" is text and /out a path.

(require bottega/lib/text bottega/lib/paths)
(export all-defined)

(data Arg
  (arg-text String)
  (arg-path Abs))

(claim render-arg (→ Arg String))
(define (render-arg a)
  (match a
    ((arg-text s) s)
    ((arg-path root) "/")
    ((arg-path p) (render-abs p))))

; The arguments of a command as a function of them (Fn, in the prelude): each is a piece of argv,
; one word or as many as a list has, as with a glob in a shell: (wc "-l" fs), with fs from
; (glob "*.go"). The coercions say it, and only where an Argv is expected.
(data Argv (argv (List Arg)))

(claim word (→ String Argv))
(define (word s) (argv (list (arg-text s))))
(coercion word)

(claim path (→ Abs Argv))
(define (path p) (argv (list (arg-path p))))
(coercion path)

(claim words (→ (List String) Argv))
(define (words ss) (argv (map arg-text ss)))
(coercion words)

(claim argv-args (→ Argv (List Arg)))
(define (argv-args a)
  (match a
    ((argv xs) xs)))

(claim argv-words (→ (List Argv) (List String)))
(define (argv-words as) (map render-arg (concat-map argv-args as)))
