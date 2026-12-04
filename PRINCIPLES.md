# I principi di bottega

*Bozza da rivedere. Sono i principi comuni a tutti i mondi di bottega: disegno, prospettiva,
affresco, ponteggio, banco. Un mondo può aggiungere principi suoi, ma non contraddire questi. Dove
oggi un mondo li tradisce, il punto è segnato in fondo come debito da pagare, con l'ordine in cui
pagarlo.*

*2026-12-04: aggiunti i principi dei mondi, M1–M6, da `MONDI.md`. Dicono dove si va: quasi tutto
ciò che c'è oggi li tradisce, e i debiti sono in fondo con gli altri.*

Bottega dà un **substrato comune**. Ogni mondo porta soltanto ciò che è suo: le descrizioni del
lavoro (un processo, un container, una pagina, un ambiente), il realizzatore che da una descrizione
ricava un piano, le richieste che si possono fare al suo pezzo di mondo, e un gestore che le
soddisfa (M2). Tutto il resto lo condividono: il linguaggio, il modo di comporre, gli esiti, la
regola tra valori e dati.

## Da Lisp

**L1. Omoiconicità: tutto è un termine.** Sono termini dello stesso linguaggio:
- un programma, il piano che calcola e il valore che stampa;
- una sessione di banco, il luogo di una issue, una libreria generata da uno schema.

Ciò che bottega stampa, bottega lo rilegge. Quindi ogni cosa si guarda, si trasforma e si
dimostra con funzioni ordinarie, non con strumenti a parte. Due esempi:
- `images` di disegno e `histories` del piano comune sono funzioni su un piano;
- la sessione di banco è un modulo che si ricontrolla.

Un formato esterno (YAML, JSON, HTML, GraphQL, argv) è sempre una *proiezione* di un termine,
fatta con la regola comune (B4). Non è mai il posto in cui una cosa vive.

**L2. Componibilità: ciò che ha un nome si compone con tutto ciò che ha un tipo compatibile,
anche attraverso i mondi.** Non esiste una composizione propria di un mondo: la composizione è
una sola (B2). Ne seguono alcuni requisiti, non opzioni:
- una pipeline di disegno è un passo di una riga di banco;
- un programma di affresco è un passo di una riga di banco: si apre come webapp, chi lo usa
  risponde, e il passo restituisce un valore tipato (B2);
- l'`update` di affresco può restituire un piano;
- un valore di prospettiva entra in una pipeline di disegno come qualunque altro valore.

Se due mondi non si compongono, a sbagliare è uno dei due mondi, non la richiesta di comporli.

**L3. Un nucleo piccolo e sicuro; il resto si monta sopra, senza trucchi.** Bottega è il
nucleo sicuro, e non rompe ciò che fa bello Scheme: l'omoiconicità (L1), eval e apply (L4). Tre
livelli, che non si mescolano:
- **il nucleo**: il kernel e i controlli fidati che lo circondano (livelli e positività dei
  `data`, copertura dei casi, terminazione, la riduzione per clausole). Nessun mondo lo
  riconfigura;
- **la semantica**: un `eval`, un `apply`, il piano comune (L4, B2);
- **l'elaborazione**: dal termine scritto al termine del nucleo, guidata dai tipi (gli argomenti
  impliciti, i letterali letti per tipo, `auto`, le coercioni che una libreria curata dichiara,
  come `(coercion run)`, e il caso di un tipo calcolato che gli argomenti scelgono). Il suo
  risultato si stampa e si rilegge (L1).
  Un mondo porta tipi, non sintassi né semantica.

Un limite del nucleo si guarda e si risolve nel nucleo, mai aggirandolo sopra. Un limite che resta, come quelli degli universi che ha anche Lean, si scrive. Un trucco in un
mondo è il segno di un limite del nucleo che non si è voluto guardare.

Un mondo aggiunge librerie e un esecutore, mai forme al nucleo:
- `extern` e `builtin` stanno solo nelle librerie curate;
- un mondo che ha bisogno del nucleo ne usa l'API (`check-forms`, `parse-expr`) e non lo
  modifica.

**L4. Eval e apply, in senso proprio.**
- `eval` è il valutatore di bottega, uno solo, puro e totale: da un termine calcola un piano.
- `apply` è uno solo anche lui: esegue un piano e, per ogni richiesta, chiama il mondo a cui
  appartiene.

I due si chiamano a vicenda. La risposta del mondo va alla continuazione di un `bind`, `eval`
calcola il passo successivo, e `apply` lo esegue. Una richiesta può contenere un altro programma,
come una pipeline o una pagina, e il suo mondo lo esegue con lo stesso ciclo.

Quindi *essere incluso in un altro piano non cambia niente*. `racket app.rkt run` è `apply` del
`main` di un programma, e una riga di banco che lo usa è `apply` dello stesso termine dentro un
piano più grande. Non c'è un livello privilegiato, e nessun mondo ha un runner che sia un
programma a parte.

Il ciclo non toglie la totalità. Ogni giro di `eval` termina; ciò che può non finire è il
dialogo con il mondo, e il tipo lo dice (B1, B3).

Anche il Lisp ha delle foglie: `apply` di una primitiva non torna a `eval`. Le foglie vanno bene,
purché il confine sia al posto giusto:
- **il controllo sta tutto nel piano comune**: `then`, `branch`, `bind`, `attempt`;
- **una foglia è un'interazione primitiva con il mondo**: lanciare un processo, un export,
  un'osservazione, una risposta a una pagina. Il gestore risponde e non decide (B5);
