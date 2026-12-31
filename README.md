<p align="center"><img src="logo.svg" width="200" alt="Bottega: una sfera in chiaroscuro su un pavimento in prospettiva, a puntini"></p>

# Bottega

Un linguaggio totale con tipi dipendenti, nella forma di Pie (*The Little Typer*), scritto in
Emacs Lisp. Qui c'è solo il linguaggio: il controllo dei tipi, la libreria di base, un libro per
impararlo, e la strada verso Emacs.

Il sito è https://avit-io.github.io/bottega/.

```racket
;;; zero.bottega  -*- mode: bottega -*-
(claim +-zero (Π ((n Nat)) (≡ (+ n 0) n)))
(define (+-zero n)
  (match n
    (zero     refl)
    ((add1 k) (cong add1 (+-zero k)))))

; si decide calcolando: auto lo dimostra
(claim conto (≡ (+ 2 2) 4))
(define conto auto)
```

## Provarlo

Serve Emacs, 29 o più recente.

```
make check M=book/03-functions.bottega  # un modulo si controlla
make test                           # i test del linguaggio
make site                           # il sito, in _build/bottega/index.html
nix flake check                     # i test e il sito, da zero
```

In Emacs basta la cartella `lisp/` nel `load-path`, o
`(package-vc-install '(bottega :url "https://github.com/avit-io/bottega" :lisp-dir "lisp"))`.
Un file `.bottega` si apre in `bottega-mode`: errori e `TODO`, con il contesto e l'obiettivo,
compaiono al loro posto mentre si scrive, e il tipo della dichiarazione sotto il cursore in eldoc.

Con Nix, Emacs viene da nixpkgs alla revisione di `flake.lock`; la CI fa `nix flake
check` su quella, e le sue azioni sono fissate al commit.

## Il linguaggio

- **Scheme con i tipi**: `(claim nome tipo)`, poi `(define (nome x …) corpo)`. Solo tonde.
- **Totale**: ricorsione strutturale, copertura dei casi, positività stretta, universi
  stratificati, cumulativi e polimorfi. Un kernel ricontrolla ogni termine; i controlli dei `data`
  e dei `define` (livelli, positività, pattern, copertura, terminazione) gli stanno intorno e sono
  fidati quanto lui.
- **Si controlla compilando**: un errore ferma la compilazione alla sua riga, e `bottega-mode` lo
  mostra nell'editor mentre si scrive.
- **`TODO`**, come in Pie: un buco nel corpo; il checker stampa il contesto e l'obiettivo.
- **`auto`** prova ciò che si decide calcolando.
- **Si calcola solo quello che serve**: una `define` applicata resta com'è scritta finché non serve
  la sua testa (δ pigra, come in Lean e Coq), e quello che si calcola si ricorda. `(* 1000 n)` non
  diventa mille somme, e un termine piccolo si controlla in fretta anche quando la sua forma
  normale non ci starebbe nel mondo.
- **Ogni modulo ha i suoi nomi**: vede quello che richiede, e una sua definizione nasconde quella
  importata. I nomi del nucleo (`≡`, `refl`, `So`, `if` e gli altri del prelude) non si
  ridefiniscono. Un nome che due moduli richiesti definiscono in modo diverso è ambiguo dove lo si
  usa, e il `require` dice quale si intende, come in Racket: `(prefix-in p: m)`, `(only-in m x …)`,
  `(except-in m x …)`.
- **Un `data` può essere aperto**: `(data T : … #:open)`, e un altro modulo gli aggiunge
  costruttori con `(extend T …)`. Un `match` su un `data` aperto ha sempre il caso `_`. Un
  costruttore aggiunto può nominare tipi definiti dopo `T` che contengono `T`: allora sono una
  definizione sola, e `T` deve stare in posizione strettamente positiva anche nei loro campi (con le
  `define` srotolate). È così che il piano di Scalpello contiene un'applicazione, che contiene piani.
- **Un `data` dice se è una proposizione**: `(data ≤ : (→ Nat Nat Prop) …)`. Oggi `Prop` è `Type`
  con una marca.
- **Due scelte non classiche**, dette nel libro: tutte le prove di `(≡ x x)` sono `refl` (K, capitolo
  6), e i nomi dei tipi sono iniettivi (capitolo 8), il che refuta il terzo escluso detto di tutti
  i tipi insieme.
- **`extern` e `builtin`** stanno solo in `bottega/lib`.

## Verso Emacs

Un modulo si usa da un file Emacs Lisp:

```elisp
(eval-when-compile (require 'bottega))
(bottega-require "modulo.bottega" nome)
```

Quando il file si compila il modulo passa dal kernel: un errore o un `TODO` fermano la
compilazione, alla riga del modulo. Bottega non serve per caricare il file compilato, e un modulo
che non cambia non si ricontrolla (la sua espansione resta in `~/.cache/bottega`). Lo stesso codice,
come file: `emacs --batch -l bottega -f bottega-batch-compile modulo.bottega nome > nome.el`. Poi ogni `define` diventa una `defun` (`nome-x` per quelle del modulo, `nome--x` per
quelle prese dalle librerie). Curry–Howard resta dov'è, nel controllo: si cancellano solo gli
argomenti di tipo e i teoremi, che non calcolano nulla e finiscono, con il loro enunciato, nel
commento in testa al file. Una prova che è un dato resta un valore.

