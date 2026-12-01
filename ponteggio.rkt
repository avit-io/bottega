#lang ponteggio
; Che cosa serve per lavorare su bottega: un luogo senza ingressi (ponteggio/ARCHITECTURE.md §3).
; flake.nix ne fa la devShell; una issue che monta bottega legge i suoi vincoli da qui.

(tools (racket "9.1")
       (dagger "1.0.0"))
