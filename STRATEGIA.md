# Strategia di Hedging – Brent Asian Collar

## 1. Obiettivo

Il progetto sviluppa una strategia di copertura dinamica (*dynamic hedging*) di un portafoglio composto da opzioni Asian su Brent crude oil.

La struttura iniziale è un **zero-cost collar**, costruito combinando:

- Acquisto di una Put Asian;
- Vendita di una Call Asian.

L'obiettivo è replicare e coprire nel tempo il rischio di mercato della struttura attraverso una combinazione di futures e opzioni vanilla sui contratti Brent.

Il portafoglio ha un nozionale iniziale pari a **1.000.000 di barili**.

## 2. Struttura del Collar

Il payoff della struttura a scadenza è:

\[
\Pi_T =
\max(K_{\mathrm{put}}-\bar{S},0)
-
\max(\bar{S}-K_{\mathrm{call}},0)
\]

dove:

- \(\bar{S}\) è la media aritmetica dei prezzi osservati durante il periodo di fixing;
- \(K_{\mathrm{put}}\) è lo strike della Put;
- \(K_{\mathrm{call}}\) è lo strike della Call.

Lo strike della Call è fissato a:

\[
K_{\mathrm{call}}=78
\]

Lo strike della Put viene invece determinato imponendo che il valore iniziale delle due opzioni sia uguale:

\[
V_{\mathrm{put}}(K_{\mathrm{put}})
=
V_{\mathrm{call}}(K_{\mathrm{call}})
\]

In questo modo il valore iniziale netto del collar è prossimo a zero.

La soluzione numerica dello strike della Put viene successivamente convertita in uno strike intero, scegliendo tra floor e ceiling quello che minimizza il valore assoluto del costo residuo della struttura.

## 3. Modellizzazione del Basket Asian

Il sottostante della struttura è un basket composto da due contratti futures Brent:

- COJ21 – April 2021;
- COK21 – May 2021.

Il periodo di fixing è febbraio 2021.

Le date di fixing vengono suddivise tra i due contratti secondo la convenzione di roll adottata:

- Il contratto April 2021 viene utilizzato fino al 24 febbraio 2021 incluso;
- Il contratto May 2021 viene utilizzato per i fixing del 25 e 26 febbraio 2021.

Il prezzo medio del basket è quindi costruito combinando le osservazioni dei due futures:

\[
\bar{S} =
\frac{1}{N}
\left(
\sum_{i=1}^{N_{\mathrm{Apr}}}F_{\mathrm{Apr},i}
+
\sum_{j=1}^{N_{\mathrm{May}}}F_{\mathrm{May},j}
\right)
\]

dove:

\[
N=N_{\mathrm{Apr}}+N_{\mathrm{May}}
\]

Nel caso considerato, il calendario comprende 20 date di fixing: 18 associate al contratto April e 2 al contratto May.

## 4. Calibrazione del Modello

La valutazione delle opzioni viene effettuata attraverso un modello Monte Carlo basato su dinamiche lognormali correlate dei due futures.

Le volatilità vengono ricavate dalle superfici di mercato attraverso l'inversione della formula Black-76.

Per ciascun contratto viene calibrata una curva di volatilità in funzione del log-moneyness:

\[
x=\log\left(\frac{K}{F}\right)
\]

La curva utilizzata nel modello è una funzione polinomiale di terzo grado.

La dipendenza tra i due futures è rappresentata da una correlazione stimata mediante una finestra temporale expanding, aggiornata progressivamente con le osservazioni storiche disponibili.

La simulazione Monte Carlo permette di stimare il valore delle opzioni Asian, per le quali il payoff dipende dalla media dei prezzi osservati durante il periodo di fixing.

Per ridurre l'errore statistico della simulazione vengono utilizzate anche variabili antitetiche (*antithetic variates*).

## 5. Strategia di Copertura

La copertura viene costruita attraverso una combinazione di futures e opzioni vanilla sui contratti April e May.

Il principio è quello di neutralizzare, per quanto possibile, le principali esposizioni del portafoglio rispetto ai fattori di rischio di mercato.

In particolare, la strategia considera:

- **Delta:** sensibilità del valore del portafoglio alle variazioni dei prezzi futures;
- **Vega:** sensibilità del valore del portafoglio alle variazioni della volatilità implicita.

