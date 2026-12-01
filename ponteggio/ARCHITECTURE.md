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

## 3. Chi dichiara che cosa

| dove | che cosa | forma |
|---|---|---|
| repo | che cosa serve al repo (strumenti, servizi, segreti per nome) | `#lang prospettiva`, un valore `Environment` |
| issue | repo, ref, lettura o scrittura, i propri vincoli («almeno go 1.27») | `#lang prospettiva`, un valore `Issue` |
| lock | i commit fissati dei ref | file generato, come `flake.lock` |
| composizione | `Issue → Namespace`: l'unificazione, l'atterraggio, i teoremi | funzione in prospettiva |
| proiezione | una `devShell` per la issue, con l'atterraggio, più il namespace | Nix e un namespace Linux (es. bubblewrap) |

I passi sono quattro: fissare i ref nel lock, leggere le dichiarazioni dei repo a quei commit,
comporre e provare, proiettare. Se una dichiarazione cambia, cambia il commit nel lock e quindi
l'ambiente: la riproducibilità viene dal lock, non dalla buona volontà.

### Come si apre oggi (passo 2b)

Una issue è una directory con la sua richiesta, `issue.rkt`, scritta a mano:

```racket
(define wants
  (request (list (checkout "bottega" "~/personal/bottega" "main" read-write)
                 (checkout "sito" "~/personal/avit-io.github.io" "main" read-write))
           (list)))                                     ; i vincoli della issue
```

`nix run github:avit-io/bottega#ponteggio -- DIR` legge il `ponteggio.rkt` di ogni repo e scrive
due file, da non modificare a mano:

- `term.rkt`: il termine della issue. Le dichiarazioni dei repo, la composizione, i teoremi
  d'ingresso provati con `auto`, `converged` e `needs`: **il luogo presentato come un repo**, con
  l'atterraggio come strumenti. Se un teorema non vale, la issue non si compone e il messaggio
  dice quale;
- `flake.nix`: `bottega.lib.ponteggio { file = ./term.rkt; }`, la stessa funzione di un repo da
  solo. Dentro la directory, `nix develop` dà l'ambiente della issue.

Uno strumento è un attributo di nixpkgs, o un pacchetto che il flake di un repo esporta (dagger
da bottega, agda da piforge attraverso il sito). Un pacchetto senza versione, come un wrapper, si
dichiara senza: `(tool "agda" (list))`, «qualunque». Il lock (passo 3) sostituirà i path con i
commit.

## 4. Abbozzo

La forma è in `ponteggio/issue.rkt`, controllata dal kernel. In breve:

```racket
; nel repo: che cosa gli serve. Una versione è una sequenza di naturali.
(define api
  (environment (list (tool "go" (list 1 22)) (tool "golangci-lint" (list 1 61)))   ; strumenti
               (list (service "postgres" 5432))                              ; servizi
               (list (secret "DB_PASSWORD"))))                               ; segreti: solo il nome

; nella issue: quali repo, come, e i vincoli propri della issue
(define example
  (issue (list (repo "api" "main" read-write api)      ; scrittura: «almeno» la sua versione
               (repo "web" "main" read-only web))      ; lettura: «esattamente» la sua versione
         (list (tool "go" (list 1 24)))))                 ; la issue: almeno go 1.24
```

Il tipo d'accesso decide il vincolo: chi si può scrivere può salire, chi si legge no. Teoremi:

- all'ingresso: nessun percorso montato due volte; le porte dei servizi non collidono;
  l'unificazione non è ⊥ (`Lands`): nessun repo in lettura è sotto l'atterraggio;
- alla chiusura: ogni repo in scrittura dichiara esattamente l'atterraggio (`Converged`);
- i segreti compaiono solo come nomi: non è un teorema, è la forma del dato.

## 5. Che cosa resta fuori, per ora

- le versioni che non sono numeri (`rc`, `beta`, un commit): per ora una versione è una sequenza
  di naturali, e l'ordine è quello lessicografico;
- i servizi (database e simili): dichiarati, ma come si avviano si decide alla proiezione;
- i repo che non si possono modificare: la loro dichiarazione sta in un catalogo fuori dal repo.
  Il catalogo dei repo di lavoro vive in uno spazio di lavoro, **non in bottega**, che è pubblico;
- i segreti: nell'ambiente entrano solo i nomi; da dove vengono i valori lo decide la proiezione.

## 6. Entrare, lavorare, uscire

Lavorare su una issue è entrare in una directory, come oggi si entra in quella di un repo. La
differenza non si vede dal comando: si vede da che cosa c'è dentro.

- **Entrare** è trovarsi nel luogo: la radice della issue, con i repo sotto `mnt/` e l'ambiente
  d'atterraggio. Non c'è un secondo modo di entrare né un modo di stare in una parte sola della
  issue. Se si lavora con tmux, la issue è una sessione, come oggi lo è un repo.
- **Dentro** non c'è niente che non venga da `term`: gli strumenti sono quelli d'atterraggio, i
  repo quelli montati, e fuori, per chi è dentro, non esiste niente. Una persona e Claude Code
  entrano allo stesso modo e trovano lo stesso mondo: l'isolamento non è una regola che l'agente
  rispetta, è il luogo in cui si trova.
- **Uscire** è chiudere la issue, e chiudere chiede la convergenza (§2). Se un repo in scrittura
  non dichiara ancora l'atterraggio, o ha lavoro non committato, la issue non si chiude: lo dice
  `check/`, e il lavoro non si perde come effetto collaterale.

Rientrare in una issue aperta ritrova lo stesso luogo, non ne monta un altro: il luogo è `term`
più `lock`, e finché non cambiano è lo stesso.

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
  mnt/<repo>/     i repo, in lettura o in scrittura secondo la issue
  landing         le versioni d'atterraggio, una per strumento
  svc/<name>/     status, port, log, ctl (start | stop), come /proc/n/ctl
  secret/<name>   alla factotum: dice solo se il segreto c'è, il valore non si legge mai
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
  Qui il valore arriva al processo come variabile d'ambiente al lancio, nessun file lo contiene;
- **`svc/` e `sessions/`** seguono lo stesso modello, ciascuno con il suo `ctl`;
- più avanti, `net/` per dichiarare le aperture di rete.

Si realizza per gradi:

1. **file generati alla composizione** e un comando `ponteggio ctl`: bastano per `term`, `lock`,
   `check/` e `status`;
2. **un server** quando servono file vivi (`svc/*/status`, `sessions/`): Linux monta 9P
   (`mount -t 9p`), quindi un piccolo server 9P in Racket, senza FUSE. Non ancora provato.

## 8. Legame con i flussi

Quando arriveranno i flussi, un flusso nato da una issue avrà questo namespace come `world/`.
Nessuno dei due documenti deve cambiare per questo: i flussi descrivono chi lavora e come, gli
ambienti descrivono dove.

## 9. Passi

1. i tipi `Environment`, `Issue` e `Namespace` in prospettiva, con i teoremi del §4;
2. a. un repo è una issue di un repo: `ponteggio.rkt` nel repo, `bottega.lib.ponteggio` ne fa
      la devShell (§6); provato su bottega stesso;
   b. una issue vera con due repo, le dichiarazioni lette dai repo, proiettata in una `devShell`
      con l'atterraggio (§3, «Come si apre oggi»); provato con bottega e il sito;
3. il lock e il namespace: l'ambiente vede solo i montaggi; `term` e i file generati del §7;
4. `ponteggio enter`: la sessione sull'ambiente;
5. la chiusura: `Converged` e `ctl close`, che rifiuta finché i repo non combaciano;
6. il server 9P per i file vivi.
