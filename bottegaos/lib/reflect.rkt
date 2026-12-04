#lang bottega
; BottegaOS: la riflessione (ARCHITECTURE.md §5, passo 2). I servizi utente vivi, letti da
; systemd come termini, e confrontati con una Machine: ciò che è dichiarato e non gira.
; Al prompt di banco: (require bottegaos/lib/reflect bottegaos/machine), poi (reflect the-machine).
; Sta in una cartella lib: qui si scrive come si legge systemd (PRINCIPLES.md M6).
;
; ponytail: confronta i nomi, non le porte: che un servizio ascolti sulla sua PORT non lo legge
; nessuno (ss dà solo testo). E guarda in un verso solo: ciò che gira senza essere dichiarato
; non è della macchina dirlo, finché la macchina non dichiara tutto il sistema.

; banco/lib/cmd porta con sé il Service di Dagger (disegno/lib/engine): qui bastano il piano e i processi.
(require bottega/lib/text bottega/lib/net bottega/lib/plan banco/lib/proc bottegaos/lib)

; ciò che vede chi descrive: la domanda, e i termini con cui risponde e si prova
(export (Unit unit load active sub description) unit running? missing units reflect)

; Una riga di `systemctl --user list-units --output=json`. active è una stringa: gli stati di
; systemd sono otto e crescono; qui conta solo "active".
(record Unit (unit String) (load String) (active String) (sub String) (description String))

(claim running? (→ (List Unit) Service Bool))
(define (running? us s)
  (any? (λ (u) (and (same? (Unit.unit u) (string-append (Service.name s) ".service"))
                    (same? (Unit.active u) "active")))
        us))

(claim missing (→ Machine (List Unit) (List Service)))
(define (missing m us) (filter (λ (s) (not (running? us s))) (Machine.services m)))

(claim units (Cmd (List Unit)))
(define units
  (read-as (List Unit)
           (fmap Out.stdout (ask (process (exec "systemctl" (list "--user" "list-units" "--type=service" "--all" "--output=json")))))))

(claim reflect (→ Machine (Cmd (List Service))))
(define (reflect m) (fmap (missing m) units))
