# ponteggio: ambienti guidati dalle issue

Stato: **passi 1 e 2 fatti** (`lib.rkt`, `compose.rkt`, `tests/ponteggio.rkt`), il resto è idea. Viene prima dei flussi (`flussi/ARCHITECTURE.md`), che restano
fermi: questo documento ne è la parte `world/`, e serve anche senza agenti.

Il nome: il ponteggio si monta intorno alla parete per lavorarci, senza toccarla, e si smonta a
lavoro finito. Qui si monta intorno ai repo per una issue; i repo non cambiano, e a issue chiusa
il ponteggio sparisce.

## 1. L'idea

Una issue chiede un ambiente isolato. Dentro l'ambiente ci sono i repo che servono alla issue, montati
come punti di un namespace alla Plan 9. Fuori da quel namespace, per l'ambiente, non esiste niente.

- **ogni repo dichiara che cosa gli serve**: strumenti e versioni, servizi, nomi dei segreti;
- **la issue dichiara quali repo**, a quale ref e se in lettura o in scrittura;
- **prospettiva compone** le dichiarazioni, prova le invarianti e proietta il risultato in Nix.

## 2. La scelta che conta: una issue è un luogo, con un ambiente solo

Chi entra in una issue, una persona o un agente, trova un mondo coerente, uguale in ogni suo
punto: dentro la issue un comando significa la stessa cosa ovunque, e `mnt/api` e `mnt/web` sono
parti dello stesso luogo, non stanze con regole diverse. Gli ambienti dei repo **si fondono**,
nella composizione, in un ambiente solo. Non c'è uno strato condiviso a parte: tutta la issue è
condivisa.

### Il disaccordo è il lavoro

Due repo che chiedono lo stesso strumento in versioni diverse non bloccano la issue: sono la
ragione per cui la issue esiste, o una delle conseguenze del suo lavoro. Una issue va da uno stato
in cui i repo non sono d'accordo a uno in cui lo sono. Ha quindi due momenti, e un teorema per
ciascuno:

- **l'atterraggio**, all'ingresso. Per ogni strumento la issue fissa una versione d'atterraggio,
  e l'ambiente ha quella e solo quella. È la **maggiore** fra quelle dichiarate, e la issue può
  aggiungerne una sua («porta tutti a go 1.27»): un repo già oltre alza l'atterraggio, non lo
  blocca. Il teorema d'ingresso dice che l'atterraggio esiste;
- **la convergenza**, alla chiusura. Ogni repo montato in scrittura dichiara la versione
  d'atterraggio. Il teorema di chiusura dice che è così; finché non lo è, la issue non è finita.

Ne seguono tre regole, nessuna aggiunta a parte:

- **l'atterraggio non torna indietro.** Abbassare una versione è un'altra cosa, non una
  convergenza: se serve, è un'altra issue;
- **un repo in sola lettura non può convergere**, quindi deve essere già all'atterraggio. Se un
  repo in lettura chiede go 1.22 e uno in scrittura go 1.24, il teorema d'ingresso fallisce;
- **una issue che non può convergere erano due issue.** Se i repo non possono arrivare a un
  accordo, non stanno nello stesso luogo.

### L'ambiente è un reticolo, come in CUE

In CUE un valore è un vincolo, i vincoli si unificano, e un documento si esporta solo quando ogni
campo è concreto: durante il lavoro può restare aperto. La issue è lo stesso:

- **ogni dichiarazione è un vincolo.** Un repo in scrittura che dichiara go 1.22 dice «almeno
  1.22»: può salire. Un repo in sola lettura è già concreto: dice «esattamente 1.24». La issue può
  aggiungere il suo: «almeno 1.27»;
- **comporre è unificare.** I vincoli «almeno» si unificano nel maggiore; un vincolo «esattamente»
  si unifica con loro solo se non è minore. Se l'unificazione dà ⊥, la issue non si apre: è un
  conflitto alla CUE, e il teorema d'ingresso che fallisce;
- **l'atterraggio è il valore più piccolo che soddisfa il vincolo unificato**: la versione
  maggiore fra quelle dichiarate, o quella della issue. L'ambiente ha questa, e solo questa;
- **chiudere è rendere concreto.** Durante il lavoro i repo possono dichiarare versioni diverse,
  purché sotto l'atterraggio: il luogo è aperto. Alla chiusura ogni repo in scrittura dichiara
  esattamente l'atterraggio. È il teorema di chiusura, l'equivalente di un `cue export` che rifiuta
  i campi non concreti.

