<p align="center"><img src="logo.svg" width="200" alt="Bottega: una sfera in chiaroscuro su un pavimento in prospettiva, a puntini"></p>

# Bottega

Un linguaggio totale con tipi dipendenti, nella forma di Pie (*The Little Typer*), scritto in
Racket. Qui c'è solo il linguaggio: il controllo dei tipi, la libreria di base e un libro per
impararlo.

```racket
#lang bottega
(require bottega/lib/paths)

(claim +-zero (Π ((n Nat)) (≡ (+ n 0) n)))
(define (+-zero n)
  (match n
    (zero     refl)
    ((add1 k) (cong add1 (+-zero k)))))

; i punti non si sommano: /out è un punto, "bin/hello" uno spostamento
(claim dentro (≡ (⊕ /out "bin/hello") /out/bin/hello))
(define dentro auto)
```

## Provarlo

Serve [Nix](https://nixos.org) con i flake.

```
nix develop
raco make book/03-functions.rkt     # un modulo si controlla compilandolo
raco test tests/ ocra/main.rkt      # i test del linguaggio e di Ocra
nix flake check                     # gli stessi, da zero
```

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
- **Letterali letti per tipo**: `8080` è un `Port`, `/out/bin` un percorso, `"10.0.0.0/24"` un
  `Cidr`, se il tipo atteso lo dice.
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

## Il repository

| | |
|---|---|
| `bottega/core/` | il nucleo: kernel, elaborazione, universi, valutazione, stampa |
| `bottega/check.rkt` | il controllo di un modulo, e `#lang bottega` (`language.rkt`) |
| `bottega/lib/` | il prelude e le librerie: testo, percorsi, rete, tempo, versioni |
| `book/` | nove capitoli sui tipi dipendenti, con le soluzioni degli esercizi |
| `tests/` | che cosa il nucleo accetta, che cosa rifiuta e perché |
| `ocra/` | Ocra, il sistema visivo: i colori come dati, e i temi che ne escono |
| `tools/logo.rkt` | il logo, disegnato a puntini |

## I tentativi

Sopra questo linguaggio sono state provate delle applicazioni: una shell, pipeline di build, un
modello di configurazione, programmi interattivi. Non sono qui. Stanno nei rami, come tentativi:
`storico` è l'ultimo stato in cui c'erano tutte. Il flake di questo ramo passa ancora le loro uscite
(`lib.ponteggio`, `lib.banco`, `packages.bottega`) così come le dà `storico`, per chi le prende da qui.

## Il nome

Dalla bottega rinascimentale: il luogo dove il disegno diventa opera.
