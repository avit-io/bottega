<p align="center"><img src="logo.svg" width="200" alt="Bottega: una sfera in chiaroscuro su un pavimento in prospettiva, a puntini"></p>

# Bottega

Un linguaggio, molti mondi. Bottega è un linguaggio totale con tipi dipendenti, scritto in
Racket. Un programma calcola un **piano**, che è un dato: il type checker ne prova le proprietà
prima che parta qualcosa, e un `apply` solo lo esegue, chiedendo ogni passo al mondo a cui
appartiene. I principi stanno in [`PRINCIPLES.md`](PRINCIPLES.md).

- [Provalo](#provalo): il prompt, un teorema su un piano, una macchina come termine
- [L'idea](#lidea): un linguaggio, un piano, i mondi
- [Il linguaggio](#il-linguaggio)
- I mondi: [banco](#banco-una-shell-in-cui-la-riga-è-un-termine), [disegno](#disegno-la-pipeline-su-dagger),
  [prospettiva](#prospettiva-un-modello-molti-ambienti), [affresco](#affresco-un-programma-e-le-sue-prove),
  [ponteggio](#ponteggio-il-luogo-di-una-issue), [BottegaOS](#bottegaos-il-sistema-come-termine)
- [Comandi](#comandi) e [il repository](#il-repository)

## Provalo

Serve [Nix](https://nixos.org) con i flake. Niente da installare.

### 1. Il prompt

```
nix run github:avit-io/bottega#banco
```

Banco è una shell in cui una riga è un termine di bottega. Si controlla prima di partire:

```racket
❯ (history 1)                                         ; una domanda: risponde con termini
(list (commit #:id "fa3c12e" #:subject "BottegaOS: the whole round in a VM, by hand")) : (List Commit)
❯ (want repo (list (staged "README.md") (committed "docs: il prompt")))   ; uno stato voluto
❯ ,type (git "status")                                ; un programma è una descrizione: non parte
Proc
❯ (run (into (git "log" "--oneline") (grep "VM")))    ; uscire dal modello, detto: un atto
fa3c12e BottegaOS: the whole round in a VM, by hand
❯ (git 3)                                             ; un errore di tipo: non parte niente
✗ 3: expected Argv (or String, Abs, (List String)), found Nat
```

### 2. Un teorema su un piano

Un piano è un dato, quindi su di esso si prova. Questo è `release.banco`:

```racket
(claim release (Cmd Out))
(define release
  (then (run (exec "go" (list "test" "./...")))
        (run (exec "kubectl" (list "apply" "-f" "k8s/")))))

; il test viene prima del deploy: lo prova il checker, e non parte né go né kubectl
(claim tested-first (Precedes (program? "go" "test") (program? "kubectl" "apply") release))
(define tested-first auto)
```

`banco release.banco` lo controlla. Con i due passi scambiati lo script è rifiutato alla riga
della prova:

```
✗ release.banco:8:21: tested-first: auto: the proposition reduces to ⊥, not to true
```

Che cosa si può dire di un piano, e che cosa ancora no, sta in [`banco/THEOREMS.md`](banco/THEOREMS.md).

### 3. Una macchina come termine

[`bottegaos/machine.rkt`](bottegaos/machine.rkt) dichiara due servizi utente, con la prova che
nomi e porte sono distinti. Al prompt di banco, la riflessione dice quali non girano:

```racket
❯ (require bottegaos/lib/reflect bottegaos/machine)
✓ bottegaos/lib/reflect
❯ (reflect the-machine)
(list (service #:name "eco"
               #:exec "/run/current-system/sw/bin/sleep infinity"
               #:port 8080)
      (service #:name "api"
               #:exec "/run/current-system/sw/bin/sleep infinity"
               #:port 8081)) : (List Service)
```

Due servizi sulla stessa porta non sono una macchina: `no proof of (port≠ 8080 8080)`.
Il resto del giro è in [BottegaOS](#bottegaos-il-sistema-come-termine).

## L'idea

Il linguaggio è uno, `#lang bottega`; un mondo è una libreria. Porta le sue **descrizioni** (un
container, un processo, un luogo), le sue righe nella tabella delle primitive (`Req`, aperta in
`bottega/lib/plan.rkt`: ogni mondo la estende dove vive) e un gestore che le soddisfa. Il
controllo (`then`, `branch`, `bind`, `or-else`, `attempt`) è quello del piano comune, per
tutti. Così i mondi si compongono in uno stesso piano, e una teoria su un piano, come «il test
viene prima del deploy», guarda dentro tutti i mondi. Chi esegue un programma lo dice il tipo di
`main` (`bottega/run.rkt`): un piano (`Cmd`) va all'`apply` comune, un `Program` ad affresco, un
valore a prospettiva.

| mondo | che cosa descrive | che cosa chiede al mondo | chi risponde | stato |
|---|---|---|---|---|
| `bottega` | la logica: Π, Σ, ≡, `data`, `record`, match dipendente, `auto`; il piano comune | — | — | fatto |
| `banco` | i processi: `exec`, `into` | `process`, `chdir`, `environment`, `matches` | il sistema operativo | la shell, al prompt o come script |
| `disegno` | la pipeline, come `Container` e `Directory` | `effect` (export, publish, un comando), `observation` (un sì o un no) | Dagger (1.0 beta.28) | piano e run, AWS, git, ArgoCD |
| `prospettiva` | un modello, molti ambienti come proiezioni; i teoremi sono le invarianti | — (puro) | Nix (flake, derivazioni) | values.yaml per ambiente |
| `affresco` | l'architettura di Elm, totale, lato server; le prove sono i test | `page` | un runtime Racket (HTTP) | vista, diff, eventi e timer |
| `ponteggio` | il luogo di una issue, un valore `Place` | `place` | bwrap e tmux | funziona; in revisione ([`IDEA.md`](IDEA.md)) |
| `bottegaos` | la macchina, un valore `Machine` | — (i processi di banco) | NixOS e systemd | un pezzo: i servizi utente |

Un modulo richiede le librerie che usa; al prompt di banco, e negli script di banco, i
vocabolari di banco, disegno, ponteggio e affresco sono già in scope.

## Il linguaggio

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

- **Scheme con i tipi**, nella forma di Pie (*The Little Typer*): `(claim nome tipo)`, poi
  `(define (nome x …) corpo)`. Solo tonde.
- **Totale**: ricorsione strutturale, copertura dei casi, positività stretta, universi stratificati,
  cumulativi e polimorfi: `(∀ ((A Type)) …)` vale a ogni livello, e `List (Cmd A)` è una lista di passi.
  Un kernel ricontrolla ogni termine; i controlli dei `data` e dei `define` (livelli, positività,
  copertura, terminazione) gli stanno intorno e sono fidati quanto lui.
- **Si controlla compilando**: un errore ferma `raco make` alla sua riga, e DrRacket o
  racket-langserver lo mostrano nell'editor, con il tipo di ogni dichiarazione al passaggio del mouse.
- **`TODO`**, come in Pie: un buco nel corpo; il checker stampa il contesto e l'obiettivo.
- **Librerie curate**: `extern` e `builtin` stanno solo nella cartella `lib` di un mondo
  (`bottega/lib`, `disegno/lib`, `banco/lib`…); un programma le richiede con `require`.
- **Ogni modulo ha i suoi nomi**: vede quello che richiede, e una sua definizione nasconde quella
  importata (`account` può essere la tua funzione anche se `aws` ha il costruttore `account`). I nomi
  del nucleo no: `≡`, `refl`, `So`, `if` e gli altri del prelude non si ridefiniscono. Un
  nome che due moduli richiesti definiscono in modo diverso è ambiguo dove lo si usa, e il
  `require` dice quale si intende, come in Racket: `(prefix-in os: bottegaos/lib)`,
  `(only-in m x …)`, `(except-in m x …)`.
- **Un `data` può essere aperto**: `(data Req : … #:open)`, e un altro modulo gli aggiunge
  costruttori con `(extend Req …)`. Un `match` su un `data` aperto ha sempre il caso `_`.
- **Un `data` dice se è una proposizione**: `(data ≤ : (→ Nat Nat Prop) …)`. Oggi `Prop` è `Type`
  con una marca: i suoi valori sono prove, quindi una proiezione verso JSON o YAML li lascia fuori.
  Lo sono anche `≡`, `⊤`, `⊥`, una coppia di proposizioni e una funzione che ne restituisce una.

Per imparare il linguaggio c'è il libro in `book/`, nove capitoli sui tipi dipendenti, con le
soluzioni degli esercizi.

## I mondi

### Banco: una shell in cui la riga è un termine

```
nix run .#banco                                  # il prompt; la sessione Dagger si apre al primo passo che la chiede
```

Una riga è un termine di bottega, letto così com'è scritto: il prompt non lo riscrive. Si controlla
prima di partire e si calcola in un piano; `,plan` lo mostra senza eseguirlo, `,type` ne dà il
tipo, e invio lo esegue. Un programma è una descrizione, `(exec "git" (list "status"))`, e un
passo lo esegue: `(run (exec "git" (list "status")))`. Un programma si dichiara una volta, nell'init,
come funzione di quanti argomenti gli si danno: `(claim git Command)` e `(define git (command
"git"))`; al volo, `(command "git" "status")`. L'arità la calcola un tipo della prelude, `(Fn n
String R)`, e gli argomenti scelgono `n`. `(git "status")` è una descrizione, quindi si compone:
`(into (git "log") (grep "fix"))` è una pipe, `(write-to "f" (ls))` un file. Una riga che è una
descrizione la mostra, non la esegue: eseguirla si dice, `(run (git "status"))`, ed è il gesto con
cui si esce dal modello (`PRINCIPLES.md` M6). Al prompt si chiede e si vuole: `changes`,
`(entries ".")`, `(want files (list (dir "note")))` (`banco/lib/git.rkt`, `banco/lib/files.rkt`); ciò
con cui è fatto un piano (`then`, `bind`, `for-each`) lo vede chi scrive un mondo, in una cartella
`lib`; uno script è un file di domande, stati voluti e definizioni, senza `run`. `(setenv "K" "v")` e `(cd "dir")` sono
passi; `(getenv "K")` e `(glob "*.go")` chiedono al mondo, e la risposta arriva con `bind`:
`(bind (glob "*.go") (λ (fs) (wc "-l" fs)))`: un argomento è un pezzo di argv, una parola, un
percorso (`/tmp`) o le parole di una lista (`bottega/lib/argv.rkt`). `for-each` fa un passo per
elemento di una lista, `each` ne raccoglie le risposte; `lines` e `trim` tagliano il testo.

Quale eseguibile è un nome lo dice il mondo quando il passo parte: dentro un luogo di ponteggio
prima gli strumenti della issue, poi quelli della casa (`bottega.lib.banco { home = [ pkgs.git ]; }`),
poi il `PATH`. Anche un percorso relativo, come `(host "src")`, è dalla directory in cui il passo
gira. Il vocabolario personale si dichiara: `init = ./init.banco` è un file di
definizioni, letto prima della prima riga. Tab propone i nomi che hanno il tipo chiesto dove sta il
cursore (il `TODO` del checker), e dentro una stringa i percorsi; la riga è colorata per ruolo
(operatore, tipo, valore). Si esce con `,quit` o
Ctrl-D. I vocabolari degli altri mondi sono già lì, senza `require`:

```racket
banco> (begin (overlay "out" (with-file (host "src") /LEGGIMI "ciao\n"))         ; un export, su Dagger
              (run (exec "cat" (list "out/LEGGIMI"))))                           ; un processo, che lo legge
✓ exported /home/…/out  0.0s
ciao
banco> (when (exists? (host "src") /go.mod) (run (exec "echo" (list "Go"))))      ; Dagger decide, un processo esegue
banco> (succeeds? (overlay "out" (host "/non/esiste")))
false : Bool
banco> (enter "issues/42")                                                       ; il luogo di una issue (ponteggio)
```

La sessione si salva come script, che si riesegue con `banco file`: ogni riga si ricontrolla
prima che parta la prima. Uno script è lo stesso: `banco f`, o `#!/usr/bin/env banco` in testa,
con l'avvio della shell e i suoi vocabolari. Un file `#lang bottega` invece nomina ciò che usa con
i `require`.

### Disegno: la pipeline, su Dagger

Una pipeline è un valore: un `Container`, una `Directory`. Il piano si legge prima di eseguirlo,
e i teoremi parlano di ciò che fa: le porte esposte sono distinte, i montaggi non si
sovrappongono, il test viene prima della pubblicazione. Le ricette stanno in `cookbook/`: dicono
che cosa si vuole e di che cosa ha bisogno (`disegno/lib/release`), e l'ordine viene dai bisogni.

```
racket cookbook/02-go-build.rkt plan                          # il piano, in GraphQL
dagger api with-session racket cookbook/02-go-build.rkt run   # l'opera, su Dagger
```

**Dietro un proxy TLS.** Dietro un proxy che ispeziona il TLS il motore Dagger avviato dalla CLI
non riesce a scaricare le immagini. `nix develop` avvia allora un motore suo,
`bottega-engine-v<versione>`, con il bundle CA dell'host montato: il motore installa le CA e le
passa ai container che esegue. Il bundle si sceglie con `BOTTEGA_HOST_CA` (un percorso, o `none`);
di default è quello di sistema.

### Prospettiva: un modello, molti ambienti

Un repository di modelli parte dal template, e Nix costruisce le proiezioni senza IFD:

```
nix flake init -t github:avit-io/bottega#prospettiva
nix build          # result/<ambiente>/values.yaml
nix flake check    # i tipi e i teoremi del modello
```

Nel `flake.nix` è una riga: `bottega.lib.prospettiva { src = ./.; model = "service.rkt"; }`.

Il YAML viene dalla forma normale, in un modo solo: un record è una mappa con i nomi dei campi,
un'enumerazione il nome del costruttore, un altro costruttore la mappa dei suoi argomenti, un
letterale raffinato (`Port`, `Region`, `Arn`) il suo testo, le prove spariscono. Un campo
`(Maybe T)` che vale `nothing` è una chiave che non c'è.

### Affresco: un programma, e le sue prove

Un programma affresco è l'architettura di Elm: lo stato iniziale, `update` che a un messaggio
fa corrispondere il nuovo stato, `view` che dallo stato fa la pagina. Il runtime tiene lo stato
sul server, e al browser manda solo le differenze tra una pagina e la successiva. I test si
scrivono prima, ma sono prove: «dec annulla inc», «la vista offre tre bottoni, in quest'ordine,
in ogni stato», «scrivere nel campo rinomina». Se il programma le rompe non compila, e l'errore
dice quale:

```
counter.rkt:74:26: three-buttons: refl: expected (≡ (:: inc (:: reset (:: inc nil))) (:: dec …
```

Un programma dice anche a che cosa è iscritto, in ogni stato: `subs`, che oggi conosce solo il
tempo (`every`). Il cronometro (`cookbook/affresco/timer.rkt`) è iscritto a un tick al secondo solo
mentre corre, e lo prova: «fermo, il tempo non lo raggiunge». Il runtime accende e spegne i timer
quando le iscrizioni cambiano; clic e tick arrivano al browser su un solo stream, nell'ordine del
server. `update` restituisce un piano comune: il runtime lo esegue con lo stesso `apply` di banco
e disegno, e la sua risposta è il nuovo stato; un `update` puro si scrive come sempre e si porta
nel piano con `pure`. Un programma dice anche quando ha finito, con `result`, e allora si apre
come passo di un piano: `(bind (open pick) (λ (s) (command "echo" "scelto:" s)))` serve la
pagina su una porta libera, e la scelta fatta lì arriva al piano come dato
(`cookbook/affresco/pick.rkt`).

La pagina è in Ocra, il sistema visivo di affresco: ocra e nero di vite, in due temi. I token
stanno in `ocra/`, che genera anche il tema Tailwind (`racket ocra/main.rkt
tailwind`). La sua regola, «ciò che si applica è tondo, ciò che si valuta è squadrato», è una prova:
`ocra-shapes` controlla che un nodo abbia la classe `btn` se e solo se ha un click, e un bottone
squadrato non compila (`rounded-iff-applies: refl: expected`).

```
nix flake init -t github:avit-io/bottega#affresco
nix build           # le prove
nix run . -- 8080   # il programma
```

### Ponteggio: il luogo di una issue

Un luogo è un valore, `Place`: gli strumenti, i servizi e i segreti che una issue dichiara, e i
repo da cui li prende. Un repo scrive il suo in `ponteggio.rkt`, e il suo devShell ne è la
proiezione: `bottega.lib.ponteggio { file = ./ponteggio.rkt; }`. Dal prompt di banco,
`(enter "issues/42")` compone la issue ed entra, in un namespace di bwrap.

Funziona, ma è in revisione: i difetti verificati sono scritti in
[`ponteggio/ARCHITECTURE.md`](ponteggio/ARCHITECTURE.md) §8a, e l'idea da cui ripartire, il lavoro
come intento con una definizione di finito, in [`IDEA.md`](IDEA.md).

### BottegaOS: il sistema come termine

L'idea è un sistema operativo omoiconico: la macchina è un termine di bottega, banco è il suo
REPL, NixOS sta sotto. È provata su un pezzo solo, i servizi utente; il disegno e ciò che manca
stanno in [`bottegaos/ARCHITECTURE.md`](bottegaos/ARCHITECTURE.md).

| pezzo | dove | che cosa fa |
|---|---|---|
| il termine | `bottegaos/lib.rkt`, `machine.rkt` | una `Machine` è i suoi servizi, con le prove che nomi e porte sono distinti |
| la proiezione | `project.rkt` → `machine.json` → `module.nix` | i servizi diventano `systemd.user.services`, ciascuno con la sua `PORT`; il file è versionato, e un test prova che è aggiornato |
| la riflessione | `lib/reflect.rkt` | `(reflect the-machine)` al prompt: i servizi dichiarati che non girano, letti da systemd come termini |
| la sessione | `session.nix` | il terminale e tmux aprono banco; la shell di login resta POSIX |

```
racket bottegaos/project.rkt      # dopo un cambio a machine.rkt: riscrive machine.json
nix build .#checks.x86_64-linux.machine   # il modulo in un sistema NixOS: ogni unità ha la sua PORT
nix build .#vm -L                 # il giro intero in una VM; minuti senza KVM, per questo non è nel check
```

In una configurazione NixOS: `imports = [ bottega.nixosModules.machine bottega.nixosModules.session ];`.

Che cosa non fa ancora: confronta i nomi dei servizi, non le porte su cui ascoltano; dice che
cosa manca, non che cosa gira in più; la macchina di prova sono due `sleep`.

## Comandi

```
nix develop                      # Racket, con il repo come collection bottega
raco make book/03-functions.rkt  # controlla un modulo
raco test tests/                 # i test e i teoremi delle librerie
nix flake check                  # i teoremi, i test, gli esempi, la macchina proiettata

nix run .#banco                                    # il prompt
nix run .#banco -- cookbook/banco/02-pipe.banco    # uno script: tutto controllato, poi eseguito

racket cookbook/02-go-build.rkt plan                          # disegno: il piano, in GraphQL
dagger api with-session racket cookbook/02-go-build.rkt run   # l'opera, su Dagger

racket cookbook/prospettiva/service.rkt plan staging    # prospettiva: una proiezione, in YAML
nix build .#example                                # tutte, come derivazione

racket cookbook/affresco/counter.rkt run 8080      # affresco: un programma, su localhost:8080
racket cookbook/affresco/timer.rkt run 8080        # un programma iscritto al tempo
nix run .#counter -- 8080                          # lo stesso, costruito da Nix

nix build .#vm -L                                  # BottegaOS: il giro intero in una VM
```

## Il repository

```
bottega/core/   il nucleo: superficie, elaborazione, kernel, definizioni
bottega/lib/    la libreria standard: prelude, text, affine, paths, time, net, aws; plan, il piano comune
bottega/apply   l'apply comune: il controllo del piano, e un gestore per ogni riga della tabella
bottega/run     chi esegue main, dal suo tipo
banco/          la shell e il mondo dei processi; banco/lib: proc, cmd, posix
disegno/        il mondo di Dagger: GraphQL, gestore, sessione, generatore; disegno/lib: dagger, files, delivery, git, argocd, aws
prospettiva/    il mondo dei modelli: proiezioni e YAML
affresco/       il mondo dei programmi: runtime, diff, server; affresco/lib Html, Sub e Program
ponteggio/      i luoghi delle issue (ponteggio.rkt, un Place); ponteggio/world il gestore di (place dir)
bottegaos/      la macchina come termine: lib, machine, project, reflect; module.nix e session.nix
flussi/         i flussi di lavoro: solo il disegno, da rileggere con IDEA.md
ocra/           il sistema visivo: i token, il tema
book/           il libro          cookbook/  le ricette; banco/ gli script, prospettiva/ e affresco/ gli esempi e i template
tests/          i test e i golden  tools/     il logo
PRINCIPLES.md   i principi        IDEA.md    l'idea del lavoro: intento, luogo, finito
MONDI.md        i mondi come tagli: si descrive, non si dice come (proposta)
```

## Il nome

Il nome viene dalla bottega rinascimentale: il luogo dove il disegno diventa opera. L'apprendista
cominciava da due lezioni, una sfera con la luce, l'ombra e l'ombra portata, e un pavimento a
scacchi in prospettiva, le cui righe vanno tutte a un punto solo, come in Alberti. Sono il
disegno e la prospettiva, e insieme fanno il logo, a puntini (`racket tools/logo.rkt > logo.svg`).

Bottega nasce da [Disegno](https://github.com/avit-io/disegno), un linguaggio per la CI scritto in
Chez Scheme, da cui vengono il nucleo e il piano.