I valori sono quelli di Emacs, così il codice compilato e quello scritto a mano si parlano senza
traduzioni: `Nat` è un intero, `Bool` è `t`/`nil`, `List` è una lista, `Maybe` è `nil` o una lista
di un elemento, un altro costruttore è `(nome argomento …)`. `tests/bottega-test.el` fa calcolare a
Emacs gli stessi fatti che `tests/esempi.bottega` dimostra, e controlla che il codice si compili senza
un avviso.

Che cosa si lascia: gli effetti (un modulo restituisce dati, e il codice di Emacs li esegue), la
modifica dal vivo di una funzione, e le chiamate in coda (Emacs Lisp non le garantisce). Gli extern sono pochi, quelli del testo che servono a chi scrive per Emacs
(`concat`, `show`, `contains?`, `distinct?`, `string-length`, `substring`, `split`), e hanno tutti
la loro traduzione.

Per un prompt che parla bottega c'è `lisp/bottega-line.el`: una riga scritta dopo un modulo è
dichiarazioni, controllate con lui, o un termine, di cui il kernel dà il tipo; `bottega-line-value`
la calcola, e `bottega-show-value` riscrive come termine il valore che torna da Emacs Lisp, dove i
tipi sono cancellati. È ciò che usa il banco di Scalpello.

Chi lo usa è [Scalpello](https://github.com/avit-io/scalpello), un Emacs già configurato che scrive
così i suoi pezzi: comandi, applicazioni, il modello di ciò che gira su un cluster. È lui che ha detto
che cosa serviva qui, e nient'altro.

C'è anche una seconda strada, in prova: ogni dichiarazione si ridice a
[Sigillo](https://github.com/avit-io/sigillo), un nucleo più piccolo, e il codice esce dal termine che
lui ha accettato. Che cosa passa, di che cosa ci si fida e quanto costa è in
[lisp/README.md](lisp/README.md#attraverso-sigillo).

## Il repository

| | |
|---|---|
| `lisp/` | il nucleo (kernel, elaborazione, universi, valutazione, stampa), il controllo di un modulo, il backend Emacs Lisp, `bottega-mode` |
| `bottega/lib/` | il prelude e il testo |
| `book/` | nove capitoli sui tipi dipendenti, con le soluzioni degli esercizi |
| `tests/` | che cosa il nucleo accetta, che cosa rifiuta e perché |
| `doc/` | il sito, una pagina per file Org: i moduli che mostra, e il codice che ne esce, li controllano i test |
| [`avit-io/ocra`](https://github.com/avit-io/ocra) | Ocra, il sistema visivo, ha casa sua: è lui che scrive il sito (`make site`, con `../ocra` accanto o `OCRA=…`) |
| `bench/` | i tempi dei due codici, dalle clausole e dal termine giudicato da Sigillo (`make bench`) |
| `tools/logo.el` | il logo, disegnato a puntini |

## Le skill

Come si scrive un modulo è scritto anche per un agente, in `.agents/skills/bottega`, e i suoi esempi
sono fra le prove. Un altro repository la prende con [Taccuino](https://github.com/avit-io/taccuino):
`from.bottega = bottega.lib.skills.bottega;`. Quelle con cui si lavora qui vengono da
[Sinopia](https://github.com/avit-io/sinopia): `nix run .#skills` le riscrive, `nix flake check` dice se
sono quelle di `flake.lock`. Da dove si comincia lo dice `AGENTS.md`.

## I tentativi

Sopra questo linguaggio sono state provate delle applicazioni: una shell, pipeline di build, un
modello di configurazione, programmi interattivi, ciascuna come un mondo suo. Qui non sono più: il
ramo `storico` è l'ultimo stato in cui c'erano tutte, e il flake passa ancora le loro uscite
(`lib.banco`, `packages.bottega`) così come le dà `storico`, per chi le prende da qui. Non più
`lib.ponteggio`: il nome è di [Ponteggio](https://github.com/avit-io/ponteggio), e l'idea, se torna,
torna lì.
La shell e le pipeline sono rinate in Scalpello, il banco e disegno, come applicazioni di un mondo
solo: un piano, un esecutore, e Emacs sotto.

## Racket

Bottega è nato in Racket, come `#lang bottega`, ed è stato portato in Emacs Lisp forma per forma
quando il suo solo utente è diventato Emacs: i moduli e il libro sono gli stessi, senza la riga
`#lang`, e il codice Emacs Lisp che ne esce è identico byte per byte a quello del backend Racket.
L'implementazione Racket è nella storia del repository.

## Il nome

Dalla bottega rinascimentale: il luogo dove il disegno diventa opera.

## Licenza

Bottega è software libero: lo puoi ridistribuire e modificare secondo la GNU Lesser General Public
License, versione 3 o, a tua scelta, una successiva. È distribuito senza alcuna garanzia. Il testo è
in [COPYING.LESSER](COPYING.LESSER), e in [COPYING](COPYING) c'è quello della GNU General Public
License, a cui la prima si aggiunge.
