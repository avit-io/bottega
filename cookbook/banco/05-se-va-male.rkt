#lang banco
; 05 — succeeds? chiede se un passo va a buon fine, senza fermare lo script: when e unless
; decidono su quella risposta. Un passo che fallisce, da solo, ferma lo script col suo exit code.

(when (succeeds? (into (echo "rosso verde") (grep "-q" "verde")))
  (echo "c'è il verde"))
(unless (succeeds? (ls "/non/esiste"))
  (echo "niente /non/esiste"))
