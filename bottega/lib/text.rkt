#lang bottega
; Text: strings are opaque, but with pure primitives computed on literals.

(export all-defined)

(extern String    : Type String)
(builtin string String)
(extern contains? : (→ String String Bool) %contains?)
(extern concat    : (→ String String String) %concat)
(builtin concat concat)
(extern show      : (→ Nat String) %show)
(extern distinct? : (→ String String Bool) %distinct?)
(extern lines     : (→ String (List String)) %lines)   ; the lines of a text, without their newline
(extern trim      : (→ String String) %trim)           ; without blanks at the ends

(claim same? (→ String String Bool))          ; two equal texts: (same? kind "rollback")
(define (same? a b) (not (distinct? a b)))

; (re? pattern s): all of s matches the regular expression. For refined domain types:
; (record Bucket (name String) (ok (So (re? "[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]" name)))).
(extern re? : (→ String String Bool) %re?)

; (groups pattern s): what the groups of the pattern matched, if all of s matches; nil if not.
; A text is taken apart with it, a line at a time: (groups "(.)(.) (.*)" " M README.md") is
; (list " " "M" "README.md"). A pattern without groups answers nil either way: re? says whether.
(extern groups : (→ String String (List String)) %groups)