Così una issue è una transizione sulle dichiarazioni dei repo: una precondizione (l'unificazione
non è ⊥), un lavoro (portare i repo all'atterraggio), una postcondizione (concretezza). Per
confrontare le versioni serve un ordine: una versione è una sequenza di naturali (`1.24` è
`(1 24)`), non un testo.

## 3. Il luogo

Un repo e una issue non sono due cose diverse: sono due **luoghi**. Un luogo ha dei vincoli
propri, e può avere degli **ingressi**, altri luoghi da cui prende vincoli.

- **un repo è un luogo senza ingressi.** Ha solo i suoi vincoli: gli strumenti, i servizi, i
  segreti per nome;
- **una issue è un luogo con ingressi.** Gli ingressi sono i repo, ciascuno a un ref, in lettura
  o in scrittura; i vincoli propri, se ci sono, si aggiungono ai loro.

Il punto che lo rende vero, e non solo comodo: un vincolo ha lo stesso significato ovunque sia
scritto. `go 1.24` nel repo e `go 1.27` nella issue dicono entrambi «almeno» (§2); è l'ingresso in
sola lettura a renderlo «esattamente», non il posto in cui è scritto. Quindi non c'è una
grammatica per le dichiarazioni e una per le richieste: c'è un luogo, che si scrive in un modo
solo, in un file solo, `ponteggio.rkt`.

```racket
; ~/personal/bottega/ponteggio.rkt: un luogo senza ingressi
#lang bottega
(require ponteggio/lib)
(claim the-place Place)
(define the-place
  (place (list) (list (tool "racket" "9.1") (tool "dagger" "1.0.0")) (list) (list) nothing auto))
```

```racket
; ~/issues/ocra-sito/ponteggio.rkt: un luogo con ingressi
#lang bottega
(require ponteggio/lib)
(claim the-place Place)
(define the-place
  (place (list (input "bottega" "~/personal/bottega" "main" read-write)
               (input "sito" "~/personal/avit-io.github.io" "main" read-write))
         (list (tool "go" "1.27"))                   ; facoltativo: «almeno», come in un repo
         (list) (list) nothing auto))
```

È la forma di un flake: degli `inputs` e un valore, che stia in un progetto o in una directory
temporanea. Resta una differenza di vita, non di natura: il `ponteggio.rkt` di un repo vive e si
versiona con il repo, quello di una issue vive con la sua directory e se ne va quando la issue
si chiude. Cambiare i vincoli di un repo è lavoro della issue, e finisce nel commit del repo.

Gli ingressi li ha solo una issue: un repo che usa un altro repo è escluso, e il dialetto lo
rifiuta. Il concetto è uno, l'uso resta semplice; se un giorno servisse, la forma c'è già.

| che cosa | dove | forma |
|---|---|---|
| un luogo | `ponteggio.rkt`, nel repo o nella directory della issue | `#lang bottega`: `the-place`, un `Place` con ingressi, strumenti, servizi, segreti |
| il lock | accanto al `ponteggio.rkt` della issue | file generato, i commit fissati degli ingressi |
| il termine | `term.rkt`, accanto | generato: i vincoli degli ingressi al lock, unificati, con i teoremi |
| la proiezione | `flake.nix`, accanto | generata: la devShell dell'atterraggio, poi il namespace |

Comporre un luogo è sempre la stessa operazione: fissare gli ingressi nel lock, leggerne i
vincoli a quei commit, unificarli con i vincoli propri, provare, proiettare. Per un repo gli
ingressi sono zero, e l'atterraggio è ciò che dichiara: la devShell di un repo da solo (§6) non è
un caso a parte. Se un vincolo cambia, cambia il commit nel lock e quindi l'ambiente: la
riproducibilità viene dal lock, non dalla buona volontà.

Nel modello c'è un tipo solo, `Place`; `Lands` e `Converged` parlano degli ingressi, e senza
ingressi sono veri senza lavoro.

### Come si apre una issue

Una issue è una directory con il suo `ponteggio.rkt`, quello con gli ingressi.
`nix run github:avit-io/bottega#ponteggio -- DIR` legge il `ponteggio.rkt` di ogni ingresso e
scrive due file, da non modificare a mano:

- `term.rkt`: il termine della issue. I luoghi degli ingressi, la composizione (`enter`), i
  teoremi d'ingresso provati con `auto`, `converged` e `the-place`: **il luogo con l'atterraggio,
  presentato come un repo**. Se un teorema non vale la issue non si compone, e il messaggio lo
  dice con i nomi: «sito si legge soltanto e dichiara go 1.24, ma l'atterraggio è 1.27»;
- `flake.nix`: la devShell, fatta da un'istanza che legge `landing` e i flake dei repo, non il
  termine (vedi «La proiezione è un'interfaccia», §4). Di default `bottega.lib.cantiere`;
  `(projection "flake" "attributo")` nella issue ne sceglie un'altra, con la stessa forma
  `{ read, env }`. Dentro la directory, `nix develop` dà l'ambiente della issue.

Uno strumento è un attributo di nixpkgs, o un pacchetto che il flake di un repo esporta (dagger
da bottega, agda da piforge attraverso il sito). Un pacchetto senza versione, come un wrapper, si
dichiara con la versione vuota: `(tool "agda" "")`, «qualunque». Il lock (passo 3) sostituirà i path con i commit.

## 4. Il modello

Un luogo è un valore `the-place : Place` di `ponteggio/lib.rkt`, in un file `#lang bottega`:

```racket
#lang bottega
(require ponteggio/lib)
(claim the-place Place)
(define the-place
  (place (list (input "api" "~/src/api" "main" read-write)   ; solo una issue: gli ingressi
               (input "web" "~/src/web" "main" read-only))
         (list (tool "go" "1.24") (tool "golangci-lint" "1.61") (tool "agda" ""))   ; «almeno»; "": qualunque
         (list (service "postgres" 5432))
         (list (secret "DB_PASSWORD" false))                     ; solo il nome; true: chiede conferma
         (just (projection "github:avit-io/bottega" "lib.cantiere"))   ; in quale mondo vive (§4)
         auto))
```

Il kernel lo controlla: una versione che non è una versione (`"1.x"`) è un errore di tipo, come
una regione che non esiste. L'ultimo campo è una prova, `auto`: niente due servizi sulla stessa
porta, niente due strumenti o due ingressi con lo stesso nome. `ponteggio/issue.rkt` ha altri
esempi.

Il tipo d'accesso decide il vincolo: chi si può scrivere può salire, chi si legge no. Teoremi:

- all'ingresso: nessun percorso montato due volte; le porte dei servizi non collidono;
  l'unificazione non è ⊥ (`Lands`): nessun ingresso in lettura è sotto l'atterraggio;
- alla chiusura: ogni ingresso in scrittura dichiara esattamente l'atterraggio (`Converged`);
- i segreti compaiono solo come nomi: non è un teorema, è la forma del dato.

### La proiezione è un'interfaccia

Ponteggio dice *che cosa* serve, e lo prova; *che cosa vuol dire* in un mondo concreto non lo sa.
Un'azienda ha il suo modo di fare un ambiente di lavoro (un flake di base, le sue CA, le sue
sorgenti private, le sue credenziali); una persona ha nixpkgs e basta. Ponteggio non traduce
nessuno dei due: una tabella al centro che dice «go, da loro, è questo» andrebbe mantenuta
per ogni mondo, e sarebbe rigida per costruzione.

**L'istanza non vede il termine.** Il termine resta in prospettiva, unica fonte del dichiarato;
verso Nix non passa né il termine né una sua traduzione. Passa un'osservazione, come per chiunque
altro nel luogo: il file `landing` (§7), una riga per strumento, `go 1.26` o `mage`. Un'istanza
legge `landing` come un programma di Plan 9 legge `/proc`: non sa come è stato calcolato, sa che
è vero.

Un'istanza è un flake che esporta queste funzioni, nel suo vocabolario:

| funzione | firma | che cosa fa |
|---|---|---|
| `read` | sorgente di un repo → `{ <strumento> = "<versione>"; }` | riflette i vincoli di un repo che non ha `ponteggio.rkt` |
| `env` | `{ repos, landing }` → devShell | l'ambiente dei repo (nome → flake, al commit del lock), con le versioni di `landing` |
| `secret` | nome → `{ git = "<host>"; }`, `{ ssh = "<chiave>"; }` o `null` | che cosa vuol dire un segreto dichiarato, per il factotum (§7); facoltativa |

Ponteggio sa solo ordinare versioni. I nomi che entrano da `read` sono gli stessi che `env` ritrova
in `landing`: **l'istanza parla a se stessa attraverso ponteggio**, e nessuno traduce. Il resto del
mondo (la cache, le sorgenti private, le CA, gli hook) non passa dal termine: `env` lo prende dai
flake dei repo, che lo dicono già.

`read` guarda il montaggio così com'è, non il commit del lock: il lavoro in corso conta, come per un
`ponteggio.rkt`, ed è così che la convergenza si vede. `compose` lo chiama con l'istanza fissata dal
flake della issue, e un repo con `ponteggio.rkt` si legge in Racket, senza chiedere a nessuno. Un
repo alla volta: un flake che l'istanza non sa leggere (scritto per una versione vecchia della sua
libreria) non dichiara niente, resta fuori dalla devShell, e `compose` lo dice per nome. Un errore
di Nix non si cattura dentro Nix, quindi la separazione la fa `compose`.

