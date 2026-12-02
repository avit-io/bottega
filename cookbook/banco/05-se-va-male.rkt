#lang banco
; 05 — Un passo che fallisce, da solo, ferma lo script col suo exit code. succeeds? chiede se va
; a buon fine senza fermare niente, e when/unless decidono su quella risposta. or-else è il || di
; bash: se il primo fallisce, il secondo. quiet butta lo stderr, errors-to lo scrive in un file.

(when (succeeds? (into (echo "rosso verde") (grep "-q" "verde")))
  (echo "c'è il verde"))
(unless (succeeds? (quiet (ls "/non/esiste")))
  (echo "niente /non/esiste"))
(or-else (quiet (ls "/non/esiste")) (echo "ripiego"))
(or-else (errors-to "/tmp/banco-errori.txt" (ls "/non/esiste")) (cat "/tmp/banco-errori.txt"))
