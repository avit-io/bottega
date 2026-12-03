#lang bottega
; La macchina di prova: due servizi utente. Si costruisce solo se le prove valgono.

(require bottega/lib/text bottega/lib/net bottegaos/lib)

(claim the-machine Machine)
(define the-machine
  (machine (list (service "eco" "/run/current-system/sw/bin/sleep infinity" 8080)
                 (service "api" "/run/current-system/sw/bin/sleep infinity" 8081))
           auto
           auto))
