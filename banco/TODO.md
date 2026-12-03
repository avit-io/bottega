# banco: da fare

Le cose che mancano per usarlo ogni giorno, nell'ordine in cui le farei. Il perché sta in
`ARCHITECTURE.md`.

## Ridotto ai principi

- [x] **La riga è il termine scritto.** Niente riscrittura del prompt: un programma è
      `(run (exec "git" (list "status")))`. Tolti i nomi presi dal `PATH`, `Proc` diverso dentro e
      fuori `into`, `glob` steso tra gli argomenti, il programma nudo, `(cd)` come casa, `host`
      reso assoluto alla scrittura, il `Proc` che parte da solo, `exit`. Erano impalcatura: il
      significato della riga dipendeva dal mondo, e la sessione salvata non era lo stesso programma.
- [x] **Un comando come funzione dei suoi argomenti.** `(define git (command "git"))`, poi
      `(git "status")`: l'arità la calcola il tipo `Fn` della prelude, gli argomenti scelgono `n`.
- [x] **Un programma è una descrizione.** Si compone in pipe e file, `(into (git "log") (grep
      "fix"))`; `run` è una coercione dichiarata, e una riga di banco è un passo.
- [x] **Gli strumenti del luogo come nomi (P5).** La porta esporta `PONTEGGIO_TERM`, il termine
      della issue; il prompt ne prende `the-place` e i nomi che non ha (`Place.tools`,
      `converged`…), e ogni strumento che il luogo dichiara diventa `(define jq (command "jq"))`,
      salvato in testa alla sessione come l'init. Un nome che il prompt ha già resta il suo:
      `Service` e `Secret` sono anche di Dagger, `enter` è la richiesta. Le utility POSIX restano
      della casa: il luogo aggiunge, non toglie.
