#lang bottega
; 01 — File: leggere dall'host, costruire, scrivere
;
; Il programma non tocca il disco: dichiara cosa riceve, (Host "percorso") nella firma di main,
; e che cosa vuole, una directory a un percorso (dir-at). Le directory sono valori immutabili: scrivere è costruirne una
; nuova. I percorsi relativi si intendono rispetto alla cartella di questo file.
;
;   racket cookbook/01-files.rkt plan     il piano: un documento GraphQL
;   racket cookbook/01-files.rkt run     lo scrive in cookbook/out/

(require bottega/lib/text bottega/lib/net disegno/lib/dagger disegno/lib/release)

(claim web Port)
(define web 8080)

; Una configurazione resa come testo: concat e show calcolano sui letterali.
(claim config String)
(define config (string-append "[server]\nporta = " (show (Port.n web)) "\n"))

(claim con-config (→ Dir Dir))
(define (con-config src)
  (pipe src
        (with-file /config/app.toml config)
        (with-file /LEGGIMI "generato da Disegno\n")))

; Ciò che si vuole: questa directory, in out. dir-at aggiunge al contenuto della destinazione.
(claim main (Π ((src (Host "hello"))) (Export Dir)))
(define (main src) (deliver (dir-at "out" (con-config src))))
