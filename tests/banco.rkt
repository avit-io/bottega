#lang racket/base
;; banco: a line is checked before anything runs, a plan runs, and every failure is a value.

(require rackunit racket/port banco/main)

;; The output of a session made of these lines (colours are off: the output is not a terminal).
(define (session . lines)
  (with-output-to-string
    (λ ()
      (call-with-session
       (λ ()
         (define in (open-input-string (apply string-append (map (λ (l) (string-append l "\n")) lines))))
         (let loop ()
           (define stx (read-syntax 'test in))
           (unless (eof-object? stx) (eval-line stx) (loop))))))))

(define (says? out s) (regexp-match? (regexp-quote s) out))

;; pure: a value and its type
(check-true (says? (session "(+ 2 2)") "4 : Nat"))
(check-true (says? (session "(claim double (→ Nat Nat))" "(define (double n) (+ n n))" "(double 21)") "42 : Nat"))

;; a program at the prompt runs; into is a pipe
(check-true (says? (session "(echo \"ciao\")") "ciao"))
(check-true (says? (session "(into (echo \"uno\") (grep \"uno\"))") "uno"))

;; a line that does not check runs nothing
(define bad (session "(then (echo \"partito\") (+ 1 \"x\"))"))
(check-false (says? bad "partito"))
(check-true (says? bad "✗"))

;; bind reads the value; then stops at the first failure; attempt makes the failure a value
(check-true (says? (session "(stdout (echo \"preso\"))") "\"preso\\n\" : String"))
(check-false (says? (session "(then (ls \"/non/esiste\") (echo \"dopo\"))") "dopo"))
(check-true (says? (session "(then (ls \"/non/esiste\") (echo \"dopo\"))") "ls /non/esiste: exit 2"))
(check-true (says? (session "(attempt (ls \"/non/esiste\"))") "(failed (exited 2 \"ls /non/esiste\")) : (Outcome Out)"))
(check-true (says? (session "(succeeds? (ls \"/non/esiste\"))") "false : Bool"))
(check-true (says? (session "(run (exec \"non-esiste-davvero\" nil))") "non-esiste-davvero: no such program"))
