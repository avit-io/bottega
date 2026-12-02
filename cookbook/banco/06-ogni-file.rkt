#lang banco
; 06 — Un glob è una richiesta al mondo: risponde con una lista, e for-each fa un passo per
; elemento. Una lista di passi non si scrive: la lista tiene i dati, la funzione fa i passi.

(bind (glob "*.rkt")
      (λ (fs) (for-each (λ (f) (wc "-l" f)) fs)))
