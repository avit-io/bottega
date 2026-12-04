#lang bottega
; 08 — Un rilascio in sequenza: test, staging, controllo, prod
;
; Ogni bersaglio dice di che cosa ha bisogno: prod che staging risponda, il controllo che staging
; sia rilasciato, staging che il test passi. Un deploy è un atto, fuori dalla cache, e un controllo
; sul mondo si fa quando ci si arriva, dopo lo staging. Che cosa sia un ambiente lo sa un mondo
; scritto accanto, cookbook/lib/environments.rkt: lì il deploy è un echo, per non toccare niente.
;
; I teoremi dicono che il test viene prima di ogni deploy e che prod viene dopo staging: è una
; verità sulla forma del piano. Che il test abbia risposto sì è la verità di quel test, in quel
; momento, non del mondo: guida il ramo e non diventa un assioma.
;
;   racket cookbook/08-release-flow.rkt plan     una sequenza di uscite per ogni esito
;   racket cookbook/08-release-flow.rkt run

(require disegno/lib/dagger disegno/lib/release disegno/lib/go "lib/environments.rkt")

(claim rilascio (→ Dir Release))
(define (rilascio src)
  (release (list (target "prod"     (made (deployed "prod")) (list "risponde"))
                 (target "risponde" (gate answering (list)) (list "staging"))
                 (target "staging"  (made (deployed "staging")) (list "test"))
                 (target "test"     (gate (has-go-mod src)
                                          (list (dir-at "out" (with-file empty /RIFIUTATO "il test non è passato\n"))))
                         (list)))))

(claim main (Π ((src (Host "hello"))) (Export Dir)))
(define (main src) (realize (rilascio src)))

; --- l'ordine, per ogni sorgente ---

(claim test-prima-del-deploy (Π ((src Dir)) (Before test? apply? (realize (rilascio src)))))
(define (test-prima-del-deploy src) auto)

(claim prod-dopo-staging (Π ((src Dir)) (Precedes (deploys? "staging") (deploys? "prod") (realize (rilascio src)))))
(define (prod-dopo-staging src) auto)

; E il contrario: un deploy in prod da solo non rispetta l'ordine.
(claim prod-diretto (¬ (Precedes (deploys? "staging") (deploys? "prod") (deliver (deployed "prod")))))
(define prod-diretto auto)
