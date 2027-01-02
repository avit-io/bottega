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
| `bottega-sigillo.el` | un modulo controllato, ridetto a Sigillo: `data` come `seal`, `match` come eliminatori |
| `bottega-sigillo-level.el` | un nome di Bottega ai livelli a cui è usato, perché Sigillo ha solo numerali |
| `bottega-sigillo-elisp.el` | il codice dal termine che Sigillo ha accettato, invece che dalle clausole |
| `bottega.el` | `bottega-require`, `bottega-load`, `bottega-mode` |

## Un modulo

Un file `.bottega`; la prima riga è di solito quella del modo:

```racket
;;; harpoon.bottega --- the core of the harpoon  -*- mode: bottega -*-
(require bottega/lib/text)

(claim add (→ String (List String) (List String)))
(define (add f fs)
  (if (contains? f fs) fs (++ fs (:: f nil))))
…
```

Da un file Emacs Lisp:

```elisp
(eval-when-compile (require 'bottega))
(bottega-require "../core/harpoon.bottega" scalpello-harpoon-core)
```

`bottega-require` è una macro: quando il file viene compilato (o caricato senza compilarlo) il
kernel controlla il modulo e la forma si espande nelle sue `defun`. I teoremi restano, come
testo, nella proprietà `bottega-theorems` della feature. Una prova rotta ferma la compilazione
alla sua riga del modulo:

```
esempi-use.el:14:2: Error: …/esempi.bottega:97:14: wrong: refl: expected (≡ 3 4), found (≡ 3 3)
```

L'espansione è Emacs Lisp puro: un file compilato si carica senza bottega. Un file caricato
senza compilarlo controlla il modulo una volta sola: l'espansione si tiene in
`bottega-cache-directory` (`~/.cache/bottega`), sotto un nome fatto dal contenuto del modulo, dei
suoi `require` e di bottega stesso. Se il `.bottega` cambia dopo la compilazione, il caricamento lo
dice. `bottega-collections` dà un nome a una cartella di moduli: con `("scalpello" . DIR)`,
`(require scalpello/affresco/app)` è `DIR/affresco/app.bottega`.

Nel buffer del modulo `bottega-mode` controlla ciò che è scritto, salvato o no: gli errori in
flymake alla loro riga e colonna, ogni `TODO` con il suo contesto e il suo obiettivo dove è
scritto, il tipo della dichiarazione al punto in eldoc.

Dalla riga di comando:

```
emacs --batch -L lisp -l bottega -f bottega-batch-check MODULO.bottega…
emacs --batch -L lisp -l bottega -f bottega-batch-compile MODULO.bottega FEATURE > FEATURE.el
```

## Attraverso Sigillo