```nix
# .ponteggio/flake.nix: scritto prima di unificare, dipende solo dal lock e dall'istanza
devShells.x86_64-linux.default = projection.lib.cantiere.env {
  repos = { "b" = inputs.repo-1; };
  landing = builtins.readFile ./landing;
};
```

Il tipo sta al centro, la semantica fuori: l'istanza riceve un atterraggio già provato (reticolo,
porte, percorsi) e non deve controllare niente, tranne che il suo mondo abbia davvero ciò che
`landing` chiede: una versione che non c'è è un errore, non un ripiego silenzioso. Servizi e
segreti seguiranno la stessa regola quando avranno i loro file (`svc/`, `secret/`, §7): la porta
del namespace chiederà all'istanza che cosa vuol dire un segreto, e monterà solo quello.

Bottega porta l'istanza di default, il **cantiere vuoto** (`lib.cantiere`): `read` non riflette
niente (un repo di questo mondo ha il suo `ponteggio.rkt`), `env` fa di ogni riga di `landing` un
attributo di nixpkgs almeno alla versione, o un pacchetto esportato da un repo. Un'istanza aziendale
vive nel flake dell'azienda, accanto al resto, e non chiede di cambiarne una riga: bottega non sa
che esiste.

### Chi sceglie l'istanza

Come in Haskell, l'istanza si risolve, non si passa a mano ogni volta. Ogni luogo può dire in
quale mondo vive:

```racket
(projection "git+https://git.example/infra" "lib.ponteggio")
```

