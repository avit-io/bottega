# bottega in Emacs Lisp (ramo `toelisp`)

Un tentativo: il linguaggio controllato e compilato da Emacs stesso, senza Racket. Il nucleo è
portato modulo per modulo, con gli stessi nomi e lo stesso ordine dei calcoli, così le due
versioni si possono confrontare su ogni file.

| Racket | Emacs Lisp |
|---|---|
| `core/term.rkt`, `core/ast.rkt` | `bottega-term.el` (con la stampa alla maniera di `write`) |
| `core/state.rkt` | `bottega-state.el` |
| `core/level.rkt` | `bottega-level.el` |
| `core/eval.rkt`, `core/primitives.rkt` | `bottega-eval.el` |
| `core/unify.rkt`, `core/kernel.rkt` | `bottega-unify.el` |
| `core/print.rkt` | `bottega-print.el` |
| `read-syntax` | `bottega-reader.el` |
| `core/surface.rkt` | `bottega-surface.el` |
| `core/elab.rkt` | `bottega-elab.el` |
| `core/define.rkt` | `bottega-define.el` |
| `check.rkt` | `bottega-check.el` |
| `elisp.rkt` | `bottega-elisp.el` |
| `#lang bottega`, DrRacket | `bottega.el`: `bottega-require`, `bottega-mode` |

## Un modulo, nel porting

La sintassi non cambia. Cambiano la prima riga, l'estensione e la strada verso Emacs.
`core/harpoon.rkt` di Scalpello diventa `core/harpoon.bot`:

```racket
;;; harpoon.bot --- the core of the harpoon  -*- mode: bottega -*-
(require bottega/lib/text)

(claim add (→ String (List String) (List String)))
(define (add f fs)
  (if (contains? f fs) fs (++ fs (:: f nil))))

(claim at-most-one (Π ((f String) (fs (List String)))
                     (So (≤? (length (add f fs)) (add1 (length fs))))))
(define (at-most-one f fs) (at-most-one-if (contains? f fs) fs f))
…
```

e `lisp/scalpello-harpoon-core.el`, che oggi è generato da Racket e versionato, sparisce. In
`lisp/scalpello-harpoon.el` il suo `require` diventa:

```elisp
(require 'bottega)
(bottega-require "../core/harpoon" scalpello-harpoon-core)
```

`bottega-require` è una macro: quando il file viene compilato (o caricato senza compilarlo) il
kernel controlla il modulo e la forma si espande nelle `defun` che `elisp.rkt` scriveva nel file
generato. Le stesse `defun`: stesso backend, stessa cancellazione. I teoremi restano, come testo,
nella proprietà `bottega-theorems` di `scalpello-harpoon-core`. Una prova rotta ferma la
compilazione alla sua riga del modulo; da `tests/elisp-port/`, con una prova sbagliata in fondo
a `esempi.bot`:

```
esempi-use.el:11:2: Error: …/esempi.bot:97:14: wrong: refl: expected (≡ 3 4), found (≡ 3 3)
```

L'espansione è Emacs Lisp puro: un file compilato si carica senza bottega. Un file caricato
senza compilarlo controlla il modulo una volta sola: l'espansione si tiene in
`bottega-cache-directory` (`~/.cache/bottega`), sotto un nome fatto dal contenuto del modulo, dei
suoi `require` e di bottega stesso, come Racket tiene i `compiled/`. Se il `.bot` cambia dopo la
compilazione, il caricamento lo dice. Un `.rkt` con `#lang bottega`
si legge ancora: i due mondi convivono finché serve.

Nel buffer del modulo `bottega-mode` controlla ciò che è scritto, salvato o no: gli errori in
flymake alla loro riga e colonna, ogni `TODO` con il suo contesto e il suo obiettivo dove è
scritto, il tipo della dichiarazione al punto in eldoc.

## I problemi, e come sono stati risolti qui

- **Le posizioni.** Il `read` di Emacs non le dà. `bottega-reader.el` legge bottega come
  `read-syntax`: ogni dato con file, riga, colonna, offset ed estensione. I messaggi sono quelli
  di Racket, posizione compresa (`<string>:5:25: TODO …`).
- **`nil`.** In Emacs è la lista vuota, in bottega il costruttore di `List`. Il lettore lo dà
  come un simbolo a parte, e il backend distingue il simbolo `nil` dalla lista vuota quando stampa.
- **I moduli.** I `require` relativi e quelli di collezione (`bottega/lib/text`) si risolvono come
  in Racket. In più c'è una cache che Racket non aveva (`check.rkt` ricontrolla ogni dipendenza a
  ogni controllo): lo stato che lasciano i moduli richiesti si tiene, per dipendenze e date di
  modifica, e un modulo si controlla in una sua copia. Lo stato è lo stesso che senza cache:
  stessi nomi interni, stessi numeri, stesso codice.
- **La velocità.** La prima versione era quattro volte più lenta di Racket su `limes`. Il 40%
  era garbage collection, dovuta alla tabella debole in cui `eval.rkt` ricorda le riduzioni:
  in Emacs quel ricordo sta in un campo del valore stesso. Con questo il porting è alla pari.
- **La profondità della pila.** Il controllo gira con `max-lisp-eval-depth` alto; nei moduli
  di Scalpello e del libro non si è mai fermato.

## Come sta

- I 22 moduli di bottega (prelude, testo, libro con le soluzioni, `checks.rkt`, gli esempi) si
  controllano; i suggerimenti al passaggio e l'accelerazione dell'aritmetica coincidono.
- I 76 casi `accepts`/`rejects` di `tests/core.rkt` danno lo stesso esito, e così i test dei
  `TODO` e dei nomi fra moduli. L'unica differenza: `(require racket/list)` dice «not found»
  invece di «not a bottega module», perché qui Racket non c'è.
- I 23 moduli di Scalpello (`sdk/`, `mestica/`, `affresco/`, `core/`) compilati dai due backend
  danno gli stessi file, byte per byte.
- `scalpello-harpoon.el` con `bottega-require` e senza file generato compila senza un avviso, e
  i 6 test ERT dell'arpione passano.

Tempi, tutti i 23 moduli di Scalpello:

| | Racket (un processo per modulo) | Emacs 29, bytecode | Emacs 29, nativo |
|---|---|---|---|
| totale | 58,9 s | 26,5 s (un processo) | 17,8 s (un processo) |
| `limes` | 12,5 s | 19,4 s | 12,7 s |
| `decimal` | 3,2 s | 1,8 s | 1,3 s |

I tempi di Racket comprendono circa 1,9 s di avvio per ogni modulo.

```
sh tests/elisp-port/run.sh      # con racket nel PATH, anche il confronto dei due backend
```

## Che cosa resta in Racket

Il nucleo no; resta quello che sta intorno. Ocra (`ocra/main.rkt`) dà i colori a Scalpello, a
tmux e ai siti: è piccolo e si porta in fretta. I siti di bottega e di Scalpello sono in Scribble,
e controllano i moduli mentre si costruiscono: andrebbero rifatti, per esempio con org. Il
libro oggi si legge in DrRacket. I test di `tests/*.rkt` sono rackunit: qui sono rifatti in
`tests/elisp-port/`, ma il flake non li esegue ancora.

Quello che il porting lascia aperto: flymake controlla nel processo di Emacs, interrotto da ogni
tasto (`while-no-input`), quindi un modulo pesante come `limes` si controlla solo quando si
smette di scrivere; un processo a parte, con la sua cache, sarebbe il passo seguente.