[Sigillo](https://github.com/avit-io/sigillo) è un nucleo piccolo, senza pattern matching, senza
ricorsione e senza K. Questa strada è una prova, accanto a quella di sempre: `bottega-require` non la
usa, e senza Sigillo tutto il resto funziona come prima.

```
Bottega ──ridice──▶ Sigillo ──accetta──▶ Emacs Lisp
```

Il codice di una `define` giudicata esce dal termine che Sigillo ha accettato: un errore di Bottega
nella copertura o nella terminazione non ci arriva senza passare da lui. Una riga `same` per ogni caso
la lega alle sue clausole. Quelle che non si sanno ancora tradurre tengono il codice di sempre, e
`make judge` dice quali sono e perché.

```
make sigillo SIGILLO=../sigillo                       # i test
make judge SIGILLO=../sigillo M=book/04-recursion.bottega   # che cosa ne dice
make bench SIGILLO=../sigillo                         # i tempi
```

**Di che cosa ci si fida ancora**: di come si traduce un enunciato (un test ne confronta alcuni con
quelli scritti a mano), del generatore, di ciò che sta al posto di una prova, che non gira, e dei conti
di Emacs. Numeri e testi sono letterali anche in Sigillo, perché con i costruttori costerebbero secondi.
Che `+` sia la somma non glielo dice Bottega: lo controlla lui, sulle sue equazioni, prima di lasciarla
calcolare a Emacs. Delle operazioni sui testi invece ci si fida, e sono quelle di `text.bottega`.

**Che cosa passa**: tutto il prelude, 61 nomi, `bottega/lib/text`, i 93 di `tests/checks.bottega`, e 209
delle 212 definizioni proprie del libro e di `tests/esempi.bottega`. Nessuna di queste è rifiutata. Le
altre tre sono `unicità`, che chiede K e non passerà mai, `pari?` e `solo-i-pari`, che ci si appoggia.

Un `match` su un tipo a un certo indice, come `testa` su `(Vec A (add1 n))`, non risolve equazioni: il
motivo guarda l'indice, e dove non è un successore non chiede niente. Così `vnil` si chiude da sé, e per
`0 ≠ 1` non serve una prova che zero non sia un successore.

**Che cosa non ha ancora una traduzione**, e tiene il codice delle sue clausole:

- un `match` a un indice calcolato, come `(+ m n)`, o con la stessa variabile due volte;
- la ricorsione che scende di due costruttori alla volta;
- i `data` aperti.

**Che cosa è rifiutato**: un `data` che nei suoi costruttori sta dentro un altro, come un albero con una
`List` di alberi. Sigillo non ammette ancora questi tipi annidati.

**I livelli di universo**: in Sigillo sono solo numerali, in Bottega un nome vale a ogni livello. Ogni
nome si dice una volta per ciascun livello a cui è usato, e ognuna è giudicata: `List` e, in una lista di
tipi, `List{1.1}`. I livelli sono quelli che il nucleo di Bottega ha trovato, al minimo. Se fossero
sbagliati Sigillo rifiuterebbe, quindi non c'è altro di cui fidarsi. Un `data` con un indice in un
universo più alto del suo sale a quell'universo, perché Sigillo lo vuole lì: `≡` tra due tipi sta in
`(Type 1)`, mentre Bottega lo lascia in `Type`.

**Che cosa è lento**: un indice numerico grande in un `match`, perché il motivo ne guarda ogni
successore. `150 ≠ 100` costa tre secondi, e oltre 200 non si traduce.

**I tempi**, Emacs 29, bytecode (`make bench`):

| | Bottega | Sigillo, in più |
|---|---|---|
| controllare il prelude | 27 ms | 53 ms |
| `book/09-proofs-as-programs` | 36 ms | 70 ms |
| `tests/esempi` | 42 ms | 77 ms |

| Eseguire, ms | dalle clausole | dal termine | rapporto |
|---|---|---|---|
| `sum`, 400 numeri | 0,0223 | 0,0210 | 0,94 |
| `rev-onto`, con accumulatore | 0,0188 | 0,0137 | 0,73 |
| `sorted`, per inserzione | 3,10 | 3,01 | 0,97 |
| `weight`, un albero di 1023 nodi | 0,149 | 0,129 | 0,87 |
| `mapped`, `map` e `filter` | 0,0716 | 0,0732 | 1,02 |
| `joined`, `concat-map` su liste corte | 0,0764 | 0,197 | 2,58 |

`joined` è più lento perché ogni `++` crea il suo ciclo, e qui sono 400, di due elementi l'uno. Una
chiamata in coda invece è un ciclo vero: `rev-onto` passa 100.000 elementi, dove il codice delle
clausole si ferma a circa 1.600. Senza l'aritmetica di Emacs (`bottega-sigillo-accelerate` a `nil`) i
numeri sono unari anche quando girano, e `sum` è 300 volte più lenta.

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
- **Ocra e i loghi.** Le uscite di Ocra (css, tailwind, nvim, wezterm, ghostty, tmux, osc, claude; oggi in avit-io/ocra)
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
con la sua cache, sarebbe il passo seguente. Il sito di Scalpello resta in Scribble: Racket
costruisce le pagine, Emacs controlla i moduli che mostrano.