Un repo aziendale lo scrive nel suo `ponteggio.rkt`, una volta, e vale per ogni issue che lo
monta: è la sua istanza *in scope*. Un repo che non ha `ponteggio.rkt`, o non lo dice, non ha
preferenze. La issue può dirlo per sé, e per i repo che non si possono modificare.

La scelta è un'altra dimensione del reticolo (§2), con le stesse regole delle versioni:

- nessuno la dichiara ⊑ una qualsiasi: chi tace accetta quella degli altri;
- la stessa istanza dichiarata da più luoghi è quell'istanza;
- due istanze diverse sono ⊥: un ambiente solo non può vivere in due mondi. È la
  **coerenza** delle typeclass, e diventa un teorema d'ingresso accanto a `Lands`: «api vive in
  git.example/infra, sito in github:avit-io/bottega: o uno dei due cambia, o erano due issue»;
- se alla fine nessuno l'ha dichiarata, vale quella di default: il cantiere vuoto.

Così una issue di lavoro non dice niente di nuovo: i suoi repo dichiarano già il mondo
aziendale, e l'atterraggio lo eredita. Una issue personale non lo dice, e resta su nixpkgs.

## 5. Che cosa resta fuori, per ora

- le versioni che non sono numeri (`rc`, `beta`, un commit): per ora una versione è una sequenza
  di naturali, e l'ordine è quello lessicografico;
- i servizi (database e simili): dichiarati, ma come si avviano si decide alla proiezione;
- i repo senza `ponteggio.rkt`: niente catalogo, che non convergerebbe mai (la chiusura legge la
  dichiarazione al commit del repo). Ciò che dichiarano già nel loro flake lo riflette l'istanza
  (`read`, §4); un repo senza nemmeno quello non dichiara niente, e la issue dice per lui ciò che
  serve;
- la coerenza dell'istanza (§4, «Chi sceglie l'istanza»): per ora la sceglie solo la issue;
- i segreti: nel termine entrano solo i nomi; che cosa vogliono dire lo deciderà l'istanza (§4).

## 6. Entrare, lavorare, uscire

Lavorare su una issue è entrare in una directory, come oggi si entra in quella di un repo. La
differenza non si vede dal comando: si vede da che cosa c'è dentro.

- **Entrare** è trovarsi nel luogo: i repo ai loro percorsi di sempre e l'ambiente
  d'atterraggio. Non c'è un secondo modo di entrare né un modo di *vedere* una parte sola della
  issue; dove si sta è un'altra cosa. Come in Plan 9 il namespace è della sessione e ogni finestra
  ha la sua directory: il luogo dice che cosa esiste, la directory dove si è. Se si lavora con tmux,
  la issue è una sessione, una e una sola, come oggi lo è un repo: una finestra alla radice
  (Claude Code, che vede tutta la issue) e una sul primo repo in scrittura. Non una per repo: con
  cento repo sarebbero cento, e non servono, perché i repo sono ai percorsi di sempre e ci si va
  con `cd`; una finestra o uno split nuovo riparte da dove si è, nel luogo.
- **Si entra con la propria casa.** Il termine dice che cosa serve *al lavoro*; editor, shell e la
  loro configurazione sono di chi lavora, e lo seguono in ogni luogo. La `HOME` entra intera, in
  sola lettura: neovim con i suoi plugin, la shell col suo prompt. Si scrive lo stato (`~/.cache`,
  `~/.local/state`, `~/.local/share`, la cronologia della shell, Claude Code), che è lo stesso di
  fuori: gli undo di un file, la cronologia dei comandi. Si coprono soltanto le credenziali
  (`~/.ssh` senza chiavi private, `~/.aws`, `~/.kube`, `gh`, `gnupg`, i keyring, `.netrc`…), che
  nel luogo passano solo dal factotum (§7). La porta carica l'ambiente d'atterraggio e apre la
  shell di chi entra, quella di tmux: nushell oggi, banco domani. Gli altri repo si vedono, ma non
  si scrivono: il luogo isola le scritture e i segreti, non la casa.
- **Dentro** non c'è niente che non venga da `term`: gli strumenti sono quelli d'atterraggio, i
  repo quelli montati, e fuori, per chi è dentro, non esiste niente. Una persona e Claude Code
  entrano allo stesso modo e trovano lo stesso mondo: l'isolamento non è una regola che l'agente
  rispetta, è il luogo in cui si trova.
- **Uscire** è chiudere la issue, e chiudere chiede la convergenza (§2). Se un repo in scrittura
  non dichiara ancora l'atterraggio, o ha lavoro non committato, la issue non si chiude: lo dice
  `check/`, e il lavoro non si perde come effetto collaterale. `check/converged` dice anche
  perché: sotto `fail`, una riga per dichiarazione indietro («a dichiara go 1.22, l'atterraggio è
  1.24»). `ponteggio close DIR` ricompone, e se la issue converge e non c'è lavoro non committato
  chiude la sessione (con lei il factotum e i sì dati per la sessione), toglie i worktree e, per
  ogni repo in scrittura, lascia il branch della issue se ha dei commit (è la PR) o lo toglie se
  non ne ha. Restano `ponteggio.rkt`, `lock`, `term` e `log`: la storia della issue, con
  `status` a `closed`. Rientrare la riapre, dai branch rimasti.

