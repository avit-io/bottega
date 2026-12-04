#lang bottega
; 10 — Un sito statico su S3, pubblicato dopo il test
;
; Il sito è una directory del piano; ciò che si vuole è che il prefisso del bucket sia quella
; directory (aws s3 sync); il controllo finale chiede a S3 se la pagina c'è e contiene il titolo.
;
; I teoremi: il sito non scrive due volte lo stesso percorso, e nessuna pubblicazione avviene
; prima del test. Che S3 abbia risposto è la verità di quel controllo, in quel momento.
;
;   racket cookbook/10-aws-static-site.rkt plan
;   disegno run  cookbook/10-aws-static-site.disegno   con AWS_ACCESS_KEY_ID e AWS_SECRET_ACCESS_KEY
;
; Per provarla senza un account: (emulated localstack) al posto di cloud, con due bersagli di cui
; il sito ha bisogno, (made (started localstack)) e (made (bucket-at a b)): LocalStack parte vuoto.

(require disegno/lib/dagger disegno/lib/files disegno/lib/release disegno/lib/aws)

(claim sito (→ Dir Dir))
(define (sito src)
  (pipe empty
        (with-file /index.html "<h1>ciao da Disegno</h1>\n")
        (put-file /robots.txt (file "robots.txt" "User-agent: *\n"))
        (put /sorgenti (only src (list "*.go" "go.mod")))))

; Il sito ha bisogno del test; e dopo si riosserva: se la pagina non risulta, resta un resoconto.
(claim pubblica (→ Aws Bucket Dir Release))
(define (pubblica a b src)
  (release (list (target "visibile" (gate (s3-including a b /site/index.html "ciao da Disegno")
                                          (list (dir-at "out" (with-file empty /PUBBLICAZIONE "la pagina non risulta su S3\n"))))
                         (list "sito"))
                 (target "sito" (made (synced a (sito src) b /site)) (list "test"))
                 (target "test" (gate (including (file-of src /main.go) "package main")
                                      (list (dir-at "out" (with-file empty /RIFIUTATO "main.go non è un programma\n"))))
                         (list)))))

(claim main (Π ((id (Host-secret "AWS_ACCESS_KEY_ID")) (key (Host-secret "AWS_SECRET_ACCESS_KEY"))
                (src (Host "hello"))) (Export Dir)))
(define (main id key src) (realize (pubblica (aws id key "eu-west-1" cloud) "disegno-sito-di-prova" src)))

; --- i teoremi: per ogni credenziale, bucket e sorgente ---

(claim sito-disgiunto (Π ((src Dir)) (Disjoint-writes (sito src))))
(define (sito-disgiunto src) auto)

(claim test-prima-della-pubblicazione
  (Π ((a Aws) (b Bucket) (src Dir)) (Before test? (aws-command? "s3" "sync") (realize (pubblica a b src)))))
(define (test-prima-della-pubblicazione a b src) auto)
