#lang bottega
; 02 — Una build Go
;
; Il sorgente dall'host, la compilazione in un container, il binario sull'host. Qui si dice solo
; che cosa si vuole: il binario di questo sorgente, in bin. Quale immagine, quali variabili e quale
; comando lo sa il mondo di Go (disegno/lib/go.rkt), una volta: è lì che si scrive un container
; con i suoi comandi, e da qui non si vede. La cache dei moduli è l'unico stato che persiste tra
; le esecuzioni: per questo cache-volume è uno snodo dichiarato del nucleo.
;
;   racket cookbook/02-go-build.rkt plan
;   racket cookbook/02-go-build.rkt run     scrive cookbook/bin/hello

(require bottega/lib/paths disegno/lib/dagger disegno/lib/release disegno/lib/go)

(claim main (Π ((src (Host "hello"))) (Export Dir)))
(define (main src) (deliver (dir-at "bin" (binary src))))

; Teoremi, non linter. I percorsi sono punti: che il binario stia dentro la directory esportata
; si prova; e i montaggi del container che compila sono disgiunti, per ogni sorgente.
(claim binario-dentro-out (⊑ (/ /out "hello") /out))
(define binario-dentro-out auto)

(claim montaggi-disgiunti (Π ((src Dir)) (Disjoint-mounts (binary src))))
(define (montaggi-disgiunti src) auto)
