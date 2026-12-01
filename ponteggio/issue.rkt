#lang prospettiva
; Una issue d'esempio: api va portato al go di web, che si legge soltanto (ARCHITECTURE.md §2).
;
;   racket ponteggio/issue.rkt          controlla tipi e teoremi

(require ponteggio/lib)

(claim web Environment)
(define web
  (environment (list (tool "node" (list 22)) (tool "go" (list 1 24)))
               (list (service "vite" 5173))
               (list) auto))

(claim api-before Environment)
(define api-before
  (environment (list (tool "go" (list 1 22)) (tool "golangci-lint" (list 1 61)))
               (list (service "postgres" 5432))
               (list (secret "DB_PASSWORD")) auto))

(claim api-after Environment)                          ; il lavoro della issue
(define api-after
  (environment (list (tool "go" (list 1 24)) (tool "golangci-lint" (list 1 61)))
               (list (service "postgres" 5432))
               (list (secret "DB_PASSWORD")) auto))

(claim example (→ Environment Issue))
(define (example api)
  (issue (list (repo "api" "main" read-write api)
               (repo "web" "main" read-only web))
         (list (tool "go" (list 1 24)))))

; Si entra: percorsi e porte distinti, e l'atterraggio esiste (go 1.24).
(claim paths-ok (Distinct-paths (compose (example api-before))))
(define paths-ok auto)

(claim ports-ok (Distinct-ports (compose (example api-before))))
(define ports-ok auto)

(claim lands (Lands (compose (example api-before))))
(define lands auto)

; Il luogo è aperto: api dichiara ancora go 1.22.
(claim still-open (¬ (Converged (compose (example api-before)))))
(define still-open auto)

; Il lavoro fatto: api dichiara go 1.24, e la issue si chiude.
(claim closes (Converged (compose (example api-after))))
(define closes auto)