- [x] **`require` relativo.** Un `require` relativo è dal file in cui è scritto: in uno script, la sua
      directory. Al prompt (e nell'init, che apre la sessione salvata) non c'è un file, e la sessione
      salvata lo risolverebbe da un'altra directory: è rifiutato. Si richiede per nome, dalle
      `collections` della casa (`bottega.lib.banco { collections = [ ./lib ]; }`), o con un percorso
      assoluto, `(file "/…")`. Niente riscrittura al salvataggio: la sessione resta la riga scritta.

## Uso quotidiano

- [x] **Variabili d'ambiente.** `(setenv "K" "v")` è un passo, come `cd` (riga `environment`);
      `(getenv "K")` una richiesta (riga `variable`, `Maybe String`).
- [x] **Glob.** `(glob "*.go")` è una richiesta (riga `matches`), `Cmd (List String)`, ordinata;
      i percorsi vanno tra gli argomenti con `bind` e `++`.
- [x] **Completamento con Tab, per nome.** I nomi in scope.
- [x] **I comandi di base.** `banco/lib/posix.rkt` dichiara le utility POSIX e `git` come `Command`,
      nel vocabolario del prompt: `(ls "-la")` al prompt nudo. Il resto è della casa o del luogo.
      Un nome dichiarato nasconde un nome corto di un altro mondo: `git` non è più `Query.git`.
- [x] **I campi radice di Dagger come nomi corti.** `(http "…")` al prompt era `Query.http`: la
      regola dei nomi corti sceglie col tipo del primo argomento, e per `Query.*` quello non è un
      `self` ma un argomento (`url`). Ora `T.f` si scrive `f` solo se `T` è un tipo in scope e il
      primo argomento ha quel tipo (`elab.rkt`, `qualified`): `Query` non è un tipo.
- [x] **Il vocabolario della casa.** `bottega.lib.banco { init = ./init.banco; }`: un file
      di banco di definizioni, letto prima della prima riga e scritto in testa alla sessione.
- [x] **File.** `write-to`, `append-to`, `read-from`: costruttori di `Proc`, come `into`. I file
      si aprono prima che parta un processo.
- [x] **Liste.** `for-each` (un passo per elemento) ed `each` (ne raccoglie le risposte). Una
      lista di piani non si scrive: `List` vuole un `Type`, `Cmd` è un universo su.
- [x] **Testo.** `lines`, `trim`.
- [x] **`||`.** `(or-else a b)`, forma di controllo del piano: se `a` fallisce, `b`, con la sua
      risposta; `a` parla al terminale. Ha preso il posto di `otherwise` (pulisci e rilancia),
      che nessuno usava: si scrive `(or-else a (then pulizia (fail "…")))`.
- [x] **stderr.** `(errors-to "f" p)` per ogni programma di `p`; `(quiet p)` lo butta.
- [x] **Argomenti.** `args : Cmd (List String)`, una richiesta (riga `arguments`): `banco script.banco a b`.
- [x] **Prompt su due righe, come nu.** Una riga di contesto colorata (la directory, il branch
      letto da `.git/HEAD`, la issue, `✗` e la durata del passo prima), poi l'indicatore `❯`
      senza colore: expeditor riempie le righe dopo la prima con la lunghezza grezza del prompt,
      escape compresi, e una riga colorata si romperebbe.
- [x] **Prompt configurabile.** La riga di contesto è un termine, `prompt-line : Cmd (List Part)`
      (`banco/lib/prompt.rkt`): la casa lo ridefinisce nel suo init. Le parti che banco conosce
      (`cwd`, `git-branch`, `place-issue`, `last-status`, `last-duration`) le riempie quando le
      mostra; `(painted accent "…")` è un testo della casa, nei toni di Ocra. Un `Cmd`, quindi una
      parte può venire dal mondo: `(getenv "AWS_PROFILE")`. L'indicatore `❯` è fisso.
- [x] **Errori leggibili.** Al terminale il posto si segna sotto la riga appena scritta (`^^^`),
      non con `banco:9:33`; un nome sconosciuto propone i nomi in scope a un errore di battitura
      (`did you mean git?`); dove si aspetta un tipo che una coercione costruisce, l'errore dice
      da che cosa (`expected Argv (or String, Abs, (List String))`).
- [x] **Valori nei file.** `(save "f" v)` e `(load T "f")` (righe `keep` e `contents`, senza `cat`): la stampa, riletta con il suo tipo
      (`PRINCIPLES.md`, B8). La riga `✗` è la stampa del `Failure`.
- [-] **Job.** Non si fa (decisione 2026-12-03): tmux basta. Ctrl-Z non ferma niente: banco è il capo della sessione, il suo gruppo è orfano e
      il kernel scarta gli stop. Servirebbero un gruppo per pipe, `tcsetpgrp` e un `waitpid` con
      `WUNTRACED`, che Racket non dà. tmux copre il «lascio lì e torno»; da fare se manca davvero.
- [x] **Tab sui percorsi.** Dentro una stringa Tab completa un percorso, dalla directory dei
      passi: una directory prende `/`, un file chiude la stringa; più candidati, la parte comune,
      poi uno per Tab. Fuori dalle stringhe resta il completamento dei nomi.
- [x] **Una lista tra gli argomenti.** Un argomento di un comando è un pezzo di argv
      (`bottega/lib/argv.rkt`, comune con disegno): una parola, un percorso, o le parole di una
      lista, `(wc "-l" fs)`. Un `λ` si elabora dopo gli argomenti che dicono il tipo del suo
      argomento, così `(for-each (λ (f) (wc "-l" f)) fs)` vede `f : String`.
- [x] **Completamento con Tab, per tipo.** Un `TODO` al posto della parola che si scrive, e il
      checker dice l'obiettivo (`goal-probe`, R2); le proposte sono i nomi, in scope o legati nella
      riga, che si controllano contro di esso (una coercione vale: una `String` è un pezzo di argv).
      Dove il tipo non dice niente (al posto dell'operatore, o nessun nome va) Tab propone tutti i nomi.
      Dopo i nomi propone le funzioni che, applicate a uno, due o tre argomenti, danno il tipo:
      `(the String tr` Tab dà `(trim `. Solo a parola iniziata: senza, una funzione polimorfa va
      bene ovunque e la lista non dice niente.
- [x] **`,plan e` e `,type e`.** Sono un'entrata sola: `e` si legge dalla stessa riga, e
      l'editor non lo chiede più.
- [x] **Colore della riga, forma leggera.** Per tipo di parola, negli slot ANSI che Ocra dà ai
      suoi ruoli (`ansi-roles`): letterali `syn-value`, parentesi e commenti `syn-paren`, errori
      `cinabro`, nomi inchiostro.
- [x] **Colore della riga per ruolo.** Per ciò che fa, dallo scope della sessione: l'operatore
      `syn-apply`, i tipi `syn-type` (P10), i letterali e i percorsi `syn-value`, `TODO`
      `syn-special`. I tasti che cambiano la riga la ridipingono dopo il colore lessicale di expeditor.
      Un nome fuori scope resta inchiostro, non cinabro: i nomi corti (`T.f` scritto `f`) e le
      variabili di un `λ` li conosce solo l'elaboratore.

## Il luogo

- [x] **Dove si cerca un programma.** Quando il passo parte: gli strumenti della issue
      (`PONTEGGIO_PATH`, che la porta esporta), poi quelli della casa (`BANCO_HOME_PATH`, dai
      pacchetti di `bottega.lib.banco { home = [ … ]; }`), poi il `PATH`.
- [x] **Banco come porta, provato dentro bwrap.** `PONTEGGIO_SHELL=banco`: gli strumenti del
      luogo si trovano (`PONTEGGIO_PATH`), l'ambiente arriva esportato, `cd` nei montaggi, Ctrl-C
      ferma il processo e non banco, la sessione si salva nello stato della casa. Il nome della
      sessione non usa più il pid: nel namespace di bwrap ogni banco è il 2.

## Gli altri mondi

- [x] **Disegno dentro banco.** Si scrive al prompt senza `require`, e si compone con i processi
      nello stesso piano (`PRINCIPLES.md`, L5).
- [x] **Entrare in un luogo.** `(enter "issues/42")` chiama `ponteggio enter`.
- [x] **La sessione di Dagger, quando serve.** Si apre al primo passo che la chiede (`dagger
      session`, come gli SDK) e si chiude con banco; il motore è quello di bottega, se serve.
- [x] **Affresco dentro banco.** `(open p)`: la pagina è una richiesta del piano (`page`), servita
      su una porta libera; il passo restituisce il valore che la pagina dichiara (`result`).
- [x] **Stampa ripiegata.** `,plan` mostra la forma normale ripiegata sui nomi in scope: ogni
      `define` è uno schema (il corpo applicato a dei buchi, calcolato), e dove il piano lo contiene
      e il nome è più corto si scrive il nome: `(ask (process p))` è `(run p)`, un nome curato di
      Dagger nasconde i suoi argomenti di default. I buchi passano anche per le coercioni, così la
      stampa si rilegge: `(git "status")`, `(wc "-l" fs)` (`bottega/apply.rkt`, `show-plan`).
      Una ricorsione su una lista concreta (`for-each`) resta svolta: lo schema si ferma sul buco.

## Dopo

- [x] **Teoremi sui piani.** `THEOREMS.md`: `(Precedes (program? "go" "test") (program? "kubectl" "apply") release)`
      si prova con `auto`; una richiesta conta solo se riuscita; `fmap` tiene decidibili i piani con `stdout`. I piani
      sono dati, quindi si possono scrivere.
