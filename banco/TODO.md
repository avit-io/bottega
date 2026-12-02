# banco: da fare

Le cose che mancano per usarlo ogni giorno, nell'ordine in cui le farei. Il perché sta in
`ARCHITECTURE.md`.

## Uso quotidiano

- [ ] **Variabili d'ambiente.** Al prompt non si può ancora impostarne una. Per ora si usa
      `(env "K=v" "comando")`. La forma giusta è probabilmente un passo del piano, come `cd`.
- [ ] **Glob.** `(ls "*.go")` non viene espanso. La forma giusta è una funzione `(glob "*.go")`,
      che diventa una `List String`: non un'espansione nascosta.
- [ ] **Completamento con Tab.** Si mette un `TODO` dove sta il cursore e si chiede al checker
      l'obiettivo. Le proposte sono i nomi in scope che hanno il tipo giusto (R2).
- [ ] **`,plan e` e `,type e`.** L'editor ristampa `e` con un nuovo prompt. È solo una
      scomodità.
- [ ] **Colore della riga per ruolo.** Oggi expeditor colora la riga come Racket. Va colorata
      con i ruoli di Ocra, dopo il controllo (P10).

## Il luogo

- [ ] **Strumenti dal luogo (P5).** I comandi devono essere gli strumenti dichiarati dalla
      issue, non tutto il `PATH`. Un comando non dichiarato va rifiutato prima di eseguire.
- [ ] **Banco come porta, provato dentro bwrap.** Con `PONTEGGIO_SHELL` pronto: verificare
      il percorso nel luogo, l'ambiente esportato e Ctrl-C.

## Gli altri mondi

- [ ] **Disegno dentro banco.** È un requisito (L2), e arriva con il piano comune: vedi
      `PRINCIPLES.md`, «L'ordine», passo 3.

## Dopo

- [ ] **Teoremi sui piani.** Per esempio: `release` esegue i test prima del deploy. I piani
      sono dati, quindi si possono scrivere.
