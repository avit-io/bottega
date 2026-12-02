#lang prospettiva
; Una issue d'esempio, scritta con il modello invece che in #lang ponteggio: api va portato al go
; di web, che si legge soltanto (ARCHITECTURE.md §2).
;
;   racket ponteggio/issue.rkt          controlla tipi e teoremi

(require ponteggio/lib)

(claim web Place)
(define web
  (place (list)
         (list (tool "node" "22") (tool "go" "1.24"))
         (list (service "vite" 5173))
         (list)
         nothing
         auto))

(claim api-before Place)
(define api-before
  (place (list)
         (list (tool "go" "1.22") (tool "golangci-lint" "1.61"))
         (list (service "postgres" 5432))
         (list (secret "DB_PASSWORD" false))
         nothing
         auto))

(claim api-after Place)                               ; il lavoro della issue
(define api-after
  (place (list)
         (list (tool "go" "1.24") (tool "golangci-lint" "1.61"))
         (list (service "postgres" 5432))
         (list (secret "DB_PASSWORD" false))
         nothing
         auto))

(claim example Place)                                 ; la issue: un luogo con due ingressi
(define example
  (place (list (input "api" "~/src/api" "main" read-write)
               (input "web" "~/src/web" "main" read-only))
         (list (tool "go" "1.24"))
         (list)
         (list)
         nothing
         auto))

(claim before Namespace)
(define before (enter example (list api-before web)))

(claim after Namespace)
(define after (enter example (list api-after web)))

; Si entra: percorsi e porte distinti, e l'atterraggio esiste (go 1.24).
(claim paths-ok (Distinct-paths before))
(define paths-ok auto)

(claim ports-ok (Distinct-ports before))
(define ports-ok auto)

(claim lands (Lands before))
(define lands auto)

; Il luogo è aperto: api dichiara ancora go 1.22.
(claim still-open (¬ (Converged before)))
(define still-open auto)

; Il lavoro fatto: api dichiara go 1.24, e la issue si chiude.
(claim closes (Converged after))
(define closes auto)
