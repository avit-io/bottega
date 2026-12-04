#lang bottega
; La ricetta 10 (cookbook/10-aws-static-site.rkt), descritta: un sito su S3, dopo il test, e si
; riosserva che la pagina ci sia.
;
;   racket cookbook/mondi/site.rkt plan      lo stesso piano della ricetta 10

(require "lib/rilascio.rkt")

(claim sito (→ Dir Dir))
(define (sito src)
  (pipe empty
        (with-file /index.html "<h1>ciao da Disegno</h1>\n")
        (put-file /robots.txt (file "robots.txt" "User-agent: *\n"))
        (put /sorgenti (only src (list "*.go" "go.mod")))))

(claim site (→ Aws Bucket Dir Delivery))
(define (site a b src)
  (delivery (list (target "visibile" (gate (s3-including a b /site/index.html "ciao da Disegno")
                                           (list (dir-at "out" (with-file empty /PUBBLICAZIONE "la pagina non risulta su S3\n"))))
                          (list "sito"))
                  (target "sito" (made (synced a (sito src) b /site)) (list "test"))
                  (target "test" (gate (including (file-of src /main.go) "package main")
                                       (list (dir-at "out" (with-file empty /RIFIUTATO "main.go non è un programma\n"))))
                          (list)))
            auto))

(claim main (Π ((id (Host-secret "AWS_ACCESS_KEY_ID")) (key (Host-secret "AWS_SECRET_ACCESS_KEY"))
                (src (Host "../hello"))) (Export Dir)))
(define (main id key src) (realize (site (aws id key "eu-west-1" cloud) "disegno-sito-di-prova" src)))

; Gli stessi teoremi della ricetta 10.
(claim sito-disgiunto (Π ((src Dir)) (Disjoint-writes (sito src))))
(define (sito-disgiunto src) auto)

(claim test-prima-della-pubblicazione
  (Π ((a Aws) (b Bucket) (src Dir)) (Before test? (aws-command? "s3" "sync") (realize (site a b src)))))
(define (test-prima-della-pubblicazione a b src) auto)