Rientrare in una issue aperta ritrova lo stesso luogo, non ne monta un altro: il luogo è `term`
più `lock`, e finché non cambiano è lo stesso.

### Il luogo non sposta i nomi, li ridefinisce

Dentro la issue un repo sta dove sta sempre: `(input "bottega" "~/personal/bottega" "main" read-write)`
dice anche il nome, e dentro `~/personal/bottega` è il worktree della issue. Fuori lo stesso nome
resta il checkout di sempre. È il `bind` di Plan 9: un nome, un oggetto diverso secondo il
namespace. Così ciò che si lega a un percorso continua a funzionare senza saperlo: la memoria di
chi lavora, la storia di vim e i suoi undo, le root degli LSP, i progetti di Claude Code.

Il montaggio resta un worktree, quindi il `.git` resta uno: un commit nella issue si vede subito
dal repo, senza push. Il nome però faceva due lavori: la cartella del repo e la strada per il suo
`.git`, perché il file `.git` di un worktree dice `gitdir: ~/personal/bottega/.git/worktrees/<wt>`.
Montato il worktree sul nome di sempre, quella strada passerebbe dentro il worktree stesso. Dentro
il luogo i due lavori si separano:

- il `.git` comune si monta in `/n/<issue>/git/<repo>`, con l'accesso del montaggio;
- sopra il file `.git` del worktree, al nome di sempre e in `mnt/<repo>`, si monta un file
  generato (`.ponteggio/git/<repo>`) che porta lì. Il file vero non cambia: fuori il worktree resta
  quello che è.

La porta parte da dove la si apre: un nome di sempre resta com'è, `mnt/<repo>` diventa il nome di
sempre, fuori dal luogo si parte dalla radice. tmux vede da fuori la directory di una shell nel
luogo, e la vede col nome di sempre: uno split con `#{pane_current_path}` riparte dove si era.

Resta da sapere: dentro, `git worktree list` mostra ancora `mnt/<repo>` (è il percorso che il `.git`
comune conosce); una directory nata solo nella issue fuori non esiste, e uno split aperto lì
riparte dalla radice; un editor lanciato fuori dal luogo vede il checkout di sempre, come deve. Il
contrario: una directory che c'è solo nel checkout di sempre (ignorata da git) dentro non esiste, e la
porta parte dalla radice del repo. Una issue la cui directory sta sotto il percorso di sempre di un
repo che monta resterebbe coperta: per ora non si fa, poi `compose` lo rifiuterà. Dentro, gli altri
worktree del repo non esistono: un `git worktree prune` nel luogo ne cancellerebbe i metadati nel
`.git` comune.

### Un repo da solo è una issue di un repo

Clonare un repo ed entrarci, come oggi, non è un secondo modo: è il ponteggio con un montaggio
solo, in scrittura, senza vincoli della issue. L'atterraggio è ciò che il repo dichiara, `Lands` e
`Converged` sono veri senza lavoro. Il `ponteggio.rkt` del repo è quindi uno solo e serve a tutte
e due le cose: nel `flake.nix` del repo

```nix
devShells.default = bottega.lib.ponteggio { file = ./ponteggio.rkt; };
```

dà la devShell, e si entra con `nix develop` o direnv. Del ponteggio restano la dichiarazione, i
suoi controlli e la proiezione; il lock è il `flake.lock` del repo, e non ci sono worktree,
namespace né `term` come file. Per sapere quali pacchetti mettere, Nix deve valutare la
dichiarazione: è *import from derivation*, lento al primo ingresso e poi in cache finché il file
non cambia. L'alternativa, un JSON generato e committato accanto, sarebbe una seconda fonte di
verità.

## 7. L'ambiente come file

**I repo restano directory vere** (worktree). Sono sintetici solo i metadati e lo stato
dell'ambiente: non si costruisce un filesystem sopra tutto.

```
/n/<issue>/
  term            il Namespace composto, in forma normale
  lock            i commit fissati
  check/<teorema> ok | fail, all'ultima composizione
  ctl             si scrive: refresh | relock | close
  status          composed | failed | closed
  mnt/<repo>/     i repo, in lettura o in scrittura secondo la issue; dentro sono anche ai
                  loro percorsi di sempre (§6)
  git/<repo>/     dentro: il .git comune del repo, a cui porta il .git del worktree
  landing         le versioni d'atterraggio, una per strumento: ciò che l'istanza legge (§4)
  svc/<name>/     status, port, log, ctl (start | stop), come /proc/n/ctl
  secret/<name>   alla factotum: se il segreto c'è e ogni suo uso, il valore non si legge mai
  factotum        dentro: il socket a cui gli strumenti chiedono le credenziali (sotto)
  sessions/<n>/   chi è attaccato (shell, claude): who, ctl (kill)
  log             in coda: le azioni sull'ambiente
```

**`term` è il centro.** L'ambiente espone la propria definizione come dato: `cat term` dice che
cosa sei. Ed è l'unica fonte di ciò che è dichiarato:

