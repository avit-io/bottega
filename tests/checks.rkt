#lang bottega
; Checks: the laws and guarantees of the pure library, as theorems. The module compiles only
; if they all hold: raco test compiles it.

(require bottega/lib/text)
; --- arithmetic and lists ---


(claim +-assoc (Π ((a Nat) (b Nat) (c Nat)) (≡ (+ (+ a b) c) (+ a (+ b c)))))
(define (+-assoc a b c)
  (match a
    (zero refl)
    ((add1 a) (cong add1 (+-assoc a b c)))))

(claim ++-nil (Π ((xs (List A))) (≡ (++ xs nil) xs)))
(define (++-nil xs)
  (match xs
    (nil       refl)
    ((:: x xs) (cong (:: x) (++-nil xs)))))

(claim ++-assoc (Π ((xs (List A)) (ys (List A)) (zs (List A))) (≡ (++ (++ xs ys) zs) (++ xs (++ ys zs)))))
(define (++-assoc xs ys zs)
  (match xs
    (nil refl)
    ((:: x xs) (cong (:: x) (++-assoc xs ys zs)))))

; --- negations: what must not hold, as a theorem ---

(claim zero-is-not-one (¬ (≡ 0 1)))
(define (zero-is-not-one n)
  (match n
    (())))

; --- naturals and acceleration: the law holds on big numbers too, computed natively ---

(claim nat-law (≡ (+ 1000000 (∸ 4294967296 1000000)) 4294967296))
(define nat-law auto)

; --- lazy δ: a definition is unfolded only when its head is needed, and once ---

(claim one-more (Π ((n Nat)) (≡ (+ 1 n) (add1 n))))
(define (one-more n) refl)

(claim twice (Π ((n Nat)) (≡ (* 2 n) (+ n (+ n 0)))))
(define (twice n) refl)

; (* 1000 n) stays as written: unfolding it would be a thousand additions on each side
(claim thousand (Π ((n Nat)) (≡ (* 1000 n) (* 1000 n))))
(define (thousand n) refl)

; Each step reads acc twice, so the unfolding of (halving 160 n d 0) is a tree of 2^160 leaves:
; checking it must not compute it. It is checked as written, in milliseconds.
(claim two-to (→ Nat Nat))
(define (two-to n) (match n (zero 1) ((add1 k) (* 2 (two-to k)))))

(claim halving (→ Nat Nat Nat Nat Nat))
(define (halving i n d acc)
  (match i
    (zero (if (≤? (* (+ acc 1) d) n) (+ acc 1) acc))
    ((add1 k) (halving k n d (if (≤? (* (+ acc (two-to i)) d) n) (+ acc (two-to i)) acc)))))

(claim quotient (→ Nat Nat Nat))
(define (quotient n d) (if (nat=? d 0) 0 (halving 160 n d 0)))

(claim a-quotient (≡ (quotient 100 7) 14))
(define a-quotient auto)

; --- strings: the literal is composed, the computation happens on literals ---

(claim rendered (≡ (string-append "port = " (show 8080)) "port = 8080"))
(define rendered auto)

(claim pieces (≡ (split "a,b," ",") (list "a" "b" "")))
(define pieces auto)

(claim inside (≡ (substring "ponte" 1 99) "onte"))
(define inside auto)

; --- the pure language: λ, the, implicits, Σ, Either, transport, ex falso ---

(claim id (∀ ((A Type)) (→ A A)))
(define id (λ (x) x))

(claim applied (≡ ((the (→ Nat Nat) (λ (n) (add1 n))) 1) 2))
(define applied auto)

(claim a-witness (Σ Nat (λ (n) (≡ (+ n n) 4))))
(define a-witness (pair 2 refl))

(claim the-witness (≡ (fst a-witness) 2))
(define the-witness auto)

(claim ex-falso (→ ⊥ A))
(define (ex-falso n)
  (match n
    (())))

(claim move (→ (≡ x y) (≡ y y) (≡ x y)))
(define (move e p) (transport (sym e) (λ (m) (≡ m y)) p))

(claim names-as-variables (→ Nat (→ Nat Nat) Nat))   ; step and port are constructors elsewhere
(define (names-as-variables port n)
  (match n
    (step (step port))))

(claim expected-in-arguments (→ Bool (Σ Nat (λ (n) (≡ n n)))))   ; the expected type goes down into if
(define (expected-in-arguments b) (if b (pair 1 refl) (pair 2 refl)))
