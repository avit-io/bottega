#lang bottega
; 06 — Scrivere le proprie garanzie
;
; Il piano è un dato: le proprietà si scrivono come funzioni sul piano e si provano come
; teoremi. Qui una politica nuova, «nessuna immagine :latest», scritta da zero; poi la stessa
; politica in negativo, per documentare che un piano sbagliato viene davvero rifiutato.
;
;   racket cookbook/06-theorems.rkt check

; --- la politica: un predicato sulle immagini, esteso a ciò che un piano chiede con Described ---

(require bottega/lib/text disegno/lib/dagger disegno/lib/release disegno/lib/go)

(claim not-latest? (→ Image Bool))
(define (not-latest? i) (not (contains? (Image.raw i) ":latest")))

(claim No-latest (→ (List Any) Type))
(define (No-latest ns) (All not-latest? (concat-map image-of ns)))


(claim ci (→ Dir Release))
(define (ci src)
  (release (list (target "dist" (made (dir-at "dist" (compiled src))) (list "lint"))
                 (target "lint" (gate (passing (linted src)) (list (dir-at "lint" src))) (list)))))

; Per una sorgente qualsiasi la proprietà non vale: src stesso potrebbe essere un piano costruito
; con un'immagine :latest, e images lo attraversa. Si prova quindi sulle immagini che ci introduce,
; con la sorgente vuota. (montaggi-disgiunti nella ricetta 02 vale invece per ogni sorgente,
; perché i montaggi si raccolgono lungo la catena del container senza scendere negli argomenti.)
(claim ci-senza-latest (Described No-latest (realize (ci empty))))
(define ci-senza-latest auto)

; --- in negativo: il teorema che un piano sbagliato non rispetta la politica ---

(claim sbagliato Container)
(define sbagliato (pipe (container) (from "golang:latest") (with-workdir /src)))

(claim sbagliato-rifiutato (¬ (No-latest (nodes sbagliato))))
(define sbagliato-rifiutato auto)

; --- una legge generale, per induzione: map distribuisce sulla concatenazione ---
; (le leggi della libreria standard stanno in tests/checks.disegno, verificate a ogni test)

(claim map-++ (Π ((f (→ A B)) (xs (List A)) (ys (List A)))
                (≡ (map f (++ xs ys)) (++ (map f xs) (map f ys)))))
(define (map-++ f xs ys)
  (match xs
    (nil refl)
    ((:: x xs) (cong (:: (f x)) (map-++ f xs ys)))))
