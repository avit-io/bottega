#lang prospettiva
; ponteggio: un ambiente per una issue, come dato (ARCHITECTURE.md §2).
;
; Ogni repo dichiara che cosa gli serve (Environment). La issue dice quali repo, a quale ref, in
; lettura o in scrittura, e i propri vincoli (Issue). compose ne fa il Namespace: un luogo solo,
; con un ambiente solo. Le dichiarazioni sono vincoli di un reticolo, come in CUE: un repo in
; scrittura dice «almeno la mia versione», uno in lettura «esattamente», la issue «almeno».
; L'atterraggio è la versione maggiore dichiarata; si entra se l'unificazione non è ⊥ (Lands), si
; chiude quando ogni repo in scrittura è all'atterraggio (Converged).
;
;   racket ponteggio/issue.rkt          controlla tipi e teoremi
;
; ponytail: le dichiarazioni dei repo sono scritte qui a mano; il passo 2 le legge dai repo, al
; commit del lock, e i tipi passano in una libreria quando le issue diventano due.

(require bottega/lib/text bottega/lib/net)

; --- le versioni: sequenze di naturali, in ordine lessicografico ---

(claim version≤? (→ (List Nat) (List Nat) Bool))
(define (version≤? a b)
  (match* (a b)
    ((nil _)                 true)
    (((:: _ _) nil)          false)
    (((:: x xs) (:: y ys))   (if (nat=? x y) (version≤? xs ys) (<? x y)))))

; --- che cosa dichiara un repo ---

(record Tool
  (name String)
  (version (List Nat)))

(record Service
  (name String)
  (port Port))

; Un segreto è solo un nome: il tipo non ha un posto per il valore. Per questo «i segreti
; compaiono solo come nomi» non è un teorema da provare, è la forma del dato.
(record Secret
  (name String))

(record Environment
  (tools (List Tool))
  (services (List Service))
  (secrets (List Secret)))

; --- che cosa dichiara la issue ---

; L'accesso decide il vincolo: chi si scrive può salire, chi si legge no.
(data Access (read-only) (read-write))

(record Repo
  (name String)
  (ref String)
  (access Access)
  (env Environment))                                  ; la dichiarazione del repo, a quel ref

(record Issue
  (repos (List Repo))
  (targets (List Tool)))                              ; i vincoli della issue: «almeno»

; --- la composizione ---

(record Mount
  (path String)
  (access Access)
  (env Environment))

(record Namespace
  (mounts (List Mount))
  (targets (List Tool)))

(claim mount-of (→ Repo Mount))
(define (mount-of r)
  (mount (string-append "mnt/" (Repo.name r)) (Repo.access r) (Repo.env r)))

(claim compose (→ Issue Namespace))
(define (compose i)
  (namespace (map mount-of (Issue.repos i)) (Issue.targets i)))

(claim services (→ Namespace (List Service)))
(define (services n)
  (concat-map (λ (m) (Environment.services (Mount.env m))) (Namespace.mounts n)))

; Tutti i vincoli sulle versioni: quelli dei repo e quelli della issue.
(claim declarations (→ Namespace (List Tool)))
(define (declarations n)
  (++ (concat-map (λ (m) (Environment.tools (Mount.env m))) (Namespace.mounts n))
      (Namespace.targets n)))

(claim read-only? (→ Mount Bool))
(define (read-only? m)
  (match (Mount.access m)
    (read-only  true)
    (read-write false)))

; u è all'atterraggio se nessuna dichiarazione dello stesso strumento la supera: l'atterraggio è
; il maggiore, quindi chi lo domina è lui.
(claim tops? (→ (List Tool) Tool Bool))
(define (tops? ds u)
  (all (λ (d) (or (distinct? (Tool.name d) (Tool.name u)) (version≤? (Tool.version d) (Tool.version u)))) ds))

(claim at-landing? (→ (List Tool) Mount Bool))
(define (at-landing? ds m)
  (all (λ (u) (tops? ds u)) (Environment.tools (Mount.env m))))

; --- all'ingresso ---

; Nessun percorso montato due volte.
(data Path≠ : (→ Mount Mount Type)
  (path-distinct : (Π ((a Mount) (b Mount)) (→ (So (distinct? (Mount.path a) (Mount.path b))) (Path≠ a b)))))

(claim Distinct-paths (→ Namespace Type))
(define (Distinct-paths n) (Pairwise Path≠ (Namespace.mounts n)))

; Le porte dei servizi non collidono: la rete della issue è una sola.
(claim Distinct-ports (→ Namespace Type))
(define (Distinct-ports n) (Pairwise port≠ (map Service.port (services n))))

; L'unificazione non è ⊥: un repo in lettura non può salire, quindi è già all'atterraggio.
(claim Lands (→ Namespace Type))
(define (Lands n)
  (All (λ (m) (or (not (read-only? m)) (at-landing? (declarations n) m))) (Namespace.mounts n)))

; --- alla chiusura ---

; Ogni repo in scrittura dichiara esattamente l'atterraggio: il luogo è concreto.
(claim Converged (→ Namespace Type))
(define (Converged n)
  (All (λ (m) (or (read-only? m) (at-landing? (declarations n) m))) (Namespace.mounts n)))

; --- una issue: api va portato al go di web, che si legge soltanto ---

(claim web Environment)
(define web
  (environment (list (tool "node" (list 22)) (tool "go" (list 1 24)))
               (list (service "vite" 5173))
               (list)))

(claim api-before Environment)
(define api-before
  (environment (list (tool "go" (list 1 22)) (tool "golangci-lint" (list 1 61)))
               (list (service "postgres" 5432))
               (list (secret "DB_PASSWORD"))))

(claim api-after Environment)                          ; il lavoro della issue
(define api-after
  (environment (list (tool "go" (list 1 24)) (tool "golangci-lint" (list 1 61)))
               (list (service "postgres" 5432))
               (list (secret "DB_PASSWORD"))))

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