- `lock`, `check/`, `mnt/`, `landing`, i nomi in `svc/` e `secret/` sono **proiezioni di `term`**;
  non hanno un'esistenza propria;
- da `term` e `lock` soli l'ambiente si **ricostruisce identico**: ripristinare un ponteggio è
  rileggerne il termine;
- confrontare due ambienti è confrontare due termini, e il kernel li confronta per forma normale;
- ciò che non è proiezione di `term` è **osservazione** (`status`, `svc/*/status`, `sessions/`,
  `log`), e si distingue a colpo d'occhio: o è nel termine o è stato del mondo.

Le altre regole:

- **`ctl`/`status` come `/proc`:** si legge per osservare, si agisce solo scrivendo su un `ctl`;
- **`check/`:** ogni teorema un file; perché un ambiente non è composto lo dice `grep fail check/*`;
- **segreti alla factotum:** in Plan 9 factotum tiene le chiavi e i processi non le vedono mai.
  Qui il valore arriva solo al processo che lo chiede, per il protocollo che lo strumento ha già,
  e nessun file del luogo lo contiene (sotto, «Segreti alla factotum»);
- **`svc/` e `sessions/`** seguono lo stesso modello, ciascuno con il suo `ctl`;
- più avanti, `net/` per dichiarare le aperture di rete.

Si realizza per gradi:

1. **file generati alla composizione** e un comando `ponteggio ctl`: bastano per `term`, `lock`,
   `check/` e `status`;
2. **un server** quando servono file vivi (`svc/*/status`, `sessions/`): Linux monta 9P
   (`mount -t 9p`), quindi un piccolo server 9P in Racket, senza FUSE. Non ancora provato.

### Segreti alla factotum

Oggi la porta monta `~/.ssh` e la configurazione di git nella `HOME` del luogo: chi è dentro,
persona o agente, può leggere le chiavi, copiarle, usarle per qualunque cosa. È l'opposto di
quello che il luogo promette per gli strumenti: lì ciò che non è dichiarato non esiste, qui
esiste tutto ciò che sta in `~/.ssh`.

In Plan 9 il problema non c'è: le chiavi le tiene factotum, un processo a parte, e chi deve
autenticarsi non le chiede, gli chiede di **fare** l'autenticazione. Il valore non attraversa
mai il programma che lo usa.

**Gli strumenti hanno già il protocollo.** Quasi nessuno legge davvero una chiave da un file:
chiede a qualcuno.

| strumento | come chiede |
|---|---|
| git | `credential.helper`: host e protocollo in, utente e password fuori |
| ssh | `SSH_AUTH_SOCK`: firma per conto di chi chiede, la chiave non esce |
| AWS | `credential_process`: un comando che stampa credenziali a scadenza |
| kubectl | plugin `exec` nel kubeconfig: un comando che stampa un token |
| docker | `credsStore`: lo stesso, per i registry |

Quindi il factotum di ponteggio non chiede di cambiare gli strumenti: è **un processo fuori dal
luogo, e dentro un socket solo**, con accanto gli helper che quei protocolli già cercano. Nella
`HOME` del luogo non c'è più `~/.ssh`: c'è un `.gitconfig` col suo `credential.helper`, un
`SSH_AUTH_SOCK`, un `~/.aws/config` col suo `credential_process`, e tutti parlano allo stesso
socket.

Le regole:

- **risponde solo ai segreti dichiarati.** I segreti `GIT_EXAMPLE` e `CLOUD_STAGING` dichiarati nel termine sono la
  lista che il factotum riceve all'ingresso. Una richiesta per un segreto che il luogo non
  dichiara non riceve un rifiuto ragionato: per il luogo quel segreto non esiste, come uno
  strumento fuori dall'atterraggio. La regola di Plan 9 che ponteggio già segue per i file e gli
  strumenti, applicata alle chiavi;
- **che cosa vuol dire un nome lo dice l'istanza (§4).** Il nome è del termine, la fonte è del
  mondo: per un'istanza aziendale `GIT_EXAMPLE` è «chiedi al login di git.example», per un'altra
  è una voce di sops, o un ssh-agent. Il cantiere vuoto non dà significato a nessun nome: un luogo
  personale senza istanza non ha segreti. Bottega fissa il protocollo del socket, non le fonti;
- **il valore non tocca il luogo.** Arriva al processo che l'ha chiesto, per il protocollo dello
  strumento, e basta: nessun file sotto la issue, nessuna variabile esportata nella shell, quindi
  niente nella cronologia, nei log degli strumenti o nel contesto di Claude Code. Dove si può non
  arriva nemmeno quello: ssh firma, non consegna;
- **ogni uso è un'osservazione.** Il factotum scrive in `log` chi ha chiesto che cosa, e quando;
  `secret/<nome>` dice se il segreto c'è e quante volte è stato usato. È stato del mondo, non
  termine (§7, sopra): si guarda dopo, non cambia l'ambiente;
