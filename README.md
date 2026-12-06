<p align="center"><img src="logo.svg" width="200" alt="Bottega: una sfera in chiaroscuro su un pavimento in prospettiva, a puntini"></p>

# Bottega

Un linguaggio totale con tipi dipendenti, nella forma di Pie (*The Little Typer*), scritto in
Racket. Qui c'è solo il linguaggio: il controllo dei tipi, la libreria di base, un libro per
impararlo, e una strada verso Emacs.

Il sito è https://avit-io.github.io/bottega/.

```racket
#lang bottega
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

Serve [Nix](https://nixos.org) con i flake.

```
nix develop
raco make book/03-functions.rkt     # un modulo si controlla compilandolo
raco test tests/ ocra/main.rkt      # i test del linguaggio e di Ocra
nix flake check                     # gli stessi, da zero, e il sito
nix build .#site                    # il sito, in result/index.html
```

Racket, Emacs e il resto vengono da nixpkgs alla revisione di `flake.lock`; la CI fa `nix flake
check` su quella, e le sue azioni sono fissate al commit.

## Il linguaggio

- **Scheme con i tipi**: `(claim nome tipo)`, poi `(define (nome x …) corpo)`. Solo tonde.
- **Totale**: ricorsione strutturale, copertura dei casi, positività stretta, universi
  stratificati, cumulativi e polimorfi. Un kernel ricontrolla ogni termine; i controlli dei `data`
  e dei `define` (livelli, positività, copertura, terminazione) gli stanno intorno e sono fidati
  quanto lui.
- **Si controlla compilando**: un errore ferma `raco make` alla sua riga, e DrRacket o
  racket-langserver lo mostrano nell'editor, con il tipo di ogni dichiarazione al passaggio del
  mouse.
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
  costruttori con `(extend T …)`. Un `match` su un `data` aperto ha sempre il caso `_`.
- **Un `data` dice se è una proposizione**: `(data ≤ : (→ Nat Nat Prop) …)`. Oggi `Prop` è `Type`
  con una marca.
- **`extern` e `builtin`** stanno solo in `bottega/lib`.

## Verso Emacs

Un modulo controllato si può compilare in Emacs Lisp:

```
racket -l bottega/elisp -- modulo.rkt nome > nome.el
```

Il modulo passa prima dal kernel, lo stesso di `raco make`: un errore o un `TODO` fermano la
compilazione. Poi ogni `define` diventa una `defun` (`nome-x` per quelle del modulo, `nome--x` per
quelle prese dalle librerie). Curry–Howard resta dov'è, nel controllo: si cancellano solo gli
argomenti di tipo e i teoremi, che non calcolano nulla e finiscono, con il loro enunciato, nel
commento in testa al file. Una prova che è un dato resta un valore.

I valori sono quelli di Emacs, così il codice compilato e quello scritto a mano si parlano senza
traduzioni: `Nat` è un intero, `Bool` è `t`/`nil`, `List` è una lista, `Maybe` è `nil` o una lista
di un elemento, un altro costruttore è `(nome argomento …)`. `tests/elisp.rkt` fa calcolare a Emacs
gli stessi fatti che `tests/elisp/esempi.rkt` dimostra, e controlla che il codice si compili senza
un avviso.

Che cosa si lascia: gli effetti (un modulo restituisce dati, e il codice di Emacs li esegue), la
modifica dal vivo di una funzione, e le chiamate in coda (Emacs Lisp non le garantisce). Gli extern sono pochi, quelli del testo che servono a chi scrive per Emacs
(`concat`, `show`, `contains?`, `distinct?`, `string-length`, `substring`, `split`), e hanno tutti
la loro traduzione.

Chi lo usa è [Scalpello](https://github.com/avit-io/scalpello), un Emacs già configurato che scrive
così i suoi pezzi: comandi, applicazioni, il modello di ciò che gira su un cluster. È lui che ha detto
che cosa serviva qui, e nient'altro.

## Il repository

| | |
|---|---|
| `bottega/core/` | il nucleo: kernel, elaborazione, universi, valutazione, stampa |
| `bottega/check.rkt` | il controllo di un modulo, e `#lang bottega` (`language.rkt`) |
| `bottega/elisp.rkt` | il backend Emacs Lisp: un modulo controllato, compilato |
| `bottega/lib/` | il prelude e il testo |
| `book/` | nove capitoli sui tipi dipendenti, con le soluzioni degli esercizi |
| `tests/` | che cosa il nucleo accetta, che cosa rifiuta e perché |
| `doc/` | il sito, in Scribble: ogni modulo che mostra è controllato mentre si costruisce |
| `ocra/` | Ocra, il sistema visivo: i colori come dati, e i temi che ne escono |
| `tools/logo.rkt` | il logo, disegnato a puntini |

## I tentativi

Sopra questo linguaggio sono state provate delle applicazioni: una shell, pipeline di build, un
modello di configurazione, programmi interattivi. Non sono qui. Stanno nei rami, come tentativi:
`storico` è l'ultimo stato in cui c'erano tutte. Il flake di questo ramo passa ancora le loro uscite
(`lib.ponteggio`, `lib.banco`, `packages.bottega`) così come le dà `storico`, per chi le prende da qui.

## Il nome

Dalla bottega rinascimentale: il luogo dove il disegno diventa opera.