- **una descrizione può essere un albero grande quanto si vuole**, perché è un dato e non
  controllo. Una catena `from`/`with-exec` è un valore `Container` dentro una foglia, come
  `exec "git" …` è un valore dentro `run`.

Un gestore che ha bisogno di controllo, come una pagina il cui `update` restituisce un piano,
non ha un interprete suo: chiama lo stesso `apply`. Un mondo che esegue con un proprio
interprete una procedura composta (una pipeline con i suoi `then`) è un `eval` annidato, cioè un
quoting nascosto, e il piano comune non vede attraverso di esso.

**L5. Un linguaggio solo. Un dialetto è un vocabolario e un mondo, non un linguaggio.** In Lisp
non esiste «il codice di un dialetto»: c'è un linguaggio, e un ambiente in cui stanno i nomi.
Così in bottega:
- **la semantica è una sola**: un `eval`, un `apply`, un nucleo che nessun dialetto
  riconfigura. Niente builtin, zucchero o namespace propri di un dialetto: lo zucchero del
  controllo (`begin`, `when`, `unless`) è del piano comune, e il codice di un mondo trova i suoi
  costruttori per nome, con l'API comune (B5);
- **un dialetto porta solo librerie**: le descrizioni, il realizzatore e la riflessione (M2), le
  richieste con il tipo della risposta, il gestore e la proiezione verso il suo formato (GraphQL,
  YAML, HTML, argv). Disegno resta
  disegno: il suo nome, il suo cookbook, il suo mondo. Smette di essere un posto separato;
- **ciò che un programma può fare lo dice il suo tipo, non il suo linguaggio**. Un modello di
  prospettiva è puro perché il suo tipo non contiene un piano; i `#lang` dei mondi non ci sono più
  (`bottega/run.rkt` sceglie dal tipo di `main`);
- **un mondo non porta né una semantica né una notazione sua**. Il `#lang` è uno, `bottega`: un
  luogo di ponteggio è un valore `Place`, scritto come ogni altro termine. L'unica superficie è lo
  zucchero del nucleo (`bottega/core/surface.rkt`);
- **un file, una riga del prompt e una sessione sono gli stessi termini.** Caricare un file è
  come scriverne le righe. Al prompt di banco i vocabolari dei mondi sono già in scope, come le
  primitive di Lisp, e `require` serve solo a dare un nome alle proprie definizioni, non a
  entrare in un mondo.

Il prezzo è un ambiente solo: due mondi non possono dare allo stesso nome significati diversi,
come oggi `then` in disegno e nel piano comune. Si risolve come in ogni linguaggio, con nomi
diversi.

## Il substrato

**B1. Il piano è un dato. Calcolarlo è puro e totale; il mondo entra solo come risposta.**
- Valutare una riga, una pipeline o un modello non tocca niente: il risultato è un albero di
  costruttori.
- La totalità vale per il calcolo (ricorsione, copertura dei casi, tipi che non mentono), non per
  il mondo. Il mondo può non rispondere, e il tipo lo dice (B3).
- Il piano non è ciò che si scrive: lo calcola il realizzatore di un mondo, da una descrizione
  (M1). Un realizzatore è una funzione di bottega, quindi calcolarlo resta `eval`.

**B2. Un piano solo.** La composizione si scrive una volta, in bottega, e la usano i realizzatori
(M1), non chi descrive:
- `ret` e `bind`;
- `then`, che non legge la risposta del primo passo;
- `branch`, che decide su un sì/no del mondo;
- `attempt`, che porta un fallimento a dato.

Al piano, ogni mondo contribuisce solo due cose (che cos'altro porta lo dice M2):
- **descrizioni**: dati puri del suo lavoro, come `Proc` o `Container`;
- **richieste**: righe della tabella delle primitive, `Req : Type → Type`, che consegnano una
  descrizione al mondo e dicono che cosa torna, come `process : Proc → Req Out` o
  `observation : Observation → Req Bool`. Un piano le chiede con `ask : Req A → Cmd A`.

La tabella è un solo `data`, **aperto**: `(data Req : … #:open)` in `bottega/lib/plan.rkt`, che
non conosce nessun mondo, e ogni mondo aggiunge le sue righe dove vive, con `(extend Req …)`
(`banco/lib/proc.rkt`, `disegno/lib/dagger.rkt`, `ponteggio/lib/place.rkt`, `affresco/lib/page.rkt`).
Non può essere `ask : ∀ D. D → Cmd A`, con il tipo della descrizione nascosto: una teoria su un
piano non potrebbe guardare dentro una richiesta (il checker non può dividere un tipo nascosto), e
il tipo della risposta lo sceglierebbe chi chiama. Con il `data` aperto le righe restano
costruttori: un teorema guarda dentro una richiesta di un mondo che conosce, `(did (effect e))`.
Il prezzo dell'apertura sta nel nucleo, ed è uno solo: un `match` su un `data` aperto ha sempre un
caso `_`, per le righe degli altri mondi, e un `data` aperto non è mai vuoto (`()` non vale).

Un piano può contenere richieste a mondi diversi, come in `(then (test (host ".")) (git "push"))`.

Anche una persona è un mondo. `open : Program M Msg → Plan R` serve il programma su localhost, ne
dà l'indirizzo e attende. Il programma dice da sé quando ha finito, e con quale valore: per
esempio un campo `result : M → Maybe R`, che la prima volta che vale `just r` chiude il passo con
`r`. Una scelta fatta in una pagina diventa così un dato, che il piano usa:
`(bind (open pick-pods) (λ (ps) …))`. Chiudere la pagina senza finire è un `failed`, come un
processo interrotto.

Che tutte le esecuzioni possibili si possano elencare prima di partire è una **proprietà del
termine**, non un linguaggio a parte. Un piano senza `bind` su dati (solo `then`, `branch`, `fmap`,
`attempt`) ha un numero finito di storie. Su quel piano i teoremi d'ordine (`Before`,
`Precedes`) si decidono calcolando, con `auto`. Su un piano con `bind` valgono ancora, ma si
dimostrano per struttura, «per ogni risposta». Una richiesta conta come fatta solo se è riuscita:
`attempt` e `or-else` proseguono anche dopo un fallimento, e le storie lo dicono. Le storie e i
teoremi d'ordine, su ogni riga della tabella, sono definiti una
volta sola, sul piano comune.

