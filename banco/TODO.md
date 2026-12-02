# banco: da fare

Le cose che mancano per usarlo ogni giorno, nell'ordine in cui le farei. Il perché sta in
`ARCHITECTURE.md`.

## Uso quotidiano

- [x] **Variabili d'ambiente.** `(setenv "K" "v")`, un passo del piano come `cd` (riga
      `environment`). Leggerne una dal piano non c'è ancora: i processi la vedono.
- [x] **Glob.** `(glob "*.go")` è una richiesta (riga `matches`), `Cmd (List String)`, ordinata;
      nessun risultato è la lista vuota. Tra gli argomenti di un programma il prompt la chiede prima
      e ne stende i percorsi, e `,plan` mostra il `bind`.
- [x] **Completamento con Tab, per nome.** I nomi in scope e i programmi del `PATH`.
- [ ] **Completamento con Tab, per tipo.** Si mette un `TODO` dove sta il cursore e si chiede al
      checker l'obiettivo; le proposte sono i nomi che hanno il tipo giusto (R2). L'editor di riga
      (expeditor) passa al completatore solo il prefisso, non la riga: serve un tasto Tab nostro.
      Anche i percorsi dentro una stringa: expeditor li ha disattivati.
- [ ] **`,plan e` e `,type e`.** L'editor ristampa `e` con un nuovo prompt. È solo una
      scomodità.
- [ ] **Colore della riga per ruolo.** Oggi expeditor colora la riga come Racket. Va colorata
      con i ruoli di Ocra, dopo il controllo (P10).

## Il luogo

- [x] **Strumenti dal luogo (P5).** Dentro un luogo i nomi sono gli strumenti della issue
      (`PONTEGGIO_PATH`, che la porta esporta) e quelli della casa (`BANCO_HOME_PATH`, dai pacchetti
      di `bottega.lib.banco { home = [ … ]; }`). Un altro programma è rifiutato prima di eseguire;
      `(exec "nome" …)` resta la porta di servizio.
- [ ] **Banco come porta, provato dentro bwrap.** Con `PONTEGGIO_SHELL` pronto: verificare
      il percorso nel luogo, l'ambiente esportato e Ctrl-C.

## Gli altri mondi

- [x] **Disegno dentro banco.** Si scrive al prompt senza `require`, e si compone con i processi
      nello stesso piano (`PRINCIPLES.md`, L5).
- [x] **Entrare in un luogo.** `(enter "~/issues/42")` chiama `ponteggio enter`.
- [x] **La sessione di Dagger, quando serve.** Si apre al primo passo che la chiede (`dagger
      session`, come gli SDK) e si chiude con banco; il motore è quello di bottega, se serve.
- [ ] **Affresco dentro banco.** `open` come riga della tabella: il programma si apre come pagina,
      e il passo restituisce il valore che la pagina dichiara (`PRINCIPLES.md`, B2).
- [ ] **Stampa ripiegata.** `,plan` mostra il piano in forma normale, con tutte le definizioni
      svolte. Va ripiegato sui nomi in scope, e senza gli argomenti di default.

## Dopo

- [ ] **Teoremi sui piani.** Per esempio: `release` esegue i test prima del deploy. I piani
      sono dati, quindi si possono scrivere.