- **un segreto può chiedere conferma.** Dichiarato `(secret "CLOUD_PROD" true)`, il factotum
  non risponde finché qualcuno fuori dal luogo non dice sì: una volta, o per la sessione. Dentro
  non c'è modo di dirlo. Così un agente può lavorare in un luogo che conosce la produzione senza
  poterla usare in silenzio: l'isolamento vero non è il bind, è chi decide. **Fatto**: `confirm`
  è un campo di `Secret` nel termine (se due luoghi dichiarano lo stesso segreto, basta che uno la
  chieda); il factotum avvisa la sessione tmux e chiede nella sua finestra, fuori dal luogo
  (`s` questa volta, `t` per la sessione, altro o un minuto di silenzio: no), una domanda alla
  volta. Dal luogo il server tmux non si raggiunge, quindi chi è dentro non può rispondersi da
  solo. Senza tmux nessuno può confermare, e il segreto resta chiuso;
- **i segreti a scadenza restano a scadenza.** Il factotum chiede alla fonte un token breve
  quando la fonte lo sa fare (un login SSO, un ruolo assunto), e non lo rinnova oltre la sessione
  del luogo. Chiudere la issue revoca tutto ciò che si può revocare.

Che cosa resta fuori, per ora:

- gli strumenti che leggono solo un file o una variabile, senza helper: si danno al lancio, come
  variabile del solo processo che li chiede (`factotum run NOME -- comando`), mai alla shell;
- la conferma lontano dal terminale (una notifica sul telefono, un'altra persona che approva):
  oggi è la finestra del factotum;
- in un luogo dentro un altro luogo (un flusso nella issue), un factotum che chiede al factotum
  di fuori: la forma è la stessa, il socket si monta di nuovo.

Il primo passo è il bisogno che c'è già: git verso un host privato dentro il luogo. **Fatto**
(`factotum.rkt`): compose chiede all'istanza il significato dei segreti dichiarati e lo scrive in
`.ponteggio/secrets` («NOME host»); `enter` apre il factotum fuori dal luogo, in una finestra tmux
sua; la porta monta la directory del socket in `/n/<issue>/factotum` e, con `GIT_CONFIG_COUNT`,
azzera gli helper di git per quegli host e mette `ponteggio credential`. Il factotum chiede al git
di fuori, cioè agli helper di sempre, e risponde solo a `get` per un host dichiarato. Provato su un
host privato con il login dell'helper di fuori assente dal luogo.

Il secondo passo è ssh, che non usa l'helper (un remote `git@…`, la firma dei commit). **Fatto**:
`secret` dice anche `{ ssh = "<chiave>"; }`, cioè `~/.ssh/<chiave>.pub`, e nel cantiere vuoto un
segreto che si chiama come una chiave (`(secret "id_ed25519" false)`) vuol dire quella chiave. Il factotum
apre un secondo socket, `agent`: un agent di confine davanti a quello di fuori, che fa vedere e
firmare solo le chiavi dichiarate (riconosciute dal blob del loro `.pub`), lascia passare
`session-bind` e rifiuta il resto (aggiungere, togliere, bloccare). Dentro, `SSH_AUTH_SOCK` porta
lì, e `~/.ssh` è un tmpfs con la configurazione, gli host noti e i `.pub` dichiarati: **nessuna
chiave privata entra nel luogo**. ssh, quando trova il `.pub` e non la privata, firma con l'agent,
quindi funzionano anche `-i ~/.ssh/<chiave>` e la firma dei commit con `user.signingkey` a un `.pub`.

Per strada: ssh controlla che i suoi file, e quelli che includono, siano dell'utente o di root, e
nel namespace utente di bwrap root diventa nobody. La porta scrive quindi una copia di
`~/.ssh/config` (spesso un link nello store) e di `/etc/ssh/ssh_config`, con gli `Include` assoluti
espansi sul posto, e monta quelle. Prima di questo passo ssh nel luogo non funzionava affatto.

Un luogo che non dichiara una chiave non ne ha: dentro, ssh non firma niente.

Il terzo passo è aws, che ha già il suo protocollo: `credential_process`. **Fatto**: `secret` dice
anche `{ aws = "<profilo>"; }`, e nel cantiere vuoto il segreto `aws-<profilo>` vuol dire quel
profilo di `~/.aws/config`. Dentro, `~/.aws/config` è un file della porta con i soli profili
dichiarati, la loro regione presa da fuori e, al posto delle chiavi, `credential_process =
ponteggio aws <profilo>`; `~/.aws/credentials` non c'è. Il factotum, sullo stesso socket di git,
chiede all'AWS CLI di fuori (`aws configure export-credentials`, che sa le chiavi, l'SSO e i ruoli)
e dà il JSON al solo processo che l'ha chiesto. Quali profili, e con che nomi, lo dice l'istanza:
bottega non ne conosce nessuno.

Il quarto è kube, e qui il factotum fa il lavoro intero. **Fatto**: `secret` dice anche `{ kube =
"<nome>"; }`, e nel cantiere vuoto il segreto `kube-<nome>` vuol dire `~/.kube/<nome>.config` (un
file per cluster) o, se non c'è, il contesto `<nome>` di `~/.kube/config`. Dentro, `~/.kube/config`
è un file della porta: per ogni kubeconfig dichiarato il cluster (server e CA, che non sono
segreti) e, al posto dell'utente, solo un plugin `exec`, `ponteggio kube <nome>`. **Nel luogo non
entra nessuna credenziale kube**: né token, né certificati client, né il comando di fuori. Il
factotum legge il kubeconfig di fuori (`kubectl config view --raw --minify --flatten`) e dà un
`ExecCredential`: se l'utente di fuori ha un `exec` (`aws eks get-token`, `kubelogin`) lo esegue
fuori, con le credenziali di fuori, quindi dentro non serve nemmeno il profilo aws; se ha un token
o un certificato, li impacchetta. Ogni richiesta di kubectl passa dal log, e `confirm` vale anche qui.

