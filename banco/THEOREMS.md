# Teoremi sui piani

Una garanzia come «`release` esegue i test prima del deploy» si scrive come claim e si prova:

```lisp
(claim release (Cmd Out))
(define release
  (then (go "test" "./...")
        (then (docker "push" "registry.example.com/shop-api:1")
              (kubectl "apply" "-f" "k8s/"))))

(claim tested-before-deploy (Precedes (program? "go" "test") (program? "kubectl" "apply") release))
(define tested-before-deploy auto)
```

Il piano è un dato (L1), quindi la proprietà è una funzione sul piano e il teorema è un termine
(L2). Non serve un linguaggio a parte, e il nucleo non cresce (L3). Questa bozza dice che cosa
c'è già, che cosa manca perché l'esempio sopra si possa scrivere, e in che ordine farlo.

## 1. Che cosa c'è

In `disegno/lib/dagger.rkt` ci sono già:
- `histories`: le storie di un piano;
- `Event`, con i casi `seen`, `did` e `unknown`;
- `Before` e `Precedes`;
- `Described`.

Sul piano comune, `auto` le prova calcolando: lo fa la ricetta 03 (`test-prima-di-publish`),
per ogni sorgente. `PRINCIPLES.md` (B2) dice che le storie e i teoremi d'ordine «sono definiti
una volta sola, sul piano comune». È vero per il piano, ma gli eventi sono solo di Dagger.

**Limiti.**

- **L-1. Gli eventi sono solo di Dagger.** `did` prende un `Effect`, e `seen` un `Observation`.
  Una richiesta di banco, come `(process p)`, `(chdir d)` o `(keep f v)`, cade nel caso `_` di
  `histories` e non lascia traccia. L'esempio sopra oggi è vero a vuoto: non vede né i test né
  il deploy.
- **L-2. Tentato e riuscito si confondono.** `then` e `bind` vanno avanti solo su `done` (B3).
  Quindi un evento seguito da un altro, nella stessa storia, è riuscito. `attempt` invece
  prosegue anche se il passo fallisce, eppure le sue storie sono quelle del passo:
  `(then (attempt (go "test")) deploy)` soddisfarebbe `Precedes` anche con i test rossi. Oggi
  `Precedes` vuol dire «dopo che è stato chiesto», che per «i test sono passati» non basta.
  `or-else` ha lo stesso problema dalla parte opposta: il secondo ramo segue un primo che è
  fallito.
- **L-3. `bind` è `unknown`.** Dopo un `bind` la storia non si conosce prima di partire, e
  nessuna proprietà d'ordine lo ammette. In banco però `bind` è dappertutto, anche dove non
  sceglie niente: `stdout` è `(bind c (λ (o) (ret (Out.stdout o))))`, e la risposta si
  trasforma ma non decide il passo dopo. Con le regole di oggi un piano che usa `stdout` non
  ha teoremi d'ordine decidibili.

## 2. La proposta

**T1. Le storie si spostano sul piano comune, e un evento è una richiesta della tabella.**
`histories`, `Before` e `Precedes` passano in `bottega/lib/plan.rkt`, oppure in un
`bottega/lib/histories.rkt` accanto. Un evento porta la richiesta così com'è:

```lisp
(data Event : (Type 1)
  (did     : (∀ ((A Type)) (→ (Req A) Event)))   ; chiesta e riuscita: un passo dopo l'ha seguita
  (tried   : (∀ ((A Type)) (→ (Req A) Event)))   ; chiesta, e l'esito non decide (attempt, il primo di or-else)
  (seen    : (→ Observation Event))              ; un branch su un'osservazione, nel ramo sì
  (unknown : Event))
```

`Event` sta in `Type 1` perché contiene una `Req`. Con il polimorfismo di universo, già fatto
in `level.rkt`, `List Event` si scrive. Un predicato guarda dentro la richiesta con `match`,
come fa già `argocd-command?`:

```lisp
(claim program? (→ String String Event Bool))   ; (program? "kubectl" "apply")
```

Il predicato vede l'argv dei programmi di un `Proc`: il primo programma di una `into` e i suoi
argomenti. Gli effetti di disegno restano `(did (effect e))`, e `apply!`, `publish?` e gli altri
diventano predicati sulla richiesta. Ogni mondo aggiunge i suoi predicati, e nessuno aggiunge
casi a `Event`, perché la tabella è già una.

**T2. Riuscito e tentato sono distinti.**
- `then`, `bind` e `branch` sulla condizione danno `did`, perché il passo dopo esiste solo se
  quello prima è riuscito.
- `attempt` dà `tried`.
- `or-else` dà le storie di `a`, più le storie di `a` con gli eventi segnati `tried` seguite da
  quelle di `b`.

