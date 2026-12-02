#lang banco
; 08 — cd e setenv sono passi: valgono per i passi che seguono. getenv risponde Maybe String:
; una variabile che manca è nothing, non una stringa vuota.

(cd "/tmp")
(pwd)
(setenv "SALUTO" "ciao")
(bind (getenv "SALUTO")
      (λ (v) (the (Cmd Out) (match v
               (nothing (echo "non c'è"))
               ((just s) (echo "SALUTO =" s))))))
