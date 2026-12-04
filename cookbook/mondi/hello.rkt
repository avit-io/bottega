#lang bottega
; La ricetta 03 (cookbook/03-release.rkt), descritta. In questo file non c'è un comando, un branch
; o un then: solo che cosa si vuole. Il come sta nei mondi che richiede, go.rkt e rilascio.rkt.
;
;   racket cookbook/mondi/hello.rkt plan      lo stesso piano della ricetta 03

(require disegno/lib/dagger "go.rkt" "rilascio.rkt")

(claim hello (→ Dir Release))
(define (hello src)
  (release #:passing   (list (vetted src))
           #:wants     (list (image-at (serving (binary src)) "registry.example.com/hello:1"))
           #:otherwise (list (dir-at "reports" (with-file empty /report.txt "go vet non passa\n")))))

(claim main (Π ((src (Host "../hello"))) (Export Dir)))
(define (main src) (realize (hello src)))

; Lo stesso teorema della ricetta 03, su un piano che nessuno ha scritto.
(claim test-prima-di-publish (Π ((src Dir)) (Before test? publish? (realize (hello src)))))
(define (test-prima-di-publish src) auto)