`Precedes` e `Before` contano solo i `did`. Così `(then (attempt (go "test")) deploy)` non
soddisfa più `Precedes`, ed è giusto. L'ultimo evento di una storia è `did` anche se può fallire:
non importa, perché nessuno viene dopo.

**T3. Un passo che trasforma la risposta senza leggerla per decidere: `map`.**
Questo è il punto da decidere.
- **Opzione A (consigliata).** Un costruttore di `Cmd`, `(map f c)`: le storie di `map f c`
  sono quelle di `c`. `stdout`, `lines` e il ritorno di `each` si scrivono con `map`, e
  `read-as` e `read-term` restano come sono, perché anche loro esistono per questa ragione:
  trasformano una risposta senza farle scegliere il passo dopo. È un costruttore in più nel
  piano comune, non nel nucleo. `apply` lo esegue in una riga, e a secco è invisibile. `bind`
  resta per quando la risposta decide davvero, e lì vale «per ogni risposta» (T4).
- **Opzione B.** Niente `map`: le proprietà dei piani con `stdout` si provano a mano, per
  struttura. È corretto, ma per un uso quotidiano costa troppo.

**T4. Dove la risposta decide: per struttura.**
Un `bind` che sceglie il passo dopo dalla risposta, per esempio `(bind (glob "*.go") (λ (fs)
(for-each … fs)))`, non ha una lista finita di storie. Lì la proprietà si scrive come
predicato induttivo sul piano: per un `bind`, vale per `c` e per ogni `x` vale per `(k x)`. Si
prova a mano, come una legge della libreria (`map-++` nella ricetta 06). `auto` non ci arriva,
e lo dice: «per ogni risposta» non si calcola.

**T5. Al prompt è una riga come le altre.**
`(claim …)` seguito da `(define … auto)` funziona già al prompt e in uno script, come ogni
definizione. Una garanzia che non vale è una riga rifiutata, e niente parte. Non serve
`,prove`.

## 3. Che cosa resta fuori, e lo si dice

- **Il mondo oltre l'exit code.** `did` vuol dire che il processo è uscito con 0. Che
  `kubectl apply` abbia davvero portato il cluster dove si voleva lo dice il cluster: semmai
  un'osservazione (`seen`), come i probe di disegno.
- **Dentro un programma.** `(sh "-c" "go test && kubectl apply …")` è un solo evento, e il suo
  argv è una stringa. Il predicato vede che c'è `sh`, non quello che `sh` fa. Il teorema vale
  per il piano, non per la shell che il piano chiama.
- **Le definizioni svolte.** Il teorema si prova sulla forma normale. `program?` guarda l'argv
  che il piano chiede, quindi `(define go (command "go"))` è trasparente: si guarda il nome del
  programma, non il nome bottega.

## 4. Stato (2026-12-03): fatto

Decisioni: T3 con un costruttore (A), e `or-else` esatto. Rispetto a quanto scritto sopra, tre
differenze:

- **`fmap`, non `map`.** `map` è quello delle liste, e al prompt i due nomi si scontrerebbero.
  `(fmap f c)` sta in `Cmd`, `apply` lo esegue, e `,plan` lo ripiega da sé:
  `(stdout (git "status"))`. Con `fmap` sono scritti `stdout` e `succeeds?`. `each` resta un
  `bind` per elemento, perché per raccogliere due risposte servirebbe un secondo costruttore.
  `lines` è una funzione pura, non un passo.
- **I fallimenti sono esatti.** Dove `a` può fallire (sotto `attempt`, o il primo ramo di
  `or-else`) le storie sono i suoi prefissi: le richieste prima sono `did`, quella che fallisce è
  `tried`. Segnare `tried` tutto `a` avrebbe perso l'ordine interno: con
  `(or-else (then test deploy) (fail …))` il deploy fallito viene dopo test riusciti.
- **I predicati sono sugli eventi** (`→ Event Bool`), e li costruisce il mondo che ha la riga:
  `(effect? f)` in `disegno/lib/dagger.rkt`, `(process? f)` in `banco/lib/proc.rkt` (con la tabella
  aperta, il piano comune non conosce nessuna riga). Anche `Before` prende un predicato sugli
  eventi: `seen` porta una richiesta qualunque, e `test?` di disegno è `(sees? test!?)`. Le righe dei
  teoremi delle ricette 03, 08, 09 e 10 sono rimaste uguali. Cambiano solo le definizioni dei predicati (`publish?`, `apply?`,
  `git-command?`, `aws-command?`, `argocd-command?`, `ssm?`, `targets?`).

In banco c'è `(program? "go" "test")`. I test sono in `tests/banco.rkt`: `then` passa,
`attempt` e `or-else` sono rifiutati, `or-else` con `fail` passa, `stdout` resta decidibile.
Sul sito c'è la sezione «A guarantee is a line». La ricetta del cookbook non l'ho fatta: la
sezione del sito è già un esempio controllato.
