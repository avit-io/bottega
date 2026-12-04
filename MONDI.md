# I mondi come tagli: si descrive, non si dice come

Stato: **proposta** (2026-12-04). Le prove girano (§7), con `export` e il `want` comune; il resto è
da fare. I principi che ne
seguono sono in `PRINCIPLES.md`, M1–M6, con i debiti di ciò che c'è oggi. Unisce `IDEA.md` e
`bottegaos/ARCHITECTURE.md`, non li sostituisce.

§12 tiene le decisioni del 2026-12-04 su ciò che un intento produce e su come i mondi si parlano.
Sono frasi decise, non codice; §1–§11 non sono ancora allineati, e dove li contraddice vale §12.

## 1. In una frase

> **Si scrive solo che cosa si vuole. Il come non lo scrive nessuno: lo ricava un mondo. Bottega
> non sa farlo in generale, e non ci prova: un mondo è un linguaggio ristretto, tagliato in modo
> che realizzare ciò che descrive sia sempre possibile. Scrivere un'app è scegliere in quali mondi
> descriverla.**

Non è completare un buco quando il tipo è abbastanza stretto: quella è una ricerca, può fallire, e
sceglie di nascosto. Qui non si decide niente: un realizzatore è una funzione, da un dato a un
piano. Il paragone giusto è Nix: l'ordine di build non si scrive, e il builder resta uno script.

**Il taglio è sull'ordine e sul controllo, non sulle foglie.** Chi descrive non scrive `then`,
`bind` e `branch`. Ciò che una foglia esegue (un `Proc`, un `with-exec`) resta scritto da qualcuno,
dentro un mondo. E non c'è la garanzia di SQL, dove il piano scelto equivale alla domanda: il piano
ha le proprietà d'ordine che si provano, e che lo stato valga lo si osserva (§2).

## 2. Che cos'è un mondo

Oggi (L5, B2) un mondo porta descrizioni, righe di `Req` e un gestore. Ne porterebbe quattro:

1. **un linguaggio di descrizioni**: un tipo di bottega in cui l'ordine e il controllo non si
   possono dire;
2. **un realizzatore**: una funzione totale, scritta in bottega, da una descrizione a un piano;
3. **la riflessione**: leggere il mondo vivo come descrizione, per dire che cosa manca;
4. **il grado** (§3): quanto il sistema garantisce di ciò che il mondo fa.

Chi usa un mondo vede solo le descrizioni, le domande e `want`: ciò con cui il mondo è fatto (i
costruttori del piano, i comandi) non è nel suo scope (M6). Il come si scrive solo dentro un mondo,
cioè in una cartella `lib`: un posto solo, che si vede dal percorso. La protezione vale verso chi
usa un mondo, non verso chi ne scrive uno: un mondo che espone `(sh String)` si può scrivere, e
riapre tutto. Non lo impedisce niente; lo si vede, perché è un file in una `lib` e non una riga in
mezzo a una descrizione.

Bottega resta tre cose: il linguaggio con cui si calcolano le descrizioni, la logica con cui se ne
provano le proprietà, il kernel che controlla. Le funzioni scritte (`++`, `map`, `histories`) non
sono un vecchio stile che sopravvive: calcolano descrizioni, come le funzioni di Nix calcolano
derivazioni. Non dicono mai come si esegue qualcosa.

`Cmd` non sparisce, cambia posto: non è più ciò che si scrive, è ciò che un realizzatore produce.
`,plan` diventa l'`EXPLAIN` di SQL: mostra il come scelto. Le storie e `Precedes` restano, come
proprietà di ciò che un realizzatore produce.

**L'adeguatezza non è un teorema.** Che dopo aver realizzato lo stato valga davvero lo dice il
mondo, non bottega. Si può riosservare alla fine, e fallire se non vale: è la regola di `IDEA.md`,
«finito è ciò che il testimone ha visto». I teoremi restano sulla struttura del piano.

## 3. Tre gradi

Il taglio non è sì o no. Un programma che esiste (vim, kubectl) non si descrive: se ne descrive il
bordo, che cosa gli si dà e che cosa si osserva dopo.

| grado | che cosa garantisce il sistema | esempi |
|---|---|---|
| **descritto** | il come lo ricava il mondo; le proprietà sono teoremi | prospettiva, `Machine`, le prove del §7 |
| **osservato** | il mezzo è opaco, ma dichiara che cosa stabilisce, e lo si verifica dopo | `kubectl apply`, `docker push` |
| **confinato** | niente sull'effetto: vale solo il permesso | vim, un browser |

Vim «avviato e basta» è il terzo grado: un passo che apre una scatola nera con un permesso stretto
(il `Grant` di `IDEA.md`) e risponde con ciò che si osserva alla chiusura. La forma c'è già: è
`open` di affresco, «anche una persona è un mondo» (B2). Il tipo di un piano deve dire quanta parte
di sé è descritta e quanta è solo confinata.

## 4. I mondi, definiti

| mondo | si descrive | realizza | si osserva | grado |
|---|---|---|---|---|
| **prospettiva** | un modello e i suoi ambienti | una proiezione pura; Nix costruisce i file | rileggendo con la stessa regola (B4) | descritto, per intero |
| **disegno** | un artefatto, e dove deve trovarsi | Dagger; l'ordine dalle dipendenze, non da `then` | la cache per contenuto; il registro, il cluster | descritto il costruire, osservato il consegnare |
| **affresco** | un processo che dialoga con una persona | il runtime, nel browser o nel terminale | lo stato come termine, il risultato | descritto |
| **BottegaOS** | la macchina | NixOS e systemd | `reflect` | descritto |
| **ponteggio** | che cosa un lavoro può vedere e toccare | bwrap | — | è ciò che dà senso a «confinato» |
| **i processi** | un'invocazione (`Proc`) | il sistema operativo | l'esito, e ciò che cambia intorno | confinato, o osservato |

