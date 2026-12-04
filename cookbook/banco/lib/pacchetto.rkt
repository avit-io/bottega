#lang bottega
; Un mondo del cookbook: il JSON di uno strumento letto come un record tipato, una volta, dove
; entra (PRINCIPLES.md B4). Il record dice la forma, con i nomi dello strumento; read-as la
; controlla, e un campo che manca è un errore chiaro. Che cosa fare se va male lo decide il mondo:
; or-else è il || di una shell.
(require bottega/lib/text bottega/lib/plan banco/lib/proc banco/lib/cmd)

(export (Package name version) package-of version-of)

(record Package
  (name String)
  (version String))

(claim package-of (→ String (Cmd Package)))
(define (package-of f) (read-as Package (stdout (run (quiet (exec "cat" (list "--" f)))))))

(claim version-of (→ String (Cmd String)))               ; "?" se il file non c'è o non ha la forma
(define (version-of f) (or-else (fmap Package.version (package-of f)) (ret "?")))
