#lang banco
; 09 — Verso nu: l'uscita JSON di uno strumento si legge come un valore tipato. Il record dice la
; forma, con i nomi dello strumento; read-as la controlla, e un campo che manca è un errore chiaro.

(record Package (name String) (version String))

(bind (read-as Package (stdout (cat "package.json")))
      (λ (p) (echo (Package.name p) "è alla versione" (Package.version p))))