- **Prospettiva** è il mondo in cui realizzare è proiettare. Resta com'è, ed è il modello degli altri.
- **Disegno** è il mondo di ciò che si costruisce e si consegna. `Container` e `Directory` sono già
  descrizioni; una pipeline con `then` è un come, e diventa artefatti con le loro dipendenze.
- **Affresco** è il mondo di ciò che dialoga con una persona. Un `Program` è già una descrizione
  completa e totale di un processo. Cambia la vista: che cosa si offre, non con quali tag.
- **Banco non è un mondo: sono due cose con un nome solo.** Il banco di lavoro è il posto da cui si
  parla a tutti i mondi, con tre gesti: chiedere, volere, guardare il piano. Uscire dal modello è un
  quarto gesto, solo lì, un atto alla volta (M6). Il mondo dei processi
  (`exec`, `into`), che oggi vive dentro banco, è il bordo con ciò che non è descritto. Separati,
  i comandi sono un mondo tra gli altri, e il meno garantito.

I mondi descritti si realizzano chiamando mondi più bassi. In fondo c'è sempre il mondo dei
processi, dentro un permesso di ponteggio.

## 5. La composizione

È quella di oggi (L4, B6), un livello sopra. Una descrizione di un mondo può contenere, come
valore, una descrizione di un altro; il realizzatore non la interpreta, emette una richiesta, e
`apply` la passa al mondo a cui appartiene. Il piano che esce è composito, e nessuno l'ha scritto.

Comporre non costa niente perché non c'è niente da decidere: i mondi si annidano e si passano
valori, una descrizione è un dato finito, e ogni realizzatore è una funzione totale sulla sua parte. Una
proprietà che attraversa i mondi si enuncia sul piano composito, dove le storie sono definite per
ogni riga della tabella.

## 6. Che cosa cambia

| pezzo | cambia? | che cosa |
|---|---|---|
| moduli | sì | *fatto il meccanismo*: `(export …)`, in `bottega/check.rkt`, fuori dal kernel (§7). È una scelta del modulo: chi non ha un `export` mostra tutto ciò che vede, come prima. Resta da darne uno a ogni libreria, e allora invertire la regola |
| nucleo | no | un debito già scritto diventa urgente: decisioni che dicano perché falliscono, non solo ⊥. Gli alberi (ricorsione mutua) no: servono ai teoremi per ogni descrizione di un mondo, e `auto` su ogni descrizione scritta basta (§7) |
| `Cmd`, `apply`, storie | poco | restano, come uscita dei realizzatori; serve un costruttore per ciò che è indipendente |
| gestori Racket | no | restano le foglie |
| `PRINCIPLES.md` | sì | *fatto*: M1–M6, e i rimandi in B1, B2, B7 e L5. B1 resta vero: un realizzatore è una funzione di bottega, quindi il piano lo calcola ancora `eval` |
| banco, il prompt | poco | la riga resta un termine; `,plan` resta |
| banco, il vocabolario | molto | `posix.rkt` passa da vocabolario di base a «fuori dal modello»; gli script del cookbook si riscrivono |
| disegno | molto | *fatto* (§7): `dagger`, `files`, `release`, `go` e `aws` esportano, e le ricette non vedono `with-exec`, `publish`, `branch`. Restano `git` e `argocd`, che nessuna ricetta usa |
| prospettiva | no | — |
| affresco | medio | la vista |
| ponteggio, BottegaOS, `IDEA.md`, flussi | vanno già lì | `Goal` è lo stato voluto, il testimone è l'osservazione, `Grant` è il confinamento |

Da aggiungere al substrato:

- **un solo `want`, come c'è un solo piano**, altrimenti ogni mondo inventa il suo. Un mondo è un
  valore: come si osserva, come si ottiene. *Fatto* (§7, `bottega/lib/want.rkt`): la prova di
  `bottegaos/ARCHITECTURE.md` §4 toglieva ai teoremi le richieste tipate perché descriveva le
  richieste come dato comune; qui `Req` resta aperta, e i teoremi le vedono. Il mondo si passa a
  mano, `(want files casa)`, e per ora ci passano i file e git;
- **i gradi**, come proposizione sulle storie di un piano, al modo di `Precedes`, non come indice
  di `Cmd`: l'indice tocca ogni firma e ogni `extend`, e una funzione «grado» su `Req` aperta
  non si estende per mondo. Da fare quando il `Grant` di `IDEA.md` la consuma;
- **riosservare alla fine**, come parte di `want`. *Provato* (§7).

## 7. Le prove, che girano

Due stanno ancora nel cookbook, `cookbook/mondi/` (i mondi in `lib/`, le descrizioni accanto,
`tests/mondi.rkt`). La terza non è più una prova: è il cookbook di disegno, riscritto. Una sola
cosa tocca bottega: `export`, in `bottega/check.rkt`, fuori dal kernel.

**`cookbook/mondi/lib/consegna.rkt`: l'ordine non si scrive.** Un bersaglio ha un nome, ciò che lo
produce e ciò di cui ha bisogno. L'ordine lo ricava, a giri, `bottega/lib/order.rkt`, che è di
tutti i mondi. `shop.rkt` scrive i bersagli al contrario:

