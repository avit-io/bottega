#lang bottega
; 03 — Una release: si pubblica solo se i test passano
;
; Si dice che cosa si vuole e di che cosa ha bisogno: l'immagine a un indirizzo, che ha bisogno
; del controllo; e il controllo, che se risponde no lascia un resoconto al posto di tutto ciò che
; segue. L'ordine non si scrive: viene dai bisogni, e i bersagli qui sono scritti al contrario.
; Entrambi gli esiti stanno nel piano: plan li stampa tutti e due, con la condizione che li sceglie.
;
;   racket cookbook/03-release.rkt plan
;
; (run pubblicherebbe davvero l'immagine: cambia l'indirizzo del registry prima di provarlo.)

(require disegno/lib/dagger disegno/lib/release disegno/lib/go)

(claim rilascio (→ Dir Release))
(define (rilascio src)
  (release (list (target "immagine"  (made (image-at (serving (binary src)) "registry.example.com/hello:1"))
                         (list "controllo"))
                 (target "controllo" (gate (passing (vetted src))
                                           (list (dir-at "reports" (with-file empty /report.txt "go vet non passa\n"))))
                         (list)))))

(claim main (Π ((src (Host "hello"))) (Export Dir)))
(define (main src) (realize (rilascio src)))

; Il teorema, per ogni sorgente, su un piano che nessuno ha scritto: si pubblica solo dopo che i
; test sono passati. Tolto "controllo" dai bisogni dell'immagine, è rifiutato.
(claim test-prima-di-publish (Π ((src Dir)) (Before test? publish? (realize (rilascio src)))))
(define (test-prima-di-publish src) auto)
