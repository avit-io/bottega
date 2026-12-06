#lang racket/base
;; Pure primitives: the text functions Scalpello uses. They compute on literals only (strings and numbers):
;; nothing here observes the world. Trusted, like the kernel.

(require racket/string)
(provide primitives)

;; --- primitives: name → (arity procedure); a procedure returns a string, a number, a boolean or a list of strings ---

(define primitives
  (hasheq '%concat    (list 2 string-append)
          '%show      (list 1 number->string)
          '%contains? (list 2 string-contains?)
          '%distinct? (list 2 (λ (a b) (not (string=? a b))))
          '%string-length (list 1 string-length)
          ;; the part from a to b, both brought inside the string: never an error
          '%substring (list 3 (λ (s a b) (let* ([n (string-length s)] [a (min a n)]) (substring s a (max a (min b n))))))
          ;; the pieces between the separators, the empty ones too: "a|" is two, "" is one
          '%split     (list 2 (λ (s sep) (let ([r (string-split s sep #:trim? #f)]) (if (null? r) (list "") r))))))

(module+ test
  (require rackunit)
  (check-equal? ((cadr (hash-ref primitives '%substring)) "abc" 1 9) "bc")
  (check-equal? ((cadr (hash-ref primitives '%split)) "a|" "|") '("a" ""))
  (check-equal? ((cadr (hash-ref primitives '%split)) "" "|") '("")))