```racket
(define shop
  (delivery (list (target "deploy" (kubectl "apply" "-f" "k8s/") (list "test" "image"))
                  (target "image"  (docker "push" "registry.example.com/shop-api:1") (list))
                  (target "test"   (go "test" "./...") (list)))))
```

```
❯ ,plan (deliver shop)
(then (run (docker "push" "registry.example.com/shop-api:1"))
      (then (run (go "test" "./..."))
            (then (run (kubectl "apply" "-f" "k8s/")) skip)))
```

`Precedes` del test e del push sull'apply li prova `auto`, su un piano che nessuno ha scritto. Un
ciclo, o un bisogno che nessuno produce, non è una `Delivery`: la riga è rifiutata prima di ogni
passo, e l'errore dice quale bersaglio non trova posto e quali sì:
`no proof of (Holds (placed? (:: "test" nil)) "deploy")`.

**`bottega/lib/want.rkt`: chiedere e volere, una volta.** Un mondo
è un valore, `(World D)`: come si chiede se una descrizione vale già, e come la si ottiene. `want`
e `missing-of` sono scritti una volta per tutti i mondi; `want` fa ciò che manca e poi riosserva
tutto, e fallisce se qualcosa non vale. Il mondo dei file (`banco/lib/files.rkt`) porta solo le sue due funzioni:

```racket
❯ (define casa (list (dir "note") (file "note/oggi.txt" "scrivere a Vasari") (gone "vecchio")))
❯ (missing-of files casa)  ; chiedere: non tocca niente
(list (dir "note") (file "note/oggi.txt" "scrivere a Vasari") (gone "vecchio")) : (List Files)
❯ (want files casa)        ; volere
❯ (missing-of files casa)
nil : (List Files)
❯ (want files casa)        ; di nuovo: è già così, non fa niente
```