Il calcolo delle posizioni di copertura tiene conto delle caratteristiche degli strumenti negoziabili, delle rispettive dimensioni contrattuali e delle condizioni di mercato.

Le quantità teoriche vengono determinate dal modello; le quantità effettivamente negoziabili vengono successivamente arrotondate a numeri interi di contratti.

La strategia è ricalcolata nel tempo utilizzando le nuove informazioni di mercato disponibili.

## 6. Backtesting

Il backtesting copre il periodo compreso tra il 6 gennaio 2020 e il 26 febbraio 2021.

Vengono confrontate quattro frequenze di ribilanciamento:

| Strategia | Frequenza |
|---|---:|
| Daily | 1 giorno di trading |
| 2-day | 2 giorni di trading |
| 5-day | 5 giorni di trading |
| 10-day | 10 giorni di trading |

Il backtest considera:

1. Aggiornamento giornaliero dei dati di mercato;
2. Ricalibrazione delle volatilità e della correlazione;
3. Ricalcolo delle esposizioni e delle posizioni target;
4. Ribilanciamento secondo la frequenza prevista;
5. Mark-to-market giornaliero delle posizioni;
6. Applicazione dei costi di transazione;
7. Accumulo degli interessi sul saldo di cassa.

Sono inoltre gestiti gli eventi specifici legati alla chiusura del contratto April e alla liquidazione finale del portafoglio.

### Copertura teorica e copertura eseguibile

Il backtest distingue due configurazioni:

- **Theoretical:** utilizza le quantità teoriche, senza vincoli di arrotondamento;
- **Executable:** utilizza quantità intere di contratti, rappresentando una strategia effettivamente implementabile.

Questa distinzione permette di valutare l'impatto dei vincoli operativi sulla performance della copertura.

## 7. Misure di Performance

Le strategie vengono confrontate attraverso i seguenti indicatori:

| Indicatore | Significato |
|---|---|
| Total P&L | Profitto o perdita cumulata della strategia |
| Mean Squared Daily P&L (MSE) | Media dei quadrati dei P&L giornalieri, utilizzata come misura dell'errore di copertura |
| Transaction Costs | Costi complessivi di negoziazione |
| Turnover | Volume complessivo delle operazioni di ribilanciamento |
| Mean Residual Risk | Rischio residuo medio della copertura |

L'MSE è particolarmente importante perché permette di valutare la dispersione dei P&L giornalieri rispetto all'obiettivo di copertura.

Il confronto tra le diverse frequenze consente di analizzare il trade-off tra:

- Maggiore frequenza di ribilanciamento e migliore controllo del rischio;
- Minore frequenza di ribilanciamento e riduzione dei costi di transazione.

## 8. Validazione

I risultati del backtesting sono sottoposti a controlli indipendenti per verificare la correttezza delle principali componenti:

- Calendario dei fixing e allocazione dei contratti;
- Mark-to-market dei futures;
- Mark-to-market delle opzioni;
- Calcolo dei costi di transazione;
- Calcolo degli interessi sul saldo di cassa;
- Riconciliazione del P&L giornaliero e cumulato;
- Corretta applicazione del calendario di ribilanciamento;
- Liquidazione finale delle posizioni.

L'obiettivo è verificare che il risultato economico complessivo sia coerente con le singole componenti che lo determinano.

## 9. Considerazioni Finali

La strategia consente di analizzare come la frequenza di ribilanciamento influenzi l'efficacia della copertura dinamica di un'opzione Asian.

Una frequenza elevata può migliorare il controllo delle esposizioni di mercato, ma comporta generalmente maggiori costi di negoziazione.

Una frequenza più bassa riduce invece il turnover, ma lascia il portafoglio maggiormente esposto alle variazioni di mercato tra due successivi ribilanciamenti.

La scelta della frequenza ottimale deve quindi considerare congiuntamente il P&L, l'MSE, i costi di transazione e il rischio residuo.

---

*Nota metodologica: le opzioni sono trattate attraverso l'approssimazione europea Black-76 per l'estrazione delle volatilità implicite. Non viene applicata una correzione esplicita per il premio di esercizio anticipato delle opzioni americane.*
