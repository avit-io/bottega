# Ricette di banco

Script di banco piccoli, uno per idea, in ordine. Si provano dalla loro directory:

    banco 01-ciao.banco        # o ./01-ciao.banco

Uno script è fatto di domande, stati voluti e definizioni: vede ciò che vede il prompt, e si
controlla tutto prima che parta qualcosa. Non ha `run`, il gesto con cui al prompt si esegue un
comando, né ciò con cui è fatto un piano (`then`, `bind`, `for-each`): ciò che si ripete chiede
un mondo, un modulo in una cartella `lib`. Due stanno qui, in `lib/`.

| ricetta | che cosa mostra |
|---|---|
| `01-ciao` | una riga è un termine; due domande al mondo dei file, `entries` e `text` |
| `02-volere` | `want`: `dir`, `file`, `gone`; una seconda volta non fa niente |
| `03-chiedere` | `missing-of`: che cosa manca, senza toccare niente |
| `04-descrizioni` | un comando dichiarato, `into`, `write-to`: descrizioni, che una riga mostra e non esegue |
| `05-funzioni` | una funzione che calcola uno stato voluto, con il suo tipo |
| `06-un-mondo` | `lib/conta.rkt`: `glob`, `bind` ed `each` in un mondo; da fuori, una domanda |
| `07-ambiente` | `cd`, `setenv`, `getenv` e `Maybe` |
| `08-json` | `lib/pacchetto.rkt`: il JSON di uno strumento come record tipato; `or-else` deciso nel mondo |
| `09-disegno` | una descrizione di disegno (Dagger), dallo stesso script |
| `10-argomenti` | `args`: gli argomenti dello script |
| `11-git` | un repository come mondo: `current-branch`, `changes`, `history`, `missing-of`; `fmap` su una risposta |