## 8. Legame con i flussi

Quando arriveranno i flussi, un flusso nato da una issue avrà questo namespace come `world/`.
Non è vero che nessuno dei due documenti debba cambiare: i due modelli d'agente sono opposti
(qui Claude Code con una shell nel luogo, lì un agente muto), e `IDEA.md` (2026-12-03), che viene
prima di entrambi, dice come si tengono insieme: un intento, i suoi permessi, un testimone fuori.

## 8a. Difetti verificati (2026-12-03), da correggere

Trovati in una revisione, provati sul codice o con il kernel. Finché non sono corretti, ciò che il
§1 e il §6 promettono («fuori non esiste niente», un mondo uguale in ogni punto) non vale del tutto.

- **Una via d'uscita.** Un repo in scrittura vede in scrittura il `.git` comune, lo stesso del
  checkout di fuori: un `.git/hooks/*` o un `core.fsmonitor` scritto dentro gira fuori, dove ci sono
  tutte le credenziali. Lo stesso per lo stato della casa che si scrive (`home-state`):
  `~/.local/share` (plugin dell'editor, le autorizzazioni di direnv) e `~/.claude` (hook). Contro
  un agente, la conferma dei segreti non tiene.
- **Un luogo, N namespace.** Ogni finestra di tmux apre la porta, cioè un bwrap nuovo con
  `--tmpfs /tmp` e `--unshare-pid`: ogni finestra ha la sua `/tmp` e non vede i processi delle altre.
- **`Distinct-paths` è vero senza lavoro.** Guarda `mnt/<nome>`, già distinti per `names-apart?`;
  i montaggi veri sono ai percorsi di sempre, e due ingressi annidati (`~/x` e `~/x/y`) passano.
- **«Qualunque» blocca l'ingresso.** Un ingresso in lettura che dichiara `(tool "agda" "")` e un
  altro con `agda 2.6`: `Lands` fallisce, perché `""` vale come la versione più bassa.
- **`Converged` confronta dichiarazioni**, non osservazioni: dice che i repo sono d'accordo, non che
  costruiscono.
- **Il namespace non è una proiezione di `term`.** `bwrap-args` lo calcola da `ponteggio.rkt`, da un
  giro sulla `HOME` con elenchi fissi e dall'ambiente; `explain` rifà in Racket il giudizio del
  kernel, e quale teorema è fallito si legge con una regex sul messaggio.
- **Il nome della issue è il nome della cartella**: sessione tmux, branch, socket e `/n/<issue>`.
  Due issue con lo stesso nome in cartelle diverse si scontrano.
- **Il server 9P del §7 non si monta senza root**: in un namespace utente `mount -t 9p` dà
  `permission denied` (provato). Resta FUSE, per esempio `9pfuse`.

## 9. Passi

1. i tipi `Environment`, `Issue` e `Namespace` in prospettiva, con i teoremi del §4;
2. a. un repo è una issue di un repo: `ponteggio.rkt` nel repo, `bottega.lib.ponteggio` ne fa
      la devShell (§6); provato su bottega stesso;
   b. una issue vera con due repo, le dichiarazioni lette dai repo, proiettata in una `devShell`
      con l'atterraggio; provato con bottega e il sito;
   c. il luogo (§3, §4): `Version` come letterale (`"1.24"`, come `Port` e `Ip`); `Place` al
      posto di `Environment` e `Issue`; un luogo scritto come valore `Place`, con le sue prove (`auto`; il `#lang ponteggio` a
      sezioni c'è stato, ed è sparito: un mondo non porta una notazione sua); la
      proiezione scelta nel luogo, non fissa in `compose`. Fatto;
3. il lock e il namespace: il ref degli ingressi diventa vero (lock, worktree in `mnt/`); l'ambiente
   vede solo i montaggi (bwrap); `term`, `landing`, `check/`, `status`. Fatto, con un `enter` minimo
   (una sessione tmux col nome della issue, ogni finestra nel luogo);
   b. la proiezione come interfaccia (§4): l'istanza `{ read, env }` legge `landing` e i flake
      dei repo, non il termine; `lib.cantiere` di default; `read` sui montaggi senza
      `ponteggio.rkt`. Fatto. Poi: un'istanza aziendale, fuori da bottega; la coerenza come
      teorema d'ingresso;
4. `ponteggio enter`: la sessione sull'ambiente. Fatto in parte: i repo ai percorsi di sempre, la
   porta che parte da dove la si apre, una finestra per repo (§6);
5. la chiusura: `Converged` e `ponteggio close`, che rifiuta finché i repo non combaciano o c'è
   lavoro non committato (§6). Fatto; `ctl close` come file verrà con il server del passo 6;
6. il server 9P per i file vivi.