**B3. L'esito è un valore, mai un'eccezione.** Un piano eseguito dà un
`Outcome A = done A | failed Failure`:
- `bind` prosegue solo su `done`;
- `attempt` rende il fallimento un dato;
- chi sta in cima (il prompt, il runner di un programma) gestisce sempre tutti e due i casi.

Un errore del mondo, sia l'exit code di un processo sia un errore del motore di Dagger, diventa
un `failed` che dice cosa e dove. Un valore letto dal mondo passa dal kernel come ogni termine.

**B4. Una regola sola tra valore e dato, nei due versi:**
- un record è una mappa per nome di campo;
- un'enumerazione è il nome del costruttore;
- un `Maybe` è una chiave che può mancare;
- una lista è una sequenza.

La stessa regola scrive (prospettiva verso YAML, ponteggio verso Nix) e legge (banco dal JSON di
uno strumento), guidata dal tipo. Non esistono parser per strumento: la forma di uno strumento
(`Pod`) è una dichiarazione di chi la usa, mai di bottega.

**B5. Un mondo è un gestore di richieste, non un esecutore.** L'`apply` comune (L4) percorre il
piano. Ogni mondo fornisce solo il gestore delle sue richieste: lanciare un processo, mandare una
query a Dagger, servire una pagina. Il gestore riceve una descrizione già controllata,
restituisce la risposta del mondo e non prende decisioni: le decisioni stanno nel piano. Legge i
valori con un'API sola del substrato: costruttore, argomenti espliciti, campi.

**B6. Il tipo dice chi esegue.** Una richiesta appartiene a un mondo per il suo tipo, e
`apply` la passa a quel mondo. Al prompt non si scrive `dagger` o `process`: si chiama la
funzione, e `,plan` mostra a chi va ogni passo.

Lo stesso mondo può avere più gestori per la stessa richiesta. Una pagina di affresco si può
servire al browser o disegnare nel terminale. Quale gestore usare lo sceglie il contesto in cui
`apply` gira (la porta di ponteggio, un terminale, la CI); il piano resta lo stesso termine.

**B7. Tre momenti, con gli stessi nomi dappertutto.** Sono L4 visto da fuori:
- `check`: tipi e teoremi;
- `plan`: `eval`, cioè il piano mostrato nella proiezione del mondo (GraphQL, YAML, HTML, argv),
  senza eseguirlo. È il come che un realizzatore ha ricavato (M1), come l'`EXPLAIN` di SQL;
- `run`: `apply`.

Al prompt di banco sono la riga, `,plan` e invio.

**B8. Dentro, solo termini; i byte stanno ai bordi.** Fuori, ogni strumento ha il suo formato:
le colonne di `ls -l`, la tabella di `kubectl get`, il `K=V` di un `.env`. Chi li usa scrive ogni
volta un parser con `awk` o `cut`, che si rompe quando cambia una colonna. In bottega la
rappresentazione è una sola: il termine, con il tipo che ne dice il significato (L1). Un dato si
muove in tre modi, e solo tre:
- **byte → byte**: due processi, o un processo e un file, si parlano e nessuno guarda dentro.
  `(into (git "log") (grep "fix"))` e `(write-to "f" (ls))` non convertono niente;
- **byte → termine**: si decodifica una volta, al bordo, con un tipo dichiarato. Se la forma
  non torna è un `failed (unreadable …)` che dice dove e perché, lì e non tre passi dopo. I
  decodificatori di bottega sono la regola di B4 (il JSON) e le righe (`lines`); una forma che
  uno strumento dà solo come testo libero la decodifica, una volta, chi la usa;
- **termine → byte**: la stampa, che si rilegge (L1), o la proiezione per uno strumento (B4).

Dove il mondo può rispondere con un termine, risponde con un termine: `(getenv "HOME")` è
`Maybe String`, `(glob "*.md")` è `List String`, un esito è un `Outcome`. Ciò che si salva di un
valore è la sua stampa, e si rilegge con il suo tipo, come una sessione.

