#lang bottega
; La ricetta 03 (cookbook/03-release.rkt), descritta. In questo file non c'è un comando, un branch
; o un then: solo che cosa si vuole e di che cosa ha bisogno. Il come sta nei mondi che richiede,
; lib/go.rkt e lib/rilascio.rkt, e da qui non si vede (M6).
;
;   racket cookbook/mondi/hello.rkt plan      lo stesso piano della ricetta 03

(require "lib/go.rkt" "lib/rilascio.rkt")

(claim hello (→ Dir Delivery))
(define (hello src)
  (delivery (list (target "image"  (made (image-at (serving (binary src)) "registry.example.com/hello:1")) (list "vetted"))
                  (target "vetted" (gate (passing (vetted src))
                                         (list (dir-at "reports" (with-file empty /report.txt "go vet non passa\n"))))
                          (list)))
            auto))

(claim main (Π ((src (Host "../hello"))) (Export Dir)))
(define (main src) (realize (hello src)))

; Lo stesso teorema della ricetta 03, su un piano che nessuno ha scritto.
(claim test-prima-di-publish (Π ((src Dir)) (Before test? publish? (realize (hello src)))))
(define (test-prima-di-publish src) auto)
