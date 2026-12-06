#lang bottega
; Text: strings are opaque, but with pure primitives computed on literals.

(extern String    : Type String)
(builtin string String)
(extern contains? : (→ String String Bool) %contains?)
(extern concat    : (→ String String String) %concat)
(builtin concat concat)
(extern show      : (→ Nat String) %show)
(extern distinct? : (→ String String Bool) %distinct?)
(extern string-length : (→ String Nat) %string-length) ; how many characters, as Racket and Emacs count them
(extern substring : (→ String Nat Nat String) %substring) ; from a to b, both brought inside the text
(extern split     : (→ String String (List String)) %split) ; the pieces between separators, empty ones too

(claim same? (→ String String Bool))          ; two equal texts: (same? kind "rollback")
(define (same? a b) (not (distinct? a b)))