Il dubbio del §6 è sciolto: `Req` resta aperta, il mondo-valore porta solo funzioni verso `Cmd`, e
un teorema vede ancora le richieste tipate attraverso `want` (`asked-first`, in `tests/mondi.rkt`: ogni
`mkdir` viene dopo che si è chiesto se la directory c'è).

**`disegno/lib/release.rkt`: il cookbook di disegno, descritto.** Le ricette da 01 a 10 non
scrivono più `then`, `branch`, `begin`, `overlay`, `publish` o `with-exec`: dicono bersagli, ciò
che vogliono o ciò che deve rispondere sì, e di che cosa hanno bisogno. La 08, scritta alla rinfusa:

```racket
(define (rilascio src)
  (release (list (target "prod"     (made (deployed "prod")) (list "risponde"))
                 (target "risponde" (gate answering (list)) (list "staging"))
                 (target "staging"  (made (deployed "staging")) (list "test"))
                 (target "test"     (gate (has-go-mod src)
                                          (list (dir-at "out" (with-file empty /RIFIUTATO "il test non è passato\n"))))
                         (list)))))
```

Sette piani su otto sono gli stessi di prima, byte per byte (`tests/golden`), e i teoremi delle
ricette li prova `auto` come prima, per ogni sorgente. Cambia la 03: la sua immagine ora contiene
il binario della 02, compilato con la cache dei moduli, perché «il binario di un sorgente Go» è
scritto una volta. Il come sta in tre posti:

- `disegno/lib/go.rkt`: quale immagine e quali comandi fanno un binario, un controllo, un'immagine
  che lo serve (il posto di `buildGoModule` in nixpkgs);
- `disegno/lib/aws.rkt`: che cosa si vuole su un account (`synced`, `parameter-at`) e che cosa
  deve rispondere sì (`s3-including`, `parameter-being`);
- `cookbook/lib/environments.rkt`: gli ambienti della ricetta 08, un mondo scritto da chi usa
  disegno, nella sua cartella `lib`.

**`banco/lib/git.rkt`: un mondo per git.** Chiedere risponde con termini, letti dal testo di git in
bottega, una volta: `changes` è una `(List Change)`, `current-branch` una stringa, `(history 5)`
una `(List Commit)`. Volere è il `want` comune: `staged`, `committed`, `on`, `pushed` sono stati
del mondo `repo`.

```racket
❯ changes
(list (change #:index "?" #:tree "?" #:path "a.txt")) : (List Change)
❯ (want repo (list (staged "a.txt") (committed "the first")))
❯ changes
nil : (List Change)
❯ (want repo (list (staged "a.txt") (committed "again")))    ; è già così: nessun commit
```

Per leggere il testo è bastata una primitiva generica nel nucleo, `groups` (ciò che i gruppi di
un'espressione regolare hanno preso): nessun lettore di git in Racket. Il mondo è nel vocabolario
del prompt di banco.

**`banco/lib/files.rkt`: il mondo dei file.** È la prova «luogo», promossa: `current-directory`,
`(entries ".")` e `(text "f")` rispondono con termini; `dir`, `file` e `gone` sono stati del mondo
`files`. Un file c'è con esattamente il suo testo.

**Il prompt descrive.** Il prompt interattivo di banco vede ciò che ogni mondo esporta, e basta:
`then`, `bind`, `for-each`, `exec` sono `unknown name`, anche dopo `(require bottega/lib/plan)`.
Una riga che è la descrizione di un processo, `(git "status")`, la mostra e non la esegue, in ogni
sessione; eseguirla si dice, `(run (git "status"))`, ed è il solo nome in più che il prompt ha.

```racket
❯ current-branch
"main" : String
❯ (want files (list (dir "note") (file "note/oggi.txt" "scrivere a Vasari\n")))
❯ (git "status" "-sb")
(git "status" "-sb") : Proc
❯ (run (git "status" "-sb"))
## main...origin/main
❯ (then (run (echo "a")) (run (echo "b")))
✗ unknown name: then
```

**Un file descrive.** Uno script (`banco f`), l'init della casa e la sessione salvata vedono ciò
che vede il prompt, senza `run` (deciso, 2026-12-04): domande, stati voluti, definizioni. `run` si
può scrivere solo dopo che l'init è stato letto, al prompt. La sessione salvata tiene un atto detto
come commento, e rieseguirla non lo riesegue. Il cookbook di banco è riscritto così: dieci script
di descrizioni e due mondi in `cookbook/banco/lib` (`conta.rkt`, con `glob`, `bind` ed `each`;
`pacchetto.rkt`, con `read-as` e `or-else`).

Riscrivendolo è uscito un altro caso della regola sull'identità: `read-as` nominava il costruttore
del record nello scope di chi esegue il piano, e un mondo che non lo esporta non leggeva il proprio
JSON. Ora il lettore nomina i costruttori per identità e controlla contro il tipo, non il suo nome.

**`export`: chi descrive non vede il come (M6).** Un mondo dice che cosa mostra:
`(export Target target Release release realize …)`. Chi lo richiede da fuori vede solo quei nomi;
chi fa mondi vede tutto. `disegno/lib/dagger`, `files`, `release`, `go` e `aws` esportano, e le
ricette richiedono quelli: una che scrive `then`, `branch`, `overlay`, `with-exec` o `s3-sync` è
rifiutata, `unknown name: then`.

- *I campi di un tipo si esportano sul tipo.* `(from c "alpine")` è `Container.from`, scelto dal
  tipo di `c`. Il mondo dice quali campi sono vocabolario, una volta:
  `(export (Container from with-workdir with-entrypoint …))` mostra il tipo e quei campi, non
  `Container.with-exec`.
- *Chi fa mondi lo dice il posto, o chi lancia.* Un file in una cartella `lib` è dalla parte di
  chi fa mondi. Per ciò che non è un file in un posto lo dice chi lancia il controllo
  (`makes-worlds`): i test di disegno, che provano che un piano sbagliato è rifiutato, e il prompt
  di banco, che oggi vede il come di ogni mondo. Vale per ciò che è lanciato, non per ciò che
  quello richiede.

**Che cosa hanno misurato.**

- *Quanto controllo resta nelle descrizioni.* Uno: il cancello. `(gate c no)` dice che cosa fare
  se `c` risponde no, al posto di tutto ciò che segue: è ciò che resta di `branch`. La sequenza e
  l'annidamento vengono dai bisogni; `bind` e i cicli non ci sono. Per tutte le ricette di disegno
  un tipo solo è bastato, e dalla prima prova (tre ricette) all'ultima non ha preso un costruttore.
  Nessuna ricetta di disegno, però, dipende da una risposta (§9): lì il tipo non è stato messo alla
  prova.
- *Quanto costa una foglia nuova.* Una funzione nella sua libreria. `Want` e `Check` sono opachi
  per chi descrive: una libreria ne fa uno da una richiesta del suo mondo, `(wanted (s3-sync …))`,
  ed esporta la funzione. `release.rkt` non conosce AWS. (La prima prova li aveva chiusi, e S3 era
  entrato toccando il mondo.)
- *Che cosa si perde.* La ricetta 02 insegnava a scrivere un container con i suoi comandi; ora
  dice una riga, e il container sta in `disegno/lib/go.rkt`. Il cookbook parla a chi descrive:
  come si scrive un mondo non lo insegna più nessuna ricetta, tranne `cookbook/lib/environments.rkt`.
- *Lo scope faceva due mestieri.* Diceva che cosa si può scrivere e che cosa il controllo sa, e
  `export` tagliava tutti e due. Due sintomi: `auto` confutava con i costruttori che vedeva chi
  scriveva (la 07 richiedeva `bottega/lib/paths` solo per questo), e la prova che i bersagli
  trovano posto andava scritta, un `auto` in fondo a ogni descrizione. La regola: **lo scope
  riguarda ciò che si scrive; ciò che completa quello che è scritto lavora per identità**, come
  già le coercioni e le chiavi dei gestori. Ora `auto` nomina i costruttori per identità, e dove è
  attesa una descrizione le prove che le mancano le dà il controllo, come già per un letterale.
  Il nome corto di un campo, invece, è una cosa che si scrive: è giusto che lo governi lo scope,
  e bastava poterlo dire sul tipo.

**Dove le prove non sono ancora l'idea.**

- Una libreria che non esporta non mostra niente a chi descrive (`disegno/lib/git`, `argocd`,
  `engine`): la regola è invertita, e una libreria pura dice `(export all-defined)`.
- I test di banco che provano i teoremi sui piani girano dalla parte di chi fa mondi: lì `then` si
  scrive. Ciò che della casa usa `bind` (un `prompt-line` suo) sta in una cartella `lib` della casa.
- Al prompt una risposta non si può lavorare con le funzioni del linguaggio: `(entries ".")` dà
  una lista, e per filtrarla serve un mondo che offra la domanda già fatta. È un buco di design
  (§9), non un debito di codice: mostrare `fmap` lo chiuderebbe facendo affiorare il piano.
- Le foglie di consegna sono processi (`does` è un `Proc`), e in release `applied` è un atto, non
  uno stato: lì il che cosa riguarda solo l'ordine.
- Consegna e release non osservano: rifanno tutto. Da `want` passano i file e git.
- Un cancello che risponde no ferma anche i bersagli che non ne avevano bisogno.
- Ciò che è indipendente esce nello stesso giro, ma il piano lo mette in fila.
- Un `want` che riosserva e fallisce non dice quale descrizione non vale.
- I teoremi d'ordine sono provati per ogni sorgente di una descrizione, non per ogni descrizione
  di un mondo. Per l'uso basta: una descrizione si controlla quando la si scrive.

## 8. Nix, Linux e ciò che esiste

Non è un sistema operativo nuovo. Linux, systemd e NixOS stanno sotto e non cambiano.

- **Nix è già un mondo descritto, e il più riuscito.** Si descrive una derivazione o una macchina,
  l'ordine non si scrive, lo store dice che cosa c'è già, e il cambio di generazione è atomico.
  Per i pacchetti e per la macchina il realizzatore è lui: bottega calcola la descrizione e la
  prova (`Machine`, `Place`), Nix la realizza. La regola resta quella di oggi: niente IFD, un file
  versionato e un test che lo prova aggiornato (`machine.json`).
- **Ciò che Nix ha e gli altri mondi no** è l'atomicità. Un `want` sui file che fallisce a metà
  lascia uno stato intermedio. Dove serve, il mondo va costruito sopra Nix o deve dirlo.
- **Due velocità.** Al prompt una descrizione si controlla e si realizza in secondi. Ciò che deve
  restare sulla macchina passa da Nix, e `nixos-rebuild` resta il collo di bottiglia già scritto.
- **Il software che esiste è il mondo dei processi.** Niente da riscrivere: si lancia, si confina,
  e ciò che risponde si decodifica al bordo (B4, B8). I due modi di far rispettare un permesso
  restano distinti: una descrizione non può dire ciò che il suo mondo non ammette; un binario è
  limitato dal namespace (bwrap, le opzioni di systemd) e da nient'altro.
- **Il terminale e il browser restano.** La shell di login resta POSIX (`session.nix`).
- Limiti di oggi: il flake è solo `x86_64-linux`, e la proiezione della macchina chiede NixOS.

## 9. Che cosa può farla fallire

- **Il come che resta raggiungibile.** È il rischio più vicino. Il meccanismo c'è (`export`, §7),
  ma le librerie di oggi non lo usano: chi richiede `disegno/lib/dagger` vede `then`, e al prompt
  di banco `exec` è nello scope. Finché è così uno può usare banco come prima, e la descrizione è
  una scelta di stile. M6 dice che non deve essere possibile per chi usa un mondo; per chi ne
  scrive uno il come è il suo mestiere, e ciò che lo tiene a bada è che sta in un posto solo (§2).
  Deciso (2026-12-04): l'uscita dal modello vale solo al prompt, un atto alla volta, mai in un
  file. Con pochi mondi il banco serve a poco: è il prezzo, e spinge a scriverli.
- **Lavorare su una risposta, al prompt.** La seconda idea di banco è che il risultato è un dato e
  ci si lavora con le funzioni del linguaggio. Chi descrive oggi non può: la risposta sta dentro
  un piano, e ciò che la trasforma (`fmap`) è del piano. Va data a chi descrive una cosa sua: non
  si chiude mostrando il motore. Deciso (2026-12-04): non era un buco delle domande di banco, e la
  risposta è in §12 (un insaturo è una funzione).
- **Ciò che si vuole dipende da una risposta.** È il limite più serio. «Conta le righe di ogni
  file `.go`» e «leggi `package.json` e di' la versione» (gli script 06 e 09 di banco) sono un
  `bind` su un dato: senza `bind`, chi descrive non li scrive. O c'è un mondo per quella forma, o
  è un atto confinato. È lo stesso limite dell'IFD in Nix, e la stessa risposta. Con §12 si scrive,
  come funzione del fatto: i teoremi valgono per ogni valore del parametro.
- **Il controllo che rientra dalle descrizioni.** Un tipo di descrizioni può crescere un
  costruttore alla volta fino a essere `Cmd` con un altro nome. Release ne ha uno, il cancello
  (§7), e il cookbook di disegno non ne ha chiesti altri; è da tenere d'occhio a ogni ricetta che
  non entra.
- **Leggere ciò che il mondo risponde.** La riflessione di un mondo come git legge testo. Con
  `groups` il lettore si scrive in bottega, nel mondo; resta fragile quanto il testo che legge
  (un rename in `git status` è una riga sola, e il mondo lo dice).

- **Il costo dei mondi.** Luogo sono quaranta righe; un mondo per git è un progetto. Finché mancano,
  quasi tutto passa dal grado confinato e l'idea non si vede.
- **La via di fuga comoda.** Se `exec` resta più facile di un mondo, nessuno scrive mondi: è ciò
  che è successo al web.
- **Gli atti senza stato**: mandare una mail, riavviare un servizio.
- **Le corse.** Tra osservare e agire il mondo può cambiare.
- **Il come non sparisce, si concentra.** Lo scrive chi fa un mondo. Ogni genere nuovo di app
  chiede che qualcuno abbia fatto il suo.

## 10. L'ordine

È quello di `PRINCIPLES.md`, passi 8–14.
1. Nascondere il come. *Fatto* per disegno e per banco (prompt, script, init): `export`, `makes-worlds`, le
   librerie, i due cookbook.
2. Il `want` comune. *Fatto* (`bottega/lib/want.rkt`); restano consegna e release, che non osservano.
3. Smontare una stringa. *Fatto quanto serviva*: `groups`. I lettori dei letterali restano nel nucleo.
4. Un mondo per git. *Fatto*: `banco/lib/git.rkt`, e con lui `banco/lib/files.rkt`. Il prompt non
   vede più `exec`: se il banco si usa davvero lo dice l'uso, da adesso.
5. Disegno come stati voluti: il caso reale più grande che c'è già. *Fatto* per il cookbook.
6. Vim come primo caso confinato, insieme al `Grant` e ai gradi.
7. Affresco: la vista, e il terminale. Compatibile, ma non è il cuore.

## 11. Che cosa non è

- non è sintesi di programmi: nessuna ricerca, nessun buco riempito di nascosto;
- non è un sostituto di ciò che esiste: lo confina e lo osserva;
- non è un linguaggio nuovo: è `#lang bottega`, con un contratto più largo per i mondi.

## 12. Intenti che producono, e mondi che si parlano

Stato: **deciso nelle frasi** (2026-12-04), niente nel codice. Ogni frase in grassetto è stata
decisa una alla volta; sotto ognuna stanno i meccanismi che chiede e i dubbi che restano.

**Da dove nasce.** Il buco di §9, «lavorare su una risposta, al prompt», non era delle domande di
banco. L2 era soddisfatto al livello del piano: tutti i suoi esempi parlano di passi. M6 ha tolto
quel livello a chi descrive, e al livello degli intenti non c'era niente al suo posto: i mondi
emergono, e lì non si parlano. La causa è nei tipi. Il checker di prima diceva che cosa un passo
produce (la `A` di `Cmd A`); quello di oggi dice solo di chi è una descrizione. `want` rende `⊤`,
`Want` e `Check` avvolgono un piano, i bisogni di un bersaglio sono `(List String)`, e tra un mondo
e l'altro passano percorsi scritti a mano.

**Tre regole, perché l'omoiconicità valga anche tra i mondi.**

1. Ciò che un mondo produce è denotato dal termine che lo descrive, mai da una maniglia. Stesso
   termine, stessa cosa.
2. Il piano resta un termine calcolato da `eval`. Ciò che compone i mondi è una libreria di
   bottega, non un pezzo dell'esecutore. Un'eccezione sola, e detta: riempire i parametri di una
   funzione (§12.3) è un atto di chi lancia, come oggi per `main`; ciò che ne esce è un piano
   che `,plan` mostra.
3. Niente scatole opache. Una `λ` dentro un termine va bene: si stampa e si rilegge.

E una sulla forma: **la riga è quella che si direbbe; il design sta nei tipi delle parole.**
`(deliver (dir-at "bin" (binary (host "hello"))))` è chiara perché ogni parola dice una cosa e
nessun mondo è passato a mano (B6). `(want repo (list …))` no. Se per comporre due mondi serve
sulla riga una parola che non è di nessuno dei due, è sbagliato un tipo.

### 12.1 Che cosa produce un intento

**Una descrizione satura ha come tipo il tipo della cosa fatta.** Non `Want`, non il nome del
mondo, non `⊤`. `dir-at` produce una directory sull'host, `image-at` un'immagine pubblicata,
`committed` un commit. In disegno la struttura c'è già (`Obj`, con il genere della cosa) e si
perde in due punti: tutti gli effetti hanno un genere solo, `export`, e `Want` avvolge un piano.

**Una descrizione con un indicale è insatura, e non denota** (Frege). «Adesso», «qui», «l'ultimo»
sono posti vuoti che riempie il mondo: `(host "hello")` è la directory com'è adesso, `(staged "f")`
il file com'è adesso, `(from "golang:1.25-alpine")` un tag che si muove, `(committed "m")` ciò che
è in stage adesso sul commit di adesso. La satura un'osservazione del suo mondo. È il termine
saturo che ha un'identità, ed è lui che `,plan` mostra. La sessione resta la riga scritta, come
vuole la regola di banco: rieseguirla è la stessa intenzione, e richiede. Il saturo lo tiene
accanto, come già tiene un atto detto. Per le immagini la nozione c'è già: `pinned?`. Un termine si satura una volta sola per realizzazione: il test e la build
vedono lo stesso sorgente.

**Il criterio per dire «saturo» è l'idempotenza:** realizzata due volte, la seconda non fa niente,
qualunque cosa sia successa nel frattempo al resto del mondo. Se tra il saturare e il fare il mondo
cambia sotto, la realizzazione si rifiuta: sono «le corse» di §9.

**Ogni mondo scrive i suoi assiomi:** ciò che dà per fisso senza osservarlo. Per git l'autore e
l'ora; per Dagger che un digest sia un contenuto solo; per l'host che nessun altro scriva mentre si
realizza. Non si può saturare tutto, e le garanzie valgono sotto ciò che è scritto (`IDEA.md` §5).

**Ogni bisogno è un argomento: una cosa, o un'evidenza. L'ordine senza ragione non si può
scrivere.** B ha bisogno di A perché usa ciò che A ha fatto, o perché conta sul fatto che A abbia
risposto sì. Nel secondo caso A produce un'evidenza: una cosa fatta osservando, il cui tipo porta
il termine di ciò che è stato osservato. Non è una proposizione (vale per la realizzazione che l'ha
vista, non diventa un assioma) e chi descrive non la fabbrica: ne scrive la descrizione. Un «B dopo
A» senza l'una né l'altra ragione è ordine per decreto, cioè un come. I nomi dei bersagli diventano
variabili, e l'ordine è la forma del termine:

```racket
(let* ((test    (passed (has-go-mod src)))
       (staging (deployed "staging" test))
       (ok      (passed (answering staging))))
  (deployed "prod" ok))
```

- Spariscono le liste di bisogni e la prova `Placed`: un nome che non c'è è un `unknown name`, e
  un ciclo non si può scrivere.
- Un cancello che risponde no ferma solo chi ha preso la sua evidenza (era un difetto di §7).
- `gone` non è un'eccezione: produce l'evidenza che la cosa non c'è. Ogni descrizione produce
  almeno l'evidenza che vale.
- Git prende la forma annidata: `(deliver (pushed (committed "fix" (staged "api/pay.go"))))`. Non
  si fa un commit senza qualcosa in stage né un push senza un commit, e lo dice il tipo.

Dubbi: quanto dura un'evidenza (qui: la realizzazione; `IDEA.md` §7 lo tiene aperto); si perde lo
scrivere i bersagli alla rinfusa.

### 12.2 Mondi, vocabolari, e che cosa passa

**Un mondo è chi esegue.** Ha un suo spazio di cose, i suoi indirizzi in entrata e in uscita, i
suoi assiomi. Ciò che si riduce alle descrizioni di un mondo è lo stesso mondo, esteso: è un
vocabolario, nel senso di L5, e un mondo si estende come un linguaggio, per librerie. La prova:
tolta la libreria, cambia chi esegue? `go`, `aws`, `release` sono vocabolari di Dagger;
`banco/lib/git.rkt` e `files.rkt` sono vocabolari dell'host. I mondi di oggi sono quattro: l'host
(processi, file, servizi), Dagger, la persona davanti a una pagina, Nix. Git non è un mondo né un
vocabolario solo: è un dominio che ogni mondo può ospitare con parole sue, e ce ne sono già due
(`banco/lib/git.rkt`, `disegno/lib/git.rkt`).

**Dentro un mondo passano le cose; tra mondi passano indirizzi tipati, e ogni mondo dà le parole
per mettere una cosa a un indirizzo e per prenderla da lì.** Un percorso, un riferimento a
un'immagine, un URL, l'id di un commit, il nome di un segreto. Il vocabolario comune dice dove e di
che genere, non che cos'è la cosa: quello lo sa ogni mondo a modo suo, e a metterli d'accordo è il
fuori vero. Le parole in uscita sono quelle in `-at` (`dir-at`, `image-at`), quelle in entrata
`host` e `from`: sono lo strato anticorruzione di disegno, da tipare. Il posto lo sceglie chi
descrive, sulla riga.

- Il vocabolario degli indirizzi è di bottega, non di BottegaOS: non ha un realizzatore e non
  dipende da nessun mondo. In parte c'è (`bottega/lib/paths`, `net`, i riferimenti a immagini), e
  una parte sta nel nucleo come debito.
- BottegaOS è il mondo di ciò che sta agli indirizzi dell'host.
- Sugli stessi indirizzi cadono ciò che un intento legge e tocca e i permessi di `IDEA.md`.

Dubbi: esportare e reimportare la stessa cosa costa (una legge sui termini, dopo); due vocabolari
dello stesso dominio nello stesso scope si pestano sui nomi (L5: nomi diversi, o sceglie il tipo
dell'argomento).

### 12.3 Un insaturo è una funzione

Riguarda solo i fatti. Una cosa insatura non chiede un altro tipo: chi descrive non può guardarci
dentro comunque, e «saturo» è una proprietà del termine. Il tipo interviene dove un dato torna
alla logica di chi descrive.

**Un'intenzione che dipende da un fatto è una funzione; il tipo del parametro nomina la domanda
che lo riempie; chi esegue chiede e applica.** È ciò che `main` fa già in disegno, con
`(Host "hello")` e `(Host-env "TAG" "")`: «il piano è una funzione dei suoi parametri, e i teoremi
valgono per ogni valore». Il banco fa per una riga ciò che il runner fa per `main`.

**Essere riempita è una proprietà del posto, non del tipo.** Si riempiono `main` e la riga del
banco, cioè le radici da cui parte una realizzazione. Altrove una funzione è una funzione: passata
a un'altra, non la riempie nessuno. Tutti i fatti entrano dalla radice, come `dagger.rkt` dice già
dell'host («the user reads the host only through main's signature»). Per questo `(Answer q)` può
ridursi al tipo della risposta: la domanda la legge chi lancia, dalla firma scritta, e nessuna
libreria ha bisogno di vederla.

```racket
(λ ((es (Answer (entries ".")))) (filter go? es))

(λ ((c (Answer head))) (deliver (image-at (serving (binary (host "hello"))) (tag-of c))))
```

- Nessun tipo per «noto dopo» e nessuna operazione per lavorarlo: è una `λ`, il linguaggio stesso.
- Nel corpo Scheme è intero: `es` è una lista, `c` un commit. La funzione si chiama anche con un
  valore dato a mano, quindi si prova senza toccare il mondo.
- `(length (entries "."))` è rifiutata dal tipo. Che cosa la riga legge lo dice la firma scritta;
  la garanzia è del `Cmd` che chi esegue costruisce quando la riempie: la risposta trasformata se
  il corpo rende un dato, un passo che dipende dalla risposta se rende un intento. La `λ` da sola è
  pura, e il suo tipo lo dice. `(Answer q)` nomina la domanda, come `Host`: non è lui la garanzia.
- Chi risponde è mondo per mondo (le righe di `Req` e il loro gestore); che cosa si fa della
  risposta è uno solo, perché la funzione non sa chi ha risposto. La funzione non si manda al
  mondo perché la valuti: servirebbe un linguaggio di interrogazione per ogni mondo.
- Quando il corpo rende un intento, le storie del piano intero non si conoscono prima di chiedere.
  È un limite accettato: dove il mondo entra, i teoremi si provano sulla funzione, per ogni valore
  del parametro, e non sul piano intero.
- Un parametro lo riempie una domanda o il prodotto di un altro intento: è la regola dei bisogni.
- Un parametro la cui domanda dipende da uno precedente è permesso, e la profondità è il numero
  dei parametri scritti: non si ricorre attraverso il mondo. È il taglio di questo strato.
- Gli ingressi di `main`, che oggi si leggono «con un canale accanto ad `ask`» (`PRINCIPLES.md`,
  debiti), diventano domande come le altre.

Le tre risposte possibili alla stessa domanda, e perché questa: il fatto come valore normale
(Terraform) toglie lo stadio dal tipo; un tipo esplicito con la sua
operazione (Pulumi) è un secondo linguaggio accanto al primo; vietarlo (Bazel) obbliga il mondo a
prevedere ogni filtro. La funzione con il parametro tipato dice lo stadio senza aggiungere niente.

Dubbi: una riga al prompt resta più lunga che in una shell; un'intenzione insatura usata dentro
un'altra va ridichiarata nei parametri di quella esterna, perché i posti vuoti non salgono da
soli; `,plan` su una funzione deve chiedere per mostrare il termine saturo («chiede e non fa», non
più «non tocca»), e oggi niente distingue una domanda da un atto: hanno lo stesso `Cmd` (M4,
§12.6).

### 12.4 Chi esegue

**Ogni mondo realizza da sé le sue descrizioni; il piano di bottega ha un passo per ogni confine
attraversato, e l'ordine è l'annidamento.** Dentro un mondo bottega non ordina niente già oggi:
`(dir-at "bin" (binary (host "hello")))` va a Dagger in una richiesta sola.

1. Ogni mondo ha un linguaggio chiuso di descrizioni e un solo realizzatore.
2. I vocabolari sono funzioni che calcolano descrizioni del loro mondo, e non scrivono piani.
3. Un indirizzo porta con sé la richiesta che ci mette la cosa. Chi lo consuma dice «prima quella,
   poi il mio»; a chi tocca lo decide `apply` dal tipo (B6).
4. Il piano lo calcola `eval`, con il realizzatore del mondo più esterno.

Quello che manca non è un esecutore: è il linguaggio di descrizioni dell'host. Dagger ne ha uno
ricco, e per questo `go` e `aws` sono funzioni pure. L'host ha solo processi, e per questo
`git.rkt` e `files.rkt` scrivono piani: quanto come serve per estendere un mondo misura quanto è
povero il suo linguaggio. Il realizzatore dell'host c'è quasi: è la logica di `want` (guarda, fa
ciò che manca, riguarda), oggi un dizionario passato a mano per vocabolario. L'idempotenza fa anche
da riconoscimento dei doppioni: la seconda volta si osserva che vale già.

Dubbi: Dagger che prende una cosa dell'host ancora da fare deve trovarla nel suo albero e farla
fare prima (`nodes` lo percorre già; non provato); i teoremi vedono un passo per mondo.

### 12.5 I meccanismi, tutti insieme

Nessuno tocca il kernel.

- i generi degli effetti in `disegno/gen.rkt`, al posto del solo `export`;
- `Want` e `Check` come descrizioni, non scatole; `deliver` scelto dal tipo di ciò che riceve;
- la `λ` con un parametro annotato, come già `Π` (oggi servono `claim` e `define`);
- il banco che riempie i parametri di una riga che è una funzione, come `main-input` fa per
  `main`, costruendo un piano che `,plan` mostra;
- una famiglia di tipi per «la risposta di questa domanda», sul modello di `Host`;
- il linguaggio di descrizioni dell'host, e un gestore perché un altro mondo gli deleghi una cosa
  (L4: «un gestore che ha bisogno di controllo chiama lo stesso `apply`»).

### 12.6 Che cosa resta, in ordine di quanto blocca

1. Il linguaggio di descrizioni del mondo host. È dove il controllo può rientrare un costruttore
   alla volta (§9).
2. Dire, riga per riga di `Req`, quali richieste sono domande: leggono e non fanno (M4). Senza,
   `(Answer p)` accetta un atto.
3. Un'identità comune tra mondi (un digest), per fare solo ciò che manca attraverso un confine.
4. Due intenti che si contraddicono o si pestano (`IDEA.md` §4: se danno ⊥ erano due intenti).
5. Gli atti senza prodotto, e ritirare un intento.
6. Riallineare §1–§11, L2 e M1–M6 a queste frasi, a partire dalla parola «mondo».

### 12.7 Come ci si arriva: fette che girano

Una frase regge finché nessuno la mette contro un'altra; un design regge quando un pezzo di codice
passa i test. Ogni fetta prova una decisione sul codice e finisce con i test verdi. Se una fetta
non si riesce a scrivere senza violare una regola, è sbagliata la decisione, e si cambia lì.

1. **Disegno dice che cosa produce** (§12.1). I generi degli effetti al posto del solo `export`;
   `Want` e `Check` come descrizioni. Prova: i piani di `tests/golden` identici, byte per byte.
2. **I bisogni come argomenti** (§12.1). L'evidenza, e le ricette 03 e 08 senza liste di nomi.
   Prova: gli stessi piani, e `Before test? publish?` ancora con `auto`.
3. **Il banco riempie una riga che è una funzione** (§12.3). Prova: righe al prompt in
   `tests/banco.rkt`.
4. **Il linguaggio di descrizioni dell'host**, e git come funzioni (§12.4). Prima una pagina di
   design, poi il codice.
5. **Un confine attraversato** (§12.2): host e Dagger nella stessa riga.

Il codice di una fetta sta su un ramo suo e arriva qui con i test verdi.
