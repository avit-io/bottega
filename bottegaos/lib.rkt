#lang bottega
; BottegaOS: la macchina come termine (ARCHITECTURE.md §5, passo 2).
;
; Una macchina è l'elenco dei suoi servizi utente, con le prove che la proiezione verso NixOS
; non perde niente. Un servizio riceve la sua porta nell'ambiente (PORT): così «due servizi non
; stanno sulla stessa porta» parla di ciò che il servizio apre davvero, non di un'etichetta.
; Il nome diventa il nome dell'unità systemd: due nomi uguali sarebbero una chiave sola nel
; modulo NixOS, e un servizio sparirebbe in silenzio.

(require bottega/lib/text bottega/lib/net)

(record Service
  (name String)                     ; l'unità: <name>.service
  (exec String)                     ; il comando, con PORT nell'ambiente
  (port Port))

(data name≠ : (→ String String Prop)
  (name-distinct : (Π ((a String) (b String)) (→ (So (distinct? a b)) (name≠ a b)))))

(claim Distinct-names (→ (List Service) Type))
(define (Distinct-names ss) (Pairwise name≠ (map Service.name ss)))

(claim Distinct-ports (→ (List Service) Type))
(define (Distinct-ports ss) (Pairwise port≠ (map Service.port ss)))

(record Machine
  (services (List Service))
  (names (Distinct-names services))
  (ports (Distinct-ports services)))
