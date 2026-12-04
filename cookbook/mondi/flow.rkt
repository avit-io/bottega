#lang bottega
; La ricetta 08 (cookbook/08-release-flow.rkt), descritta: test, staging, controllo, prod. I
; bersagli sono scritti alla rinfusa: l'ordine viene dai bisogni.
;
;   racket cookbook/mondi/flow.rkt plan      lo stesso piano della ricetta 08

(require "lib/rilascio.rkt" "lib/ambienti.rkt")

(claim flow (→ Dir Delivery))
(define (flow src)
  (delivery (list (target "prod"    (made (deployed "prod")) (list "risponde"))
                  (target "risponde" (gate answering (list)) (list "staging"))
                  (target "staging" (made (deployed "staging")) (list "test"))
                  (target "test"    (gate (has-go-mod src)
                                          (list (dir-at "out" (with-file empty /RIFIUTATO "il test non è passato\n"))))
                          (list)))
            auto))

(claim main (Π ((src (Host "../hello"))) (Export Dir)))
(define (main src) (realize (flow src)))

; Gli stessi teoremi della ricetta 08.
(claim test-prima-del-deploy (Π ((src Dir)) (Before test? apply? (realize (flow src)))))
(define (test-prima-del-deploy src) auto)

(claim prod-dopo-staging (Π ((src Dir)) (Precedes (deploys? "staging") (deploys? "prod") (realize (flow src)))))
(define (prod-dopo-staging src) auto)
