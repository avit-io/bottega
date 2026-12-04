#lang bottega
; 09 — AWS Parameter Store: la configurazione di un servizio, scritta dopo i test
;
; Le credenziali sono segreti dichiarati nella firma di main: il piano nomina le variabili
; d'ambiente, mai i valori. Un parametro con un valore è ciò che si vuole; chiedere al Parameter
; Store se un parametro vale un certo testo è un'osservazione, fatta dalla CLI in un container.
;
; I teoremi dicono che ogni parametro sta sotto /app/prod, che nessuno è scritto prima del test e
; che nessuno si scrive due volte. Il controllo finale dice com'è andata quella volta: è la
; verità di quel controllo, non un assioma sul Parameter Store.
;
;   racket cookbook/09-aws-parameters.rkt plan
;   disegno run  cookbook/09-aws-parameters.disegno   con AWS_ACCESS_KEY_ID e AWS_SECRET_ACCESS_KEY
;
; Per provarla senza un account: (aws id key "eu-west-1" (emulated localstack)) al posto di cloud.
; LocalStack gira come service di Dagger: un bersaglio (made (started localstack)), di cui gli altri
; hanno bisogno, lo tiene vivo tra un passo e l'altro.

(require bottega/lib/text bottega/lib/paths disegno/lib/release disegno/lib/go disegno/lib/aws)

; La configurazione: nomi come percorsi, valori come testo; la password è un segreto. Ogni
; parametro ha bisogno di ciò che gli si dice: niente da solo, il test dentro un rilascio.
(claim configura (→ Aws Secret (List String) (List Target)))
(define (configura a password needs)
  (list (target "db-host"     (made (parameter-at a /app/prod/db-host "db.internal")) needs)
        (target "db-port"     (made (parameter-at a /app/prod/db-port "5432")) needs)
        (target "db-password" (made (secure-parameter-at a /app/prod/db-password password)) needs)))

(claim rilascio (→ Aws Secret Dir Release))
(define (rilascio a password src)
  (release (++ (list (target "scritto" (gate (parameter-being a /app/prod/db-port "5432")
                                             (list (dir-at "out" (with-file empty /PARAMETRI "db-port non risulta scritto\n"))))
                             (list "db-host" "db-port" "db-password"))
                     (target "test" (gate (has-go-mod src)
                                          (list (dir-at "out" (with-file empty /RIFIUTATO "il test non è passato\n"))))
                             (list)))
               (configura a password (list "test")))
           auto))

(claim main (Π ((id (Host-secret "AWS_ACCESS_KEY_ID")) (key (Host-secret "AWS_SECRET_ACCESS_KEY"))
                (password (Host-secret "DB_PASSWORD")) (src (Host "hello"))) (Export Dir)))
(define (main id key password src) (realize (rilascio (aws id key "eu-west-1" cloud) password src)))

; --- i teoremi: per ogni credenziale, password e sorgente ---

(claim sotto-prod (Π ((a Aws) (pw Secret) (src Dir)) (Parameters-within /app/prod (realize (rilascio a pw src)))))
(define (sotto-prod a pw src) auto)

(claim test-prima-dei-parametri (Π ((a Aws) (pw Secret) (src Dir)) (Before test? ssm? (realize (rilascio a pw src)))))
(define (test-prima-dei-parametri a pw src) auto)

(claim nessun-doppione (Π ((a Aws) (pw Secret)) (Pairwise ⋔ (parameters (realize (release (configura a pw (list)) auto))))))
(define (nessun-doppione a pw) auto)

; Una regione che non esiste non si scrive: «eu-west-9» is not a valid Region.
