#lang bottega
(require bottega/lib/text)
; The examples of the Emacs Lisp backend (tests/elisp.rkt). Each fact below is proved here by
; computing, and the test asks Emacs to compute the same thing: the two must agree.

(data Colore
  (ocra)
  (terra Nat)
  (coppia Colore Colore))

(claim profondità (→ Colore Nat))
(define (profondità c)
  (match c
    (ocra 0)
    ((terra n) n)
    ((coppia a b) (add1 (+ (profondità a) (profondità b))))))

(claim pari? (→ Nat Bool))
(define (pari? n)
  (match n
    (zero true)
    ((add1 k) (not (pari? k)))))

(claim somma (→ (List Nat) Nat))
(define (somma xs)
  (match xs
    (nil 0)
    ((:: x r) (+ x (somma r)))))

(claim primo (→ (List A) (Maybe A)))
(define (primo xs)
  (match xs
    (nil nothing)
    ((:: x _) (just x))))

(claim più-n (→ Nat (List Nat) (List Nat)))
(define (più-n n xs) (map (+ n) xs))

(claim quante-a (→ (List String) Nat))
(define (quante-a xs) (length (filter (λ (s) (same? s "a")) xs)))

(claim saluta (→ String String))
(define (saluta nome) (concat "ciao " nome))

(claim f-profondità (≡ (profondità (coppia ocra (coppia (terra 3) ocra))) 5))
(define f-profondità auto)
(claim f-pari (≡ (pari? 7) false))
(define f-pari auto)
(claim f-somma (≡ (somma (:: 1 (:: 2 (:: 39 nil)))) 42))
(define f-somma auto)
(claim f-primo (≡ (primo (:: "x" (:: "y" nil))) (just "x")))
(define f-primo auto)
(claim f-più-n (≡ (più-n 10 (:: 1 (:: 2 nil))) (:: 11 (:: 12 nil))))
(define f-più-n auto)
(claim misura (→ String Nat))
(define (misura s) (string-length s))

(claim f-misura (≡ (misura "città") 5))
(define f-misura auto)
; A proof inside a value: at run time it is tt, and the theorem's recursion on n never runs.
(claim sempre (Π ((n Nat)) (So (≤? n n))))
(define (sempre n)
  (match n
    (zero tt)
    ((add1 k) (sempre k))))

(record Limite
  (n Nat)
  (ok (So (≤? n n))))

(claim fino-a (→ Nat Limite))
(define (fino-a n) (limite n (sempre n)))

(claim pezzi (→ String Nat))
(define (pezzi s) (length (split s "|")))
(claim mezzo (→ String String))
(define (mezzo s) (substring s 1 99))

(claim f-pezzi (≡ (pezzi "a|b|") 3))
(define f-pezzi auto)
(claim f-mezzo (≡ (mezzo "città") "ittà"))
(define f-mezzo auto)
(claim f-quante-a (≡ (quante-a (:: "a" (:: "b" (:: "a" nil)))) 2))
(define f-quante-a auto)

; A polymorphic function given only its first argument: its type argument is erased, and the
; closure Emacs gets takes the one argument still missing.
(claim accanto (→ A A (List A)))
(define (accanto x y) (:: x (:: y nil)))
(claim coppie (→ (List Nat) (List (List Nat))))
(define (coppie xs) (map (accanto 0) xs))

(claim f-coppie (≡ (coppie (:: 1 (:: 2 nil))) (:: (:: 0 (:: 1 nil)) (:: (:: 0 (:: 2 nil)) nil))))
(define f-coppie auto)
