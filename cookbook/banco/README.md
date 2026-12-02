# Ricette di banco

Script `#lang banco` piccoli, uno per idea, in ordine. Si provano dalla loro directory:

    racket 01-ciao.rkt        # o banco 01-ciao.rkt

Ogni script si controlla tutto prima di eseguire: una riga che non si tipa non fa partire niente.

| ricetta | che cosa mostra |
|---|---|
| `01-ciao` | una riga è un termine; i comandi di base sono già dichiarati |
| `02-pipe` | `into`, `write-to`, `append-to`, `read-from`: pipe e redirect |
| `03-dichiarare` | dichiarare un comando; un comando al volo con `command` |
| `04-funzioni` | una funzione che costruisce un programma, con il suo tipo |
| `05-se-va-male` | `succeeds?`, `when`, `unless`, `or-else` come `\|\|`, `quiet` ed `errors-to` per lo stderr |
| `06-ogni-file` | `glob` e `for-each` |
| `07-testo` | `stdout` come `$(…)`, `lines`, `trim`, `length` |
| `08-ambiente` | `cd`, `setenv`, `getenv` e `Maybe` |
| `09-json` | leggere il JSON di uno strumento come un record tipato |
| `10-disegno` | una pipeline di disegno (Dagger) e poi un processo, nello stesso script |
| `11-argomenti` | `args`: gli argomenti dello script |
