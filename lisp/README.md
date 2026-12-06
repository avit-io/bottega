# bottega in Emacs Lisp

Il linguaggio, controllato e compilato da Emacs stesso. È nato in Racket ed è stato portato
modulo per modulo, con gli stessi nomi e lo stesso ordine dei calcoli; finché le due versioni
sono convissute, il codice Emacs Lisp che usciva dai due backend era lo stesso, byte per byte,
su tutti i moduli di bottega e di Scalpello. Poi Racket è uscito: la sua implementazione è nella
storia del repository.

| File | Che cosa fa |
|---|---|
| `bottega-term.el` | i dati del controllo: termini, valori, nodi, posizioni; la stampa alla maniera di `write` |
| `bottega-state.el` | errori con la posizione, globali, builtin, metavariabili |
| `bottega-level.el` | i livelli di universo, come vincoli di differenza |
| `bottega-eval.el` | la valutazione (NbE, δ pigra) e le primitive |
| `bottega-unify.el` | l'unificazione (Miller) e il kernel |
| `bottega-print.el` | la stampa dei termini, per errori e `TODO` |
| `bottega-reader.el` | il lettore, con le posizioni |
| `bottega-surface.el` | dalla sintassi ai nodi |
| `bottega-elab.el` | l'elaborazione (non fidata: il kernel ricontrolla) |
| `bottega-define.el` | `data`, `define`, copertura, terminazione, positività |
| `bottega-check.el` | un modulo, i suoi `require`, i mondi |
| `bottega-elisp.el` | il backend: un modulo controllato, come `defun` |
| `bottega.el` | `bottega-require`, `bottega-load`, `bottega-mode` |
| `bottega-ocra.el` | Ocra: i colori di avit-io (`bottega-ocra.eld`) e i temi che ne escono |

## Un modulo

Un file `.bot`; la prima riga è di solito quella del modo:

```racket
;;; harpoon.bot --- the core of the harpoon  -*- mode: bottega -*-
(require bottega/lib/text)

(claim add (→ String (List String) (List String)))
(define (add f fs)
  (if (contains? f fs) fs (++ fs (:: f nil))))
…
```

Da un file Emacs Lisp:

```elisp
(eval-when-compile (require 'bottega))
(bottega-require "../core/harpoon.bot" scalpello-harpoon-core)
```

`bottega-require` è una macro: quando il file viene compilato (o caricato senza compilarlo) il
kernel controlla il modulo e la forma si espande nelle sue `defun`. I teoremi restano, come
testo, nella proprietà `bottega-theorems` della feature. Una prova rotta ferma la compilazione
alla sua riga del modulo:

```
esempi-use.el:11:2: Error: …/esempi.bot:97:14: wrong: refl: expected (≡ 3 4), found (≡ 3 3)
```

L'espansione è Emacs Lisp puro: un file compilato si carica senza bottega. Un file caricato
senza compilarlo controlla il modulo una volta sola: l'espansione si tiene in
`bottega-cache-directory` (`~/.cache/bottega`), sotto un nome fatto dal contenuto del modulo, dei
suoi `require` e di bottega stesso. Se il `.bot` cambia dopo la compilazione, il caricamento lo
dice. `bottega-collections` dà un nome a una cartella di moduli: con `("scalpello" . DIR)`,
`(require scalpello/affresco/app)` è `DIR/affresco/app.bot`.

Nel buffer del modulo `bottega-mode` controlla ciò che è scritto, salvato o no: gli errori in
flymake alla loro riga e colonna, ogni `TODO` con il suo contesto e il suo obiettivo dove è
scritto, il tipo della dichiarazione al punto in eldoc.

Dalla riga di comando:

```
emacs --batch -L lisp -l bottega -f bottega-batch-check MODULO.bot…
emacs --batch -L lisp -l bottega -f bottega-batch-compile MODULO.bot FEATURE > FEATURE.el
emacs --batch -L lisp -l bottega-ocra -f bottega-ocra-batch css      # o tmux, nvim, …
```

## Che cosa Racket dava, e come è rifatto qui

- **Le posizioni.** Il `read` di Emacs non le dà. `bottega-reader.el` legge bottega come
  `read-syntax`: ogni dato con file, riga, colonna, offset ed estensione. I messaggi sono quelli
  di sempre, posizione compresa (`<string>:5:25: TODO …`).
- **`nil`.** In Emacs è la lista vuota, in bottega il costruttore di `List`. Il lettore lo dà
  come un simbolo a parte, e il backend distingue il simbolo `nil` dalla lista vuota quando stampa.
- **I moduli.** I `require` relativi e quelli di collezione (`bottega/lib/text`) si risolvono come
  in Racket. In più c'è una cache: lo stato che lasciano i moduli richiesti si tiene, per
  dipendenze e date di modifica, e un modulo si controlla in una sua copia. Lo stato è lo stesso
  che senza cache: stessi nomi interni, stessi numeri, stesso codice.
- **La velocità.** La prima versione era quattro volte più lenta di Racket su `limes`. Il 40%
  era garbage collection, dovuta alla tabella debole in cui si ricordavano le riduzioni: qui quel
  ricordo sta in un campo del valore stesso. Con questo il porting è alla pari.
- **La profondità della pila.** Il controllo gira con `max-lisp-eval-depth` alto; nei moduli
  di Scalpello e del libro non si è mai fermato.
- **Ocra e i loghi.** Le uscite di Ocra (css, tailwind, nvim, wezterm, ghostty, tmux, osc, claude)
  e i due loghi a puntini sono quelli di Racket, byte per byte: i loghi usano lo stesso generatore
  (MRG32k3a), partito dallo stato in cui lo lasciava `random-seed`.

Tempi, i 23 moduli di Scalpello, quando c'erano tutti e due:

| | Racket (un processo per modulo) | Emacs 29, bytecode | Emacs 29, nativo |
|---|---|---|---|
| totale | 58,9 s | 26,5 s (un processo) | 17,8 s (un processo) |
| `limes` | 12,5 s | 19,4 s | 12,7 s |
| `decimal` | 3,2 s | 1,8 s | 1,3 s |

I tempi di Racket comprendono circa 1,9 s di avvio per ogni modulo.

## Che cosa resta aperto

flymake controlla nel processo di Emacs, interrotto da ogni tasto (`while-no-input`), quindi un
modulo pesante come `limes` si controlla solo quando si smette di scrivere; un processo a parte,
con la sua cache, sarebbe il passo seguente. I siti di bottega e di Scalpello restano in
Scribble: Racket costruisce le pagine, Emacs controlla i moduli che mostrano.
