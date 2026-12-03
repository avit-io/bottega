#lang bottega
; ponteggio: il luogo, come dato (ARCHITECTURE.md §2 e §3).
;
; Un luogo (Place) ha dei vincoli propri, strumenti, servizi e segreti, e può avere degli
; ingressi: altri luoghi da cui prende vincoli. Un repo è un luogo senza ingressi, una issue è un
; luogo con ingressi, i repo. I vincoli sono un reticolo, come in CUE: uno strumento dichiarato
; dice «almeno quella versione»; è l'ingresso in sola lettura a renderlo «esattamente».
; L'atterraggio è la versione maggiore dichiarata; si entra se l'unificazione non è ⊥ (Lands), si
; chiude quando ogni ingresso in scrittura è all'atterraggio (Converged).
;
; Un luogo è un valore, in un file #lang bottega che si chiama ponteggio.rkt:
;
;   #lang bottega
;   (require ponteggio/lib)
;   (claim the-place Place)
;   (define the-place (place (list) (list (tool "go" "1.24")) (list) (list) nothing auto))
;
; enter compone un luogo con i luoghi dei suoi ingressi, letti dai loro ponteggio.rkt
; (ponteggio/compose.rkt). Un esempio di issue scritta qui, a mano, è in issue.rkt.

(require bottega/lib/text bottega/lib/net bottega/lib/version)

; --- i vincoli ---

(record Tool
  (name String)
  (version Version))                                  ; "" è «qualunque»

(record Service
  (name String)
  (port Port))

; Un segreto è solo un nome: il tipo non ha un posto per il valore. Per questo «i segreti
; compaiono solo come nomi» non è un teorema da provare, è la forma del dato. confirm: il factotum
; non lo usa finché qualcuno, fuori dal luogo, non dice sì (ARCHITECTURE.md §7).
(record Secret
  (name String)
  (confirm Bool))

; Due servizi dello stesso luogo non stanno sulla stessa porta. È un controllo alla dichiarazione
; (auto), così vale anche per un repo da solo; fra luoghi diversi lo dice Distinct-ports.
(claim ports-apart? (→ (List Service) Bool))
(define (ports-apart? ss)
  (match ss
    (nil       true)
    ((:: s rest) (and (all (λ (t) (not (nat=? (Port.n (Service.port s)) (Port.n (Service.port t))))) rest)
                      (ports-apart? rest)))))

; Due strumenti, o due ingressi, con lo stesso nome: un nome dice una cosa sola.
(claim names-apart? (→ (List String) Bool))
(define (names-apart? ns)
  (match ns
    (nil       true)
    ((:: n rest) (and (all (λ (m) (distinct? n m)) rest) (names-apart? rest)))))

; --- gli ingressi ---

; L'accesso decide il vincolo: chi si scrive può salire, chi si legge no.
(data Access (read-only) (read-write))

(record Input
  (name String)
  (path String)                                       ; ponytail: una directory locale, finché non c'è il lock
  (ref String)
  (access Access))

; Quale funzione fa la devShell del luogo: un flake e un attributo, come
; "github:avit-io/bottega" e "lib.ponteggio". nothing: quella di bottega.
(record Projection
  (flake String)
  (function String))

(record Place
  (inputs (List Input))
  (tools (List Tool))
  (services (List Service))
  (secrets (List Secret))
  (projection (Maybe Projection))
  (ok (So (and (ports-apart? services)
               (and (names-apart? (map Tool.name tools)) (names-apart? (map Input.name inputs)))))))

; --- la composizione ---

(record Mount
  (path String)
  (access Access)
  (place Place))

(record Namespace
  (mounts (List Mount))
  (here Place))                                       ; il luogo stesso, con i suoi vincoli

(claim mounts-of (→ (List Input) (List Place) (List Mount)))
(define (mounts-of is ps)
  (match* (is ps)
    ((nil _)                (list))
    (((:: _ _) nil)         (list))
    (((:: i is) (:: p ps))  (:: (mount (string-append "mnt/" (Input.name i)) (Input.access i) p) (mounts-of is ps)))))

; Il luogo here, con i luoghi dei suoi ingressi, nell'ordine in cui li nomina.
(claim enter (→ Place (List Place) Namespace))
(define (enter here ps)
  (namespace (mounts-of (Place.inputs here) ps) here))

(claim services (→ Namespace (List Service)))
(define (services n)
  (++ (concat-map (λ (m) (Place.services (Mount.place m))) (Namespace.mounts n))
      (Place.services (Namespace.here n))))

(claim secrets-of (→ Namespace (List Secret)))
(define (secrets-of n)
  (++ (concat-map (λ (m) (Place.secrets (Mount.place m))) (Namespace.mounts n))
      (Place.secrets (Namespace.here n))))

; Tutti i vincoli sulle versioni: quelli degli ingressi e quelli del luogo.
(claim declarations (→ Namespace (List Tool)))
(define (declarations n)
  (++ (concat-map (λ (m) (Place.tools (Mount.place m))) (Namespace.mounts n))
      (Place.tools (Namespace.here n))))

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
  (all (λ (u) (tops? ds u)) (Place.tools (Mount.place m))))

; --- all'ingresso ---

; Nessun percorso montato due volte.
(data Path≠ : (→ Mount Mount Type)
  (path-distinct : (Π ((a Mount) (b Mount)) (→ (So (distinct? (Mount.path a) (Mount.path b))) (Path≠ a b)))))

(claim Distinct-paths (→ Namespace Type))
(define (Distinct-paths n) (Pairwise Path≠ (Namespace.mounts n)))

; Le porte dei servizi non collidono: la rete del luogo è una sola.
(claim Distinct-ports (→ Namespace Type))
(define (Distinct-ports n) (Pairwise port≠ (map Service.port (services n))))

; L'unificazione non è ⊥: un ingresso in lettura non può salire, quindi è già all'atterraggio.
(claim Lands (→ Namespace Type))
(define (Lands n)
  (All (λ (m) (or (not (read-only? m)) (at-landing? (declarations n) m))) (Namespace.mounts n)))

; --- alla chiusura ---

; Ogni ingresso in scrittura dichiara esattamente l'atterraggio: il luogo è concreto.
(claim Converged (→ Namespace Type))
(define (Converged n)
  (All (λ (m) (or (read-only? m) (at-landing? (declarations n) m))) (Namespace.mounts n)))

(claim converged? (→ Namespace Bool))                 ; lo stesso, come valore: aperta o chiusa
(define (converged? n)
  (all (λ (m) (or (read-only? m) (at-landing? (declarations n) m))) (Namespace.mounts n)))

; --- l'atterraggio ---

; Per ogni strumento, la dichiarazione che domina le altre. Se più dichiarazioni lo dominano (la
; stessa versione) resta l'ultima.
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