Ciò che si guadagna: filtrare, ordinare e confrontare sono funzioni ordinarie, su qualunque dato
di qualunque mondo; il tipo si controlla una volta, dove il dato entra; un dato salvato ha lo
stesso significato quando lo si rilegge. I limiti: un flusso che non finisce (`tail -f`) e i dati
binari restano byte → byte, perché non sono un valore intero.

Le quattro cose che escono da una riga di banco non vanno confuse:
- la **risposta**, cioè un termine, che il prompt stampa;
- ciò che un processo **dice al terminale**, cioè byte del mondo. Sono la risposta solo per chi la
  legge: sotto `bind` il passo cattura l'uscita, al terminale la lascia passare;
- l'**esito**, `done` o `failed`;
- ciò che **banco dice di sé**: la sessione salvata, le dichiarazioni dell'init.

## I mondi

Il perché, le prove e ciò che resta aperto stanno in [`MONDI.md`](MONDI.md).

**M1. Si scrive che cosa si vuole, non come ottenerlo.** Un programma, uno script e una riga del
prompt sono descrizioni: uno stato voluto, un artefatto con ciò di cui ha bisogno, una macchina, un
processo che dialoga. Il come è un piano (B1), e lo ricava un mondo:
- `then`, `bind` e `branch` stanno nei realizzatori, cioè nelle librerie dei mondi, non in ciò che
  scrive chi descrive;
- non è una ricerca: nessun buco riempito di nascosto. In un mondo il come non si può dire, come in
  SQL non si scrive il piano di esecuzione;
- una funzione scritta (`++`, `map`, `histories`) non è un come: calcola una descrizione, o ne
  prova una proprietà.

**M2. Un mondo è un taglio.** Bottega non realizza in generale. Un mondo è un linguaggio ristretto,
tagliato in modo che realizzare ciò che descrive sia sempre possibile. Porta:
- **le descrizioni**: un tipo in cui l'ordine e il controllo non sono esprimibili. Il taglio è lì,
  non sulle foglie: ciò che una foglia esegue lo scrive chi fa il mondo, come il builder di una
  derivazione;
- **il realizzatore**: una funzione totale di bottega, da una descrizione a un piano. Una
  descrizione che non si può realizzare (un ciclo, un bisogno che nessuno produce) non ha il tipo,
  ed è rifiutata prima di ogni passo;
- **la riflessione**: leggere il mondo vivo come descrizione, per dire che cosa manca;
- le sue righe della tabella e il loro gestore (B2, B5), che restano le foglie.

**M3. Chiedere e volere.** A un mondo si parla in due modi, gli stessi per tutti: gli si chiede
com'è, e gli si dice come deve essere. Volere fa solo ciò che manca: una seconda volta non fa
niente. Che dopo lo stato valga davvero non è un teorema: lo dice il mondo, e si riosserva. I
teoremi sono sulla struttura del piano (B2); «finito» è ciò che è stato osservato (`IDEA.md`).

**M4. Tre gradi, e il tipo dice quale.** Ciò che esiste fuori da bottega non si descrive: se ne
descrive il bordo.
- **descritto**: il come lo ricava il mondo, e le proprietà sono teoremi;
- **osservato**: il mezzo è opaco, ma dichiara che cosa stabilisce, e lo si verifica dopo;
- **confinato**: niente sull'effetto; vale solo il permesso con cui è partito.

Un processo qualunque (`exec`) è confinato. Non è il vocabolario di base: è il bordo.

**M5. I mondi si annidano, non decidono insieme.** Una descrizione può contenere, come valore, la
descrizione di un altro mondo; il realizzatore non la interpreta, emette una richiesta, e `apply`
la passa al suo mondo (L4, B6). Ogni realizzatore è una funzione totale sulla sua parte, e nessun
vincolo si risolve tra due mondi: non c'è niente da decidere, quindi comporre non costa niente. Una
proprietà che attraversa i mondi si enuncia sul piano che ne esce.

**M6. Un livello si chiude, e allora chi descrive non vede il come.** Un livello di descrizioni è
finito quando ciò che dà si combina con i mezzi suoi: le descrizioni si annidano, e ciò che una
domanda risponde è un dato, che si lavora con le funzioni del linguaggio. Solo allora il livello
sotto esce dallo scope, e toglierlo non costa niente perché non serve. Nascondere prima di aver
chiuso è un divieto: lascia in mano a chi descrive un oggetto del livello sotto (un `Cmd`), e ogni
rimedio è un'eccezione. Lo scopo non è togliere il come: è che non serva.

Un mondo espone solo il suo vocabolario descrittivo: le descrizioni, le domande e `want`. Ciò con cui è fatto (i costruttori del piano, i comandi, le
descrizioni grezze come `exec` e `with-exec`) non è nello scope di chi lo usa, e non lo diventa
richiedendo un altro mondo. Il come si scrive solo dentro un mondo, dove già stanno `extern` e
`builtin` (L3): la cartella `lib`. Un mondo dice che cosa mostra con `(export …)`.
- Vale verso chi usa un mondo, non verso chi ne scrive uno: scrivere il come è il suo mestiere, e
  un mondo che espone un comando qualunque si può scrivere. Ciò che lo tiene a bada è che il come
  sta in un posto solo, che si vede dal percorso, e non in mezzo a una descrizione.
- Non è una convenzione: se il vocabolario grezzo resta raggiungibile, banco si usa come una shell
  qualunque e i mondi non li scrive nessuno.
