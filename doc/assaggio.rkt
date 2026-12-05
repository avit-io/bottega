#lang bottega
(claim doppio (→ Nat Nat))
(define (doppio n)
  (match n
    (zero 0)
    ((add1 k) (add1 (add1 (doppio k))))))

; un fatto: si dimostra calcolando
(claim doppio-di-tre (≡ (doppio 3) 6))
(define doppio-di-tre auto)

; una legge: vale per ogni n, e la prova va costruita, per induzione
(claim +-add1 (Π ((a Nat) (b Nat)) (≡ (+ a (add1 b)) (add1 (+ a b)))))
(define (+-add1 a b)
  (match a
    (zero refl)
    ((add1 k) (cong add1 (+-add1 k b)))))

(claim doppio-è-somma (Π ((n Nat)) (≡ (doppio n) (+ n n))))
(define (doppio-è-somma n)
  (match n
    (zero refl)
    ((add1 k) (cong add1 (trans (cong add1 (doppio-è-somma k)) (sym (+-add1 k k)))))))
