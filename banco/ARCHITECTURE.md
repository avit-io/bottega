# banco: una shell in cui la riga è un termine

*Per l'idea, leggere prima `IDEA.md`. Questo è il dettaglio, da consultare, non da leggere per primo.*

Stato: **implementata** (`nix run .#banco`). I principi sono numerati perché ognuno si possa
criticare da solo, senza rifare gli altri.

Revisione 2 (2026-12-02): il piano non è più di banco. `Cmd` è il piano comune di bottega
(`bottega/lib/plan.rkt`), con un `apply` solo (`bottega/apply.rkt`); banco è il mondo dei processi,
cioè le righe `process`, `chdir`, `environment` e `matches` della tabella delle primitive. I vocabolari degli altri mondi
(disegno, ponteggio) sono in scope al prompt: si veda `PRINCIPLES.md`, L4 e L5. Dove sotto si
parla di «realizzatore», oggi è il gestore di quelle righe.

Revisione 1 (2026-12-02): P1–P7 restano com'erano. Sono stati aggiunti P8 (l'uscita tipata, che
prima era una domanda aperta e ora è un principio), P9 (la totalità vale per il piano, non per
l'esecuzione, come concordato) e P10 (Ocra è il tema di default). Le domande aperte e i passi
sono cambiati di conseguenza.

Revisione 2: P8 dice come si ottiene un comando tipato, vista da chi usa banco (è una `define`).
Le domande aperte sono diventate scelte motivate (S1–S4) e rinvii (R1–R4), ciascuno con il
motivo per cui dopo resta fattibile. La pipe di byte si chiama `into` (S1).

Il nome: il banco è il tavolo della bottega dove si prova, si sbaglia e si rifà, prima che il
lavoro vada sul muro. Qui è il posto dove si scrivono comandi.

## 1. Il problema

Una shell di oggi tratta la riga come testo. Il testo si espande (variabili, glob, quoting) e
solo dopo diventa un comando, e solo eseguendolo si scopre che cosa voleva dire. Ne seguono tre
cose che tutti conoscono:

- **l'errore arriva tardi**: un percorso sbagliato, un argomento mancante, un nome che non c'è si
  vedono quando il processo è già partito, a volte dopo aver fatto metà del lavoro;
- **il comando non è un oggetto**: non lo si può guardare prima di eseguirlo, né passarlo a una
  funzione, né confrontarlo con un altro. Si può solo copiare il testo;
- **la cronologia è un log, non un programma**: `~/.bash_history` è una lista di stringhe senza
  contesto. Trasformarla in uno script è un lavoro a mano.

Bottega ha già la forma che serve, in grande: un dialetto dichiara un piano come **dato**, il
kernel ne prova le proprietà, un realizzatore che esiste già lo esegue. Disegno lo fa per una
pipeline intera (realizzatore: Dagger), prospettiva per un modello (Nix). Banco lo fa **una riga
alla volta**, e il realizzatore sono i processi del sistema.

## 2. I principi

**P1. Una riga è un termine.** Si scrive in bottega, solo tonde:

```racket
banco> (git "status")
banco> (into (ls "src") (grep "rkt"))
banco> (to-file (git "log" "--oneline") /tmp/log)
```

Prima di eseguire, la riga si controlla come qualunque termine: un nome che non c'è, un
percorso al posto di un testo, un argomento in più sono errori di tipo, e **nessun processo
parte**. Un `TODO` nella riga stampa il contesto e l'obiettivo, come nel libro.

**P2. eval e apply sono due momenti, come in disegno.** Valutare la riga è puro: il risultato è
un albero di costruttori (`exec`, `into`, `then`, `to-file`, `branch`), un dato che si stampa.
Eseguirlo è un altro passo, fatto da un altro pezzo, il realizzatore. In mezzo c'è il piano:

```racket
banco> ,plan (into (ls "src") (grep "rkt"))
(into (exec "ls" (list "src")) (exec "grep" (list "rkt")))
```

L'unico punto in cui il mondo decide è `branch`, su un sì o un no del mondo: per esempio
`(branch (succeeds? (go "vet" "./...")) …)`, o un'osservazione di Dagger. È lo stesso `branch`
di disegno, perché il piano è uno solo.

**P3. Il comando è un valore.** Siccome la riga è un termine, si nomina, si passa, si compone:

```racket
banco> (claim lint (→ Path Cmd))
banco> (define (lint p) (then (gofmt "-l" p) (golangci-lint "run" p)))
banco> (lint /src/api)
```

Qui sta l'omoiconicità: il codice che si scrive al prompt è lo stesso dato che il realizzatore
riceve, e lo stesso che si salva (P4). Non c'è un linguaggio di scripting a parte dal linguaggio
interattivo, né un linguaggio di configurazione a parte da quello dei comandi.

**P4. La sessione è uno script.** Ogni riga accettata va in coda a un file di banco. La
cronologia non è un log: è un programma, che si riesegue (`banco session.banco`) e si ricontrolla
tutto prima che parta la prima riga. Le `define` restano, e una sessione buona diventa uno script senza
riscriverla. Una riga rifiutata dal checker non entra.

**P5. I nomi dei comandi sono gli strumenti del luogo.** Una shell di oggi cerca nel `PATH` al
momento di eseguire. Banco li conosce *prima*: dentro un luogo di ponteggio, gli strumenti
d'atterraggio (`term`, `landing`) sono i nomi in scope, ciascuno di tipo «argomenti → `Cmd`».
Uno strumento non dichiarato non è un nome, e `(kubectl …)` in una issue che non lo dichiara è
un errore di tipo, non un `command not found` a metà di uno script. È la regola di Plan 9 che
ponteggio già segue, «ciò che non è montato non esiste», portata dentro il linguaggio.

Anche la casa è un montaggio, e si dichiara: i pacchetti di `bottega.lib.banco { home = [ … ]; }`
(git, l'editor, tmux) sono nomi in ogni luogo, perché il luogo è casa. Tutto il resto non esiste.

Fuori da un luogo i nomi sono il `PATH`. Ovunque, `(exec "nome" …)` resta disponibile: la porta
di servizio, esplicita.

**P6. Il luogo è un valore.** Nella porta di ponteggio, `the-place` è in scope: gli ingressi,
l'atterraggio, i teoremi d'ingresso sono termini da interrogare con le funzioni di
`ponteggio/lib.rkt`, non testo da leggere con `cat term`.

**P7. Il realizzatore è stupido.** Riceve un albero già controllato e lo traduce in processi
(`subprocess`, pipe tra porte, file). Non controlla tipi, non decide niente oltre a `branch`.
È l'unico pezzo che tocca il mondo, ed è piccolo apposta, come il motore dei flussi.

**P8. Un comando dice che cosa restituisce: `Cmd A`.** Il realizzatore porta dal mondo solo
byte e un exit code. La struttura la ridanno i tipi: è il funtore dimenticante dei flussi (§3
di `flussi/ARCHITECTURE.md`) percorso all'indietro. Un comando ha quindi tre parti:

- **l'invocazione**: argv, directory, ingresso. È dato, e si controlla (P1);
- **i byte**: li produce il mondo, e nessuno li prova;
- **la lettura**: un lettore solo, generico, che porta il JSON in un valore di tipo `A`
  seguendo il tipo. È la regola di `prospettiva/render.rkt` (record ↔ mappa per nome di campo,
  enumerazione ↔ nome del costruttore, `Maybe` ↔ chiave che può mancare) letta al contrario. Non
  ci sono parser per strumento: per uno strumento si scrive solo la forma voluta, con i campi
  che servono, e il resto si ignora.

```racket
(record Meta (name String))
(record Status (phase String))
(record Pod (metadata Meta) (status Status))
(record PodList (items (List Pod)))          ; la forma segue l'annidamento del JSON di kubectl
(claim pods (→ String (Cmd (List Pod))))
(define (pods ns) (bind (read-as PodList (stdout (kubectl "get" "pods" "-n" ns "-o" "json"))) (λ (l) (ret (PodList.items l)))))
```

Revisione 3: prima qui c'era un decodificatore scritto a mano per ogni strumento. È stato tolto
perché avrebbe riempito il linguaggio di parser. Le forme degli strumenti (`Pod`) non stanno mai
in bottega.

- un comando senza `read-as` è `Cmd Out`, dove `Out` è il record `(code Nat) (stdout Bytes)
  (stderr Bytes)`: lo è ogni `exec` e ogni strumento del luogo non ancora tipato. Il modo modesto
  resta sempre disponibile, e tipare un comando non toglie niente;
- la fonte della struttura, quasi sempre, è già nello strumento: `-o json`, `--json`,
  `--porcelain`, `go list -json`;
- **un comando tipato non è un concetto nuovo: è una `define`.** Per chi usa banco succede così.
  Lancia `(kubectl "get" "pods" "-o" "json")` e riceve byte. Quando vuole dei `Pod` invece dei
  byte, scrive al prompt `pods` come sopra: la forma `Pod` e una `define` con `read-as`. Da
  quel momento `(pods "prod")` dà una `List Pod`. La `define` entra nella sessione
  (P4), quindi non si perde. Se serve anche domani o a un altro, la si sposta in un modulo e la
  si richiede con `require`, come ogni funzione bottega. Non c'è un registro dei comandi né un
  formato di plugin: un comando tipato vive dove vivono le funzioni, cioè nei moduli di chi lo
  usa, mai in bottega;
- **comporre ha due forme, e sono due cose diverse.** `into` collega byte a byte, in streaming,
  come Unix: `Cmd Out → Cmd Out`. `bind` aspetta il valore e lo passa: `Cmd A → (A → Cmd B) →
  Cmd B`. Non è un'aggiunta: è la monade che un comando con un risultato è già;
- **in mezzo si calcola puro.** Fra due comandi, filtrare, contare e confrontare sono funzioni
  bottega sul valore, dalla parte di eval: `(bind (pods "prod") (λ (ps) (ret (filter (λ (p) (not (ready? p))) ps))))`;
- **`branch` guarda il valore, non solo l'exit code**: `(branch (all ready? ps) deploy wait)`;
- **anche l'uscita è un termine.** Il risultato di una riga tipata si stampa come termine
  bottega in forma normale: si legge, si copia di nuovo nel prompt come argomento, si salva.
  La riga è codice prima di essere eseguita, e il risultato è codice dopo: è l'omoiconicità
  completa. Una tabella si mostra quando il valore è una lista di record (P10), ma è solo una
  vista sul termine.

**`Cmd A` non promette un `A`: promette un esito.** `pods : String → Cmd (List Pod)` non
legge il mondo e non dice «ecco dei pod». Restituisce un piano, e il piano, eseguito, dà sempre
un `Outcome`, mai un'eccezione:

```racket
(data (Outcome A)
  (done   : (→ A (Outcome A)))
  (failed : (→ Failure (Outcome A))))   ; exit code, lettura fallita, segnale: con le parole
```

- **`bind` va avanti solo su `done`.** È la monade `Either`, dichiarata nella definizione di
  `Cmd`: il passo dopo riceve un `A` solo se c'è. Il «se va bene» non è sottinteso;
- **il fallimento si può prendere come dato.** `(attempt c) : Cmd (Outcome A)` non fallisce mai:
  porta il fallimento dentro il linguaggio. Lì si fa `match`, e il `match` totale obbliga a
  coprire `failed`;
- **il prompt gestisce sempre il caso finale.** Per ogni riga fa `match` sull'`Outcome`, con i
  due casi. Non esiste un fallimento non gestito: o lo gestisce il piano con `attempt`, o lo
  gestisce il prompt, che lo stampa;
- **il lettore non inventa.** O costruisce un valore, o dà `failed` con il nome del campo («`phase`:
  atteso Running, Pending, …, trovato "Unknown"»). Il valore che costruisce è un termine, e il
  kernel lo ricontrolla contro il tipo come ogni altro termine: non serve fidarsi nemmeno del
  lettore. Una `List Pod` che esiste nel linguaggio è davvero una `List Pod`. Il mondo può far
  fallire il piano, non fargli credere il falso.

**P9. Ogni passo di calcolo è totale; il dialogo con il mondo no, e lo dice il tipo.** È il
modello dei programmi interattivi di Hancock e Setzer (*Interactive programs in dependent type
theory*): un programma è un dialogo di comandi e risposte. La totalità vale per ogni passo del
dialogo, non per il dialogo intero, che può fallire o non finire.

| | totale? | perché |
|---|---|---|
| calcolare il piano | sì | è una funzione bottega |
| ogni passo dopo una risposta (la λ di `bind`, la lettura) | sì | una funzione bottega su un valore già controllato dal kernel |
| il dialogo con il mondo | no, dichiarato | può fallire (`Outcome`) o non finire (un server, `tail -f`), e sta nell'esecutore |

La totalità non vuol dire solo che la ricorsione termina. Vuol dire anche che ogni `match` copre
ogni caso e che nessun tipo mente. Banco tiene tutte e tre le cose:

- l'esecutore non è dentro il linguaggio: il calcolo non chiama mai `kubectl`;
- i fallimenti sono valori (`failed`), non eccezioni;
- nessun valore che viene dal mondo entra senza passare dal kernel.

Ne segue una regola netta su dove sta ogni errore:

| errore | dove | quando | come arriva |
|---|---|---|---|
| nome, tipo, argomento, `TODO` | il checker | prima, nessun processo parte | rifiuto della riga |
| exit code ≠ 0, lettura fallita, segnale | l'esecutore | durante | `failed`, un valore |

Revisione 4: prima P9 diceva solo «la totalità vale per il piano, non per l'esecuzione», e il
fallimento era sottinteso in `Cmd A`, come un'eccezione di Haskell. Ora è un valore nel tipo.

**P10. Ocra è il tema di default.** Banco è il REPL di bottega, e Ocra (`affresco/ocra.rkt`) è
già il sistema visivo di bottega, con la sua regola: **eval è il campo, apply è l'azione**. In
un terminale la regola si vede così:

- **la riga si colora per ruolo, e il ruolo lo dice il checker, non una regex.** Ciò che si
  applica in blu di Prussia (`syn-apply`), i valori in terra verde (`syn-value`), i tipi in
  verdacqua corsivo (`syn-type`), le tonde attenuate (`syn-paren`). In Neovim il ruolo si
  indovina dalla sintassi; in banco si sa, perché la riga è già stata elaborata;
- **eval e apply hanno due aspetti.** Il piano (`,plan`) e i valori stampati sono campo:
  inchiostro sul fondo, nessun ornamento. L'esecuzione è azione: ogni passo realizzato ha il suo
  segno `✓`/`✗`, come nel resoconto di disegno;
- **l'esito ha sempre una parola, non solo un colore.** Il successo è in terra verde, l'errore in
  cinabro, come vuole Ocra (`terraverde`, `cinabro`): `✓ go test  4.1s`, `✗ kubectl: non è uno
  strumento di questo luogo`. Chi non distingue i colori legge lo stesso;
- **i colori vengono da `colors`, una fonte sola.** Banco non ha una palette sua: legge la
  stessa lista da cui escono CSS, Neovim, WezTerm e tmux, e il test di contrasto (4.5:1 su ogni
  fondo) vale anche per lui;
- **Ocra Scura di default.** Con `,ocra light|dark` si cambia, e banco manda anche le sequenze
  OSC di `ocra-osc`, così il terminale intero cambia insieme al REPL. Se il terminale non ha il
  truecolor, ripiega sull'`ansi` di Ocra, che ha lo stesso contrasto.

## 3. Una sessione

```racket
[ocra-sito] banco> (go "version")
go version go1.27.0 linux/amd64
[ocra-sito] banco> (kubectl "get" "pods")
✗ kubectl: non è uno strumento di questo luogo (atterraggio: go, racket, dagger)
[ocra-sito] banco> (claim test-all (→ (List Path) Cmd))
[ocra-sito] banco> (define (test-all ps) (all (map (λ (p) (go "test" "./..." #:in p)) ps)))
[ocra-sito] banco> ,plan (test-all (list /mnt/api /mnt/web))
(then (exec "go" (list "test" "./...") /mnt/api) (exec "go" (list "test" "./...") /mnt/web))
[ocra-sito] banco> (test-all (list /mnt/api /mnt/web))
✓ go test ./...  (mnt/api)  4.1s
✓ go test ./...  (mnt/web)  2.3s
```

(La sintassi `#:in` è da decidere: vedi §5.)

## 4. Dove sta rispetto al resto

| | che cosa dichiara | realizzatore | unità |
|---|---|---|---|
| disegno | una pipeline | Dagger | un programma |
| prospettiva | un modello, molti ambienti | Nix | un modulo |
| ponteggio | un luogo | Nix + bwrap | una issue |
| **banco** | **un comando** | **i processi** | **una riga** |

- **ponteggio** dà il *dove* (il luogo, gli strumenti); banco è il modo di *stare* nel luogo.
  Oggi la porta apre `bash --rcfile env -i`; domani apre banco con lo stesso ambiente.
- **flussi** (§7, «l'agente è muto»): l'agente non ha shell, chiede azioni in `run/` in un
  vocabolario chiuso e tipato. Una riga di banco *è* un termine di un vocabolario chiuso e tipato.
  Forse la richiesta in `run/n` è una riga di banco, e il motore il suo realizzatore. Da non
  decidere adesso, ma da non rendere impossibile.

## 5. Scelte e rinvii

Decisioni di implementazione: le prende chi implementa, e stanno qui solo come registro. I rinvii
dicono perché rimandare non ci incastra.

### Scelte

**S1. La pipe di byte si chiama `into`; `pipe` resta quella di bottega.**

```racket
banco> (into (git "log" "--oneline") (grep "fix"))       ; byte → byte, in streaming
banco> (pipe ps (filter ready?) length)                   ; il threading di bottega, puro
```

Motivo: in bottega `pipe` è puro, e chi lo legge sa che non succede niente nel mondo. Se la
stessa parola lanciasse processi, una forma dall'aspetto puro farebbe apply, e la separazione di
P2 (e i due colori di P10) non si vedrebbe più nella riga. Due cose diverse, due nomi.

**S2. Gli argomenti dei comandi grezzi sono stringhe.** `(git "log" "--oneline")`.

Motivo: è l'unica forma in cui un argomento è sempre un termine bottega normale. I simboli
(`(git log --oneline)`) confondono un nome in scope con un'opzione: `log` è una variabile o una
parola? Le keyword servono a un comando di cui si conoscono le opzioni, e quello è già un comando
tipato (P8), con argomenti tipati: `(pods "prod")`, non `(kubectl "get" "pods" "-n" "prod")`. Le
stringhe restano dove si parla con uno strumento che banco non conosce, ed è giusto che lì si veda.

**S3. Un programma interattivo eredita il terminale quando nessuno legge la sua uscita.**
`(vim "x.rkt")`, `(less f)` e `(claude)` funzionano e basta. Se la riga ne usa l'uscita (con
`into`, con `read-as`, con `to-file`), il realizzatore la cattura. La regola si decide
guardando il piano, prima di eseguire: non serve un costruttore `interactive`, né che chi usa
banco ci pensi.

**S4. Ocra Scura di default** (P10). `,ocra light` per il tema chiaro.

### Rinvii, e perché la porta resta aperta

**R1. Lo stream tipato** (`kubectl get -w`, `git log` lungo, un valore alla volta).
Rimandato perché nessun caso dei primi passi lo chiede. Non ci incastra: si aggiungono un tipo
`Stream A` e un costruttore, `(each s f) : Cmd Unit`, che applica `f : A → Cmd Unit` a ogni
elemento. Il ciclo infinito lo fa il realizzatore, e ogni passo che il kernel controlla è
finito: è la stessa linea di P9 (ogni passo totale, il dialogo no). Niente di ciò che c'è prima va
cambiato: `Cmd A`, `bind` e il lettore restano come sono.

**R2. Completamento e line editing.** Il line editing c'è già: è expeditor, l'editor del REPL di Racket (cronologia, parentesi). Il completamento manca, e non ci incastra, perché
il completamento con i tipi esiste già nel checker: è il `TODO`. Completare al cursore vuol dire
mettere un `TODO` dove sta il cursore e chiedere al checker l'obiettivo e il contesto, come fa
oggi quando lo stampa. Le proposte sono i nomi in scope che hanno il tipo giusto.

**R3. Job control** (`&`, `fg`, sospensione). Non ci incastra: è un modo di realizzare, non di
scrivere il piano. Un `(background c)` sarà un costruttore in più, e il realizzatore terrà la
tabella dei processi.

**R4. Strumento e versione nel tipo.** Oggi una forma scritta per una versione di
`kubectl` può fallire con un'altra. Il fallimento però arriva con le parole giuste (P8, P9), non
come dato sbagliato. Più avanti il luogo può dire anche quale versione c'è (ponteggio la conosce
già: l'atterraggio), e un comando tipato potrà chiederla nella sua `claim`. Non ci incastra:
è un argomento in più nella firma, aggiunto solo ai comandi che ne hanno bisogno.

## 6. Che cosa resta fuori, per ora

- glob, variabili d'ambiente, sottoshell: diventano funzioni quando servono, non sintassi;
- i segnali oltre a Ctrl-C (che ferma la riga in corso);
- compatibilità con sh: banco non esegue script sh, li chiama (`(exec "sh" "x.sh")`).

## 7. Passi, se le scelte reggono

1. un REPL puro, già in Ocra: termini, `claim`/`define` che restano in scope, tipo e forma
   normale stampati, la riga colorata per ruolo dal checker (P10);
2. `Cmd Out` e il realizzatore locale: `exec`, `into`, `then`, `to-file`, `branch`; `,plan`;
3. `Cmd A`: `read-as` (il lettore generico, inverso di prospettiva), `bind`, e un primo strumento
   tipato davvero (`go list -json`), con l'uscita stampata come termine;
4. la sessione come script;
5. gli strumenti del luogo come nomi (P5), e la porta di ponteggio che apre banco.
