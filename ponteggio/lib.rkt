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
; Un repo dichiara i suoi bisogni nel proprio ponteggio.rkt:
;
;   #lang prospettiva
;   (require ponteggio/lib)
;   (claim needs Environment)
;   (define needs (environment (list (tool "go" (list 1 24))) (list) (list) auto))
;
; e bottega.lib.ponteggio { file = ./ponteggio.rkt; } ne fa la devShell: un repo da solo è una
; issue di un repo (§6). Un esempio di issue è in issue.rkt.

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

; Due servizi dello stesso repo non stanno sulla stessa porta. È un controllo alla dichiarazione
; (auto), così vale anche per un repo da solo; fra repo diversi lo dice Distinct-ports.
(claim ports-apart? (→ (List Service) Bool))
(define (ports-apart? ss)
  (match ss
    (nil       true)
    ((:: s rest) (and (all (λ (t) (not (nat=? (Port.n (Service.port s)) (Port.n (Service.port t))))) rest)
                      (ports-apart? rest)))))

(record Environment
  (tools (List Tool))
  (services (List Service))
  (secrets (List Secret))
  (ok (So (ports-apart? services))))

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

(claim converged? (→ Namespace Bool))                 ; lo stesso, come valore: aperta o chiusa
(define (converged? n)
  (all (λ (m) (or (read-only? m) (at-landing? (declarations n) m))) (Namespace.mounts n)))

; --- il luogo, come un repo ---

; L'atterraggio: per ogni strumento, la dichiarazione che domina le altre. Se più dichiarazioni
; lo dominano (la stessa versione) resta l'ultima.
(claim landing-of (→ (List Tool) (List Tool) (List Tool)))
(define (landing-of ds ts)
  (match ts
    (nil (list))
    ((:: t rest)
     (if (and (tops? ds t)
              (not (any? (λ (u) (and (same? (Tool.name u) (Tool.name t)) (tops? ds u))) rest)))
         (:: t (landing-of ds rest))
         (landing-of ds rest)))))

(claim land (→ Namespace (List Tool)))
(define (land n)
  (let ((ds (declarations n)))
    (landing-of ds ds)))

(claim secrets-of (→ Namespace (List Secret)))
(define (secrets-of n)
  (concat-map (λ (m) (Environment.secrets (Mount.env m))) (Namespace.mounts n)))

; --- la richiesta: ciò che si scrive a mano per aprire una issue ---

; Quali repo, da dove, a quale ref, come; e i vincoli della issue. ponteggio/compose.rkt legge
; il ponteggio.rkt di ogni repo e ne fa il termine della issue, term.rkt.
; ponytail: path è una directory locale; il lock e i worktree (passo 3) la sostituiscono.
(record Checkout
  (name String)
  (path String)
  (ref String)
  (access Access))

(record Request
  (repos (List Checkout))
  (targets (List Tool)))
