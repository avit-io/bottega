#lang bottega
; L'ordine dai bisogni, per ogni mondo che descrive cose con un nome e ciò di cui hanno bisogno
; (consegna.rkt, rilascio.rkt). Totale: a giri, chi è pronto ora; i giri sono quante le cose.
(require bottega/lib/text)

(claim member? (→ String (List String) Bool))
(define (member? x xs) (any? (same? x) xs))

(claim ready? (∀ ((A Type)) (→ (→ A String) (→ A (List String)) (List String) A Bool)))   ; non ancora fatto, e ogni suo bisogno sì
(define (ready? name needs done t)
  (and (not (member? (name t) done))
       (all (λ (n) (member? n done)) (needs t))))

(claim order (∀ ((A Type)) (→ (→ A String) (→ A (List String)) Nat (List String) (List A) (List A))))
(define (order name needs fuel done ts)
  (match fuel
    (zero     nil)
    ((add1 k) (++ (filter (ready? name needs done) ts)
                  (order name needs k (++ done (map name (filter (ready? name needs done) ts))) ts)))))

(claim in-order (∀ ((A Type)) (→ (→ A String) (→ A (List String)) (List A) (List A))))
(define (in-order name needs ts) (order name needs (length ts) (list) ts))

; una descrizione ben fatta: ogni cosa trova posto (niente cicli, niente bisogni ignoti)
(claim Placed (∀ ((A Type)) (→ (→ A String) (→ A (List String)) (List A) Type)))
(define (Placed name needs ts) (So (nat=? (length (in-order name needs ts)) (length ts))))
