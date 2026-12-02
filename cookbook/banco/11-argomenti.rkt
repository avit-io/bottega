#lang banco
; 11 — Gli argomenti dello script: args è una richiesta, una lista di stringhe, vuota al prompt.
;
;   banco 11-argomenti.rkt uno due

(bind args (λ (as) (for-each (λ (a) (echo "argomento:" a)) as)))
