#lang banco
; 03 — Un nome che banco non conosce va dichiarato, una volta: poi è un nome come gli altri.
; Un comando al volo, senza dichiararlo: (command "uname" "-s").

(claim uname Command)
(define uname (command "uname"))

(uname "-s")
((command "uname") "-m")
