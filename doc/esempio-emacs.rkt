#lang bottega
(require bottega/lib/text)

(data Stagione
  (primavera)
  (estate)
  (autunno)
  (inverno))

(claim dopo (→ Stagione Stagione))
(define (dopo s)
  (match s
    (primavera estate)
    (estate autunno)
    (autunno inverno)
    (inverno primavera)))

(claim nome (→ Stagione String))
(define (nome s)
  (match s
    (primavera "primavera")
    (estate "estate")
    (autunno "autunno")
    (inverno "inverno")))

; dopo quattro passi si torna al punto di partenza, qualunque sia la stagione
(claim un-anno (Π ((s Stagione)) (≡ (dopo (dopo (dopo (dopo s)))) s)))
(define (un-anno s)
  (match s
    (primavera refl)
    (estate refl)
    (autunno refl)
    (inverno refl)))