- Al banco di lavoro una riga è una domanda o uno stato voluto. `(go "version")` assomiglia a una
  domanda, ma sotto `exec` una domanda e un atto non si distinguono: `(go "build")` ha la stessa
  forma. Una domanda è tale perché un mondo la dichiara, con il tipo della risposta. Che cosa
  una domanda dà a chi descrive non è deciso (debiti): oggi dà un piano, e per questo il prompt
  vede ancora il come.
- Uscire dal modello (M4, confinato) è un gesto con un nome suo, che si vede nel tipo e nella
  sessione. Vale solo al prompt, un atto alla volta: non si compone dentro una descrizione e non
  si scrive in un file. Uno script di comandi non si può più scrivere; ciò che si ripete chiede
  un mondo. Il prezzo si paga finché i mondi mancano, ed è voluto: una via di fuga comoda è ciò
  che svuota un modello come questo.

## Dove i mondi tradiscono i principi oggi

| | che cosa | principio | lo spostamento |
|---|---|---|---|
| tutti | ogni `dialect.rkt` riconfigurava il nucleo: `register-builtin-keys!`, `register-root-namespace!`, `register-sugar!`, `current-languages`. Un termine aveva senso solo dentro il suo `#lang` | L1, L3, L5 | *Fatto*: i `dialect.rkt` di disegno, prospettiva e ponteggio non ci sono più. Una libreria lega da sé le sue chiavi `builtin`; `begin`/`when`/`unless` sono zucchero del piano comune (`bottega/core/surface.rkt`); le librerie curate sono le cartelle `lib` dei mondi; la superficie di ponteggio e il suo `#lang` non ci sono più: un luogo è un valore. Anche `affresco/dialect.rkt` non c'è più: un programma affresco richiede `affresco/lib/html` come ogni libreria |
| banco | `banco/main.rkt` indovinava a quale mondo va una riga: `gives-export?` (banco conosceva disegno), `privileged` e `%host-dir`, la riga valutata due volte | L5, B6 | *Fatto*: il vocabolario di ogni mondo è in scope al prompt, e ogni passo dice da sé a quale riga della tabella va |
| banco | il prompt riscriveva la riga prima del checker, interrogando il mondo: un nome era un programma se stava nel `PATH` o nel luogo, `(host "p")` prendeva la directory corrente, `(cd)` la casa, `glob` si stendeva tra gli argomenti, un `Proc` partiva da solo. La sessione, salvata come testo, cambiava significato dove la si ricontrollava | L1, L5, B1 | *Fatto*: la riga è il termine scritto, `(run (exec "git" (list "status")))`; il mondo risponde solo quando il passo parte (quale eseguibile, da quale directory) |
| banco | P5 vuole gli strumenti del luogo come nomi in scope, «argomenti → `Cmd`», e gli esempi del design li scrivono variadici, `(git "status")`: bottega non aveva funzioni variadiche, e il luogo non è un termine della sessione | L1, L5 | *Fatta l'arità*: `(Fn n A R)` nella prelude è un tipo che la calcola, e l'elaboratore sceglie `n` dagli argomenti (l'unico caso che resta una funzione finché ce ne sono, l'unico che non lo è alla fine); `(define git (command "git"))` rende `(git "status")` lecito. *Fatto il luogo*: dentro un luogo il prompt prende dal termine della issue `the-place`, e ogni strumento dichiarato diventa un comando. I nomi del termine che il prompt ha già restano i suoi, presi a mano, perché il `require` di bottega li prende tutti |
| banco | un `require` relativo al prompt si risolve dalla directory corrente quando si controlla; la sessione salvata lo risolve da un'altra | L1 | *Fatto*: relativo vale solo dal file in cui è scritto (uno script); al prompt e nell'init è rifiutato, e una libreria si richiede per nome dalle `collections` della casa o con un percorso assoluto. La sessione salvata non si riscrive |
| disegno | gli ingressi del `main` (`Host`, `Host-env`, `Host-secret`, `Host-choice`) si leggono dal mondo mentre si costruisce il piano, guardandone il tipo: un canale accanto ad `ask` | B1, B6 | richieste del piano comune (`variable` c'è già) |
| ponteggio | `ponteggio/main.rkt` e `compose.rkt` sono un programma che decide da sé (file, nix, git, la shell); solo `enter` è una richiesta. I percorsi di `uses` espandono `~` | L4, B5 | richieste e gestori |
| bottega | un `data` ha un livello fisso nella sua firma e gli universi non sono cumulativi: `List (Cmd A)` non si scrive, perché `Cmd` sta in `Type 1`. Un passo è un valore ma non un dato da collezionare, e `for-each` lo aggira prendendo una funzione e una lista di dati | L1, L2, L3 | *Fatto* (`bottega/core/level.rkt`): un `Type` quantificato in una firma vale a ogni livello, gli universi sono cumulativi, e `List (Cmd A)`, `++` e `map` su una lista di passi tipano. I limiti sono quelli di Lean e Agda: il risultato di una firma è `Type 0` se non è scritto; un `data` sta al livello dei suoi parametri; un costruttore non ha livelli propri, quindi il tipo che `bind` nasconde è di `Type 0`, e `ret` non restituisce un piano |
| bottega | il README dice che il kernel ricontrolla ogni termine, ma copertura, terminazione e livelli dei `data` sono in `define.rkt`, e la riduzione per clausole in `eval.rkt`: sono fidati quanto il kernel | L3 | *Fatto*: sono il nucleo (L3), e il README lo dice |
| bottega | `begin`, `when`, `unless` e il `list` variadico sono riscritture sintattiche nel parser (`surface.rkt`), non elaborazione per tipo | L3 | da progettare: l'arità calcolata da un tipo c'è (`Fn`), resta da decidere se `list`, `begin`, `when` e `unless` debbano passare da lì |
| bottega | `ask : ∀ D. D → Cmd A` lasciava libero il tipo della risposta | B1, B2 | *Fatto*: `Req : Type → Type` è la tabella delle primitive, e `ask : Req A → Cmd A`. `(ask 3)` è un errore di tipo, non un fallimento a runtime |
| disegno | `then`/`branch`/`otherwise` (oggi `or-else`) esistevano solo dentro la famiglia `Obj`, eseguiti da un interprete proprio (`realize`) | L2, L4, B2 | *Fatto*: sono quelli comuni; `Effect` e `Observation` sono descrizioni, e `(effect e)` e `(observation o)` sono le foglie. Il gestore di disegno (`disegno/run.rkt`) le traduce in GraphQL e non decide niente; `plan` è l'`apply` comune con i gestori a secco, e i golden GraphQL sono identici. Le storie, `Before` e `Precedes` sono sul piano comune, e `auto` li prova ancora. Il cookbook cambia in due punti: un predicato su un effetto usa il nome della descrizione (`apply!`, ricetta 08), e una proprietà di ciò che un piano chiede usa `Described` (ricetta 06) |
| disegno | un errore del motore era un'eccezione (`exn:engine`) | B3 | *Fatto*: il gestore lo rende un `failed` con l'exit code; il `main` di un programma esce con 1 dopo averlo stampato |
| banco | `Cmd` è un piano proprio, in `banco/lib/cmd.rkt` | B2 | *Fatto*: il piano è `bottega/lib/plan.rkt`, `apply` è `bottega/apply.rkt`; banco tiene `Proc`, `run` e `cd` |
| banco | il lettore JSON ha la sua copia della regola, e indovinava: un campo `last-modified` leggeva anche `lastModified` e `last_modified`, un'enumerazione ignorava maiuscole e trattini | B4 | *Fatto*: `bottega/data.rkt` è la regola nei due versi, e non indovina niente. La chiave è il nome del campo e la stringa il nome del costruttore, così come li scrive lo strumento; un letterale raffinato (`Port`) è il suo testo, riletto dall'elaboratore. Un test scrive ogni ambiente del modello di prospettiva e lo rilegge: torna la stessa forma normale |
| prospettiva | la regola sta in `render.rkt`, in un verso solo | B4 | *Fatto*: `render.rkt` scrive con `bottega/data.rkt` e tiene solo la proiezione in YAML |
| ponteggio | il JSON si legge a mano (`field h k` in `compose.rkt`) | B4 | la regola comune |
| tutti | i gestori leggevano il piano e i `Proc` per nome, risolto nello scope di chi esegue: un `done` dell'utente nascondeva quello del piano, e i gestori di banco stavano nel modulo del prompt | B5, L5 | *Fatto*: `bottega/lib/plan` e `banco/lib/proc` legano le chiavi `builtin` dei loro costruttori, e i gestori leggono per chiave; i gestori di banco sono `banco/world.rkt`, caricati dal prompt e dal runtime di affresco |
| tutti | due mondi davano lo stesso nome a cose diverse: `program` (affresco e banco), `then` (il piano e l'`Html` di affresco) | L5 | *Fatto*, con nomi diversi: `command` in banco, `html++` in affresco |
| affresco | niente piano: «niente Cmd, aggiungerlo al primo effetto» (`affresco/run.rkt`) | L2, B2 | *Fatto*: `update : Msg → Model → Cmd Model`, eseguito dall'`apply` comune con i gestori di ogni mondo; `pure` porta nel piano un `update` puro |
| affresco | un programma si lancia solo da fuori (`racket app.rkt serve PORT`) e non restituisce niente | L2, B2 | *Fatto*: `(open p)` è `(ask (page (page-of p)))`, una riga della tabella; il programma dichiara il suo risultato (`result : Model → Maybe R`) e la risposta è quel valore. `Page` è opaca: lo era perché la tabella non dipendesse da `Program`, che dipende dal piano; con la tabella aperta la riga potrebbe prendere un `Program`, non ancora fatto. Resta: una pagina chiusa prima di finire non si nota, e il passo aspetta |
| tutti | ogni mondo ha un runner che è un programma a parte (`affresco/run.rkt`, `prospettiva/render.rkt`) | L4, B5 | un `apply` solo; i runner diventano i gestori delle richieste del loro mondo. *Fatto* per disegno e banco: `racket prog.rkt run` è `apply` del `main`. Un runner comune, `bottega/runner.rkt`, e nessun `#lang` di mondo: `bottega/run.rkt` sceglie dal tipo di `main`, un mondo dà solo che cosa fanno `plan` e `run`. Resta che `run` di affresco serve una pagina invece di essere una richiesta (`open`), e ponteggio, vedi sopra |
| tutti | quattro copie di «leggi un valore» (`disegno/plan.rkt`, `prospettiva/render.rkt`, `affresco/run.rkt`, `banco/main.rkt`) | B5 | un'API sola nel substrato |
| banco | un valore non si salva: `write-to` prende solo un processo, cioè byte → byte | B8 | *Fatto*: `(save "pods" ps)` scrive la stampa di `ps` (una riga della tabella, `keep`), con il tipo in un commento; `(load (List Pod) "pods")` la rilegge con `read-term`, il decodificatore dei termini accanto a `read-as`: un termine solo, controllato come una riga. Resta che `load` legge il file con `cat` |
| bottega | un record si stampa per posizione, `(pod "a" 1)`: si rilegge, ma non dice che cosa sia `1` | L1, B8 | *Fatto*: un argomento si può dare con il nome del suo binder, `(pod #:restarts 1 #:name "a")`, in qualunque ordine, e l'elaboratore lo mette al suo posto; un record (un costruttore solo, ogni campo con un nome) si stampa così, `(pod #:name "a" #:restarts 1)`. Un valore lungo va a capo come in Lisp, e un campo non si separa mai dal suo valore |
| banco | la riga `✗` è testo libero (`✗ ls /x: exit 2`), mentre `(attempt …)` stampa lo stesso esito come termine, `(failed (exited 2 "ls /x"))` | B3, B8 | *Fatto*: la riga `✗` è la stampa del `Failure`, `✗ (exited 2 "ls /x")`, la stessa risposta di `attempt`. Il prezzo: le virgolette dentro un messaggio si leggono protette, `\"` |
| tutti | `check\|plan\|run`, `render\|show\|check`, `show\|serve\|check` | B7 | *Fatto*: `check`, `plan`, `run` in ogni mondo. Prospettiva: `plan [ENV]` il YAML, `run DIR` i file; affresco: `plan` l'HTML iniziale, `run PORT` il programma |
| bottega | lo zucchero cercava i suoi nomi nello scope di chi scrive (`cond` → `if`, `string-append` → `concat`, `list`, `auto`), i nomi del prelude si potevano ridefinire, e `run.rkt` sceglieva chi esegue `main` dal nome stampato del tipo | L1, L3 | *Fatto*: lo zucchero punta al globale per identità, i nomi del prelude e quelli che il nucleo conosce per chiave non si ridefiniscono, `run.rkt` guarda la chiave del tipo. Resta: la lettura da JSON scrive i costruttori di un record dell'utente per nome |
| bottega | che cosa fosse una prova lo decidevano tre euristiche (la proiezione, la lettura, la coercizione dei letterali), e una prova induttiva finiva nei dati | L3, B4 | *Fatto*: un `data` lo dice, `(data ≤ : (→ Nat Nat Prop) …)`, e un predicato solo nel nucleo (`proposition?`) vale per tutti. `Prop` è `Type` con una marca: niente irrilevanza delle prove. Resta: in lettura un campo mancante con tipo calcolato si tenta con `auto`, perché i valori degli altri campi non ci sono ancora |
| bottega | il nucleo conosce i mondi: la grammatica di un riferimento a un'immagine, le versioni, i segmenti di un percorso, i lettori di durate, istanti, IP e CIDR stanno in `core/primitives.rkt`, e la loro stampa in `core/print.rkt`. Un tipo con un letterale suo chiede di toccare il codice fidato | L3 | da fare, al primo tipo che lo chiede. La causa è una: bottega non sa smontare una stringa (`re?` risponde sì o no). La strada: poche primitive generiche (i gruppi di un'espressione regolare, da cifre a `Nat`, la divisione intera), i lettori riscritti in bottega nelle loro librerie, e una dichiarazione riservata che lega un tipo al suo lettore e alla sua stampa. Spostare i lettori in file Racket dei mondi non lo risolve: il codice fidato si sposta, non si riduce |
| bottega | `require` è transitivo (un modulo vede ciò che vedono i moduli che richiede) e non ci sono nomi privati; ogni dipendenza si ricontrolla dal sorgente | L5 | da progettare. `only-in`, `except-in` e `prefix-in` scelgono tra i nomi, ma non tolgono la riesportazione |
| bottega | la ricorsione è strutturale su un argomento solo, senza ricorsione mutua, e un nome dichiarato non è visibile finché non è definito: un albero con una lista di figli non si attraversa. Un `match` su un valore calcolato non richiama la funzione in corso | L3 | da fare nel nucleo, con un caso vero: il controllo di terminazione su più definizioni insieme |
| disegno, banco | chi scrive un programma scriveva il piano: `then` e `bind` nel cookbook, negli script di banco, nelle pipeline di disegno | M1 | *fatto per disegno*: le ricette da 01 a 10 sono descrizioni (`disegno/lib/release.rkt`), con gli stessi piani, tranne la 03 che ora usa il binario della 02. Restano gli script di banco, e le prove di `cookbook/mondi` (`consegna.rkt`, `luogo.rkt`) |
| bottega, banco | il come resta raggiungibile da banco: `(export …)` c'è (`bottega/check.rkt`) e lo usano le librerie di disegno, ma `bottega/lib/plan`, `banco/lib`, `disegno/lib/git` e `argocd` non ne hanno uno, e il prompt di banco si dichiara dalla parte di chi fa mondi (`makes-worlds`, in `banco/main.rkt`). `require` resta transitivo per chi non esporta (riga sotto) | M6 | *fatto per disegno*: una ricetta che scrive `then` o `with-exec` è rifiutata, anche richiedendo `disegno/lib/dagger`. Chi fa mondi lo dice il posto (una cartella `lib`) o chi lancia il controllo. Resta banco, quando il suo livello è chiuso (riga sotto), e poi la regola invertita: chi non esporta non mostra niente |
| banco | al prompt `exec`, `command` e tutto `banco/lib/posix.rkt` sono nello scope, e uno script di banco è una fila di comandi | M6, M4 | da decidere per primo: che cosa una domanda dà a chi descrive, perché la risposta sia un dato del suo livello e non un `Cmd` (`(entries ".")` oggi è un piano). Poi, e solo poi: nello scope del banco domande dichiarate e stati voluti, l'uscita dal modello come gesto a parte, gli script del cookbook come mondi o descrizioni. Il 2026-12-04 si è fatto il secondo passo senza il primo, ed è stato ritirato: tolti `bind` e `fmap`, una risposta non si lavorava più. Il tentativo è nella storia del ramo, da 4f2b9fd a 60ea8b0 |
| tutti | dal `want` comune (`bottega/lib/want.rkt`) passa solo luogo; consegna e release rifanno tutto | M3 | *fatto il `want`*: un mondo come valore non toglie ai teoremi le richieste tipate, perché `Req` resta aperta. Resta dare a release una riflessione: chiedere al registro, al bucket, al Parameter Store |
| tutti | niente dice il grado: un piano descritto e un `exec` hanno lo stesso `Cmd` | M4 | da progettare, come proposizione sulle storie (al modo di `Precedes`) e non come indice di `Cmd`; quando il permesso di `IDEA.md` la consuma |
| banco | il banco di lavoro e il mondo dei processi hanno un nome solo, e `banco/lib/posix.rkt` è il vocabolario di base | M4 | separarli: i processi sono un mondo, il meno garantito |
| disegno | costruire è già descrivere (`Container`, `Directory`); consegnare (export, publish, git, ArgoCD, AWS) sono atti messi in fila | M1, M2 | artefatti con ciò di cui hanno bisogno, e dove devono trovarsi |
| affresco | la vista dice con quali tag, non che cosa si offre | M1 | una vista astratta, con l'HTML e il terminale come proiezioni |
| bottegaos | la riflessione confronta i nomi, in un verso solo | M2 | dichiarato e vivo, nei due versi |
| bottega | un `want` che riosserva e fallisce non dice quale descrizione non vale | M2 | *fatto* per le descrizioni: una che non si può realizzare dice quale bersaglio non trova posto (`bottega/lib/order.rkt`), la prova non si scrive (dove è attesa una descrizione la dà il controllo), e `auto` confuta per identità. La regola sotto: lo scope riguarda ciò che si scrive, ciò che lo completa lavora per identità |
| tutti | ciò che si vuole dipende da una risposta: `(bind (glob "*.go") …)`, `(bind (read-as Package …) …)` negli script di banco. Chi descrive non ha `bind` | M1 | un mondo per quella forma, o un atto confinato (M4). È il limite dell'IFD: va tenuto, non aggirato |

Le righe di bottega dicono dove il nucleo non regge ancora. Il resto (kernel, positività,
copertura, livelli) ha retto a un giro di programmi scritti per romperlo (2026-12-03).

## L'ordine

Ogni passo lascia i test verdi e il cookbook invariato, oppure ne mostra la differenza.

1. **L'API per leggere i valori (B5).** Uno spostamento meccanico: nessun comportamento cambia.
2. **La regola valore ↔ dato (B4).** Prospettiva scrive con essa, banco e ponteggio leggono con
   essa. I golden di prospettiva devono restare identici.
3. **Un linguaggio solo (L5).** *Fatto*, sul branch `prova/banco-disegno`.
4. **Il piano comune e l'esito (B2, B3).** *Fatto*: disegno, banco e ponteggio sono mondi del
   piano comune, e al prompt di banco si scrivono e si compongono senza `require`.
5. **Il tipo dice chi esegue (B6).** *Fatto*: ogni passo è una riga della tabella.
6. **I tre momenti (B7)** in ogni mondo.
7. **Affresco nei due versi.** *Fatto*: `open` porta un programma dentro un piano, cioè dentro
   banco, e `update` restituisce un piano.
8. **Nascondere il come (M6).** *Fatto* per disegno: `(export …)`, le sue librerie e il suo
   cookbook. Resta banco: prima chiudere il suo livello (che cosa dà una domanda), poi il prompt, e poi
   la regola invertita.
9. **Il `want` comune (M3).** *Fatto*: `bottega/lib/want.rkt`. Resta chi non osserva.
10. **Smontare una stringa (L3).** *Fatto quanto serviva*: `groups`, una primitiva generica. I
    lettori dei letterali restano nel nucleo (riga dei debiti).
11. **Un mondo per git (M2).** *Fatto*: `banco/lib/git.rkt`, sul `want` comune. Resta il prompt:
    finché vede `exec`, il mondo è una scelta e non l'unica strada.
12. **Disegno come stati voluti (M1).** *Fatto* per il cookbook: `disegno/lib/release.rkt`.
13. **Il primo caso confinato e i gradi (M4)**: un editor, con il permesso di `IDEA.md`.
14. **La vista di affresco (M1).**
