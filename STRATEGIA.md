# Strategia di Hedging e Backtesting

## 1. Obiettivo

L'obiettivo è coprire dinamicamente il rischio di un portafoglio composto da:

- Long Put Asian;
- Short Call Asian.

Il portafoglio ha un nozionale di **1.000.000 di barili** ed è riferito ai futures Brent April 2021 (COJ21) e May 2021 (COK21).

La copertura viene realizzata attraverso una combinazione di futures e opzioni vanilla sui due contratti.

## 2. Initial Hedge – `hedge_strategy.m`

La funzione `hedge_strategy.m` determina le posizioni necessarie per coprire le esposizioni del portafoglio.

Il processo si articola nelle seguenti fasi:

1. **Market data:** acquisizione dei dati di mercato e delle informazioni sulle opzioni disponibili.
2. **Pricing:** valutazione della struttura Asian attraverso il modello Monte Carlo calibrato.
3. **Greeks calculation:** calcolo delle principali sensitività del portafoglio, in particolare Delta e Vega.
4. **Hedge construction:** determinazione delle quantità degli strumenti necessari per compensare le esposizioni.
5. **Risk assessment:** calcolo del rischio residuo dopo l'applicazione della copertura.

La strategia considera sia futures sia opzioni vanilla, tenendo conto delle rispettive dimensioni contrattuali e delle condizioni di negoziazione.

Le quantità teoriche vengono confrontate con quelle effettivamente negoziabili, ottenute attraverso l'arrotondamento al numero intero di contratti.

La funzione restituisce:

- Posizioni di copertura;
- Ordini teorici;
- Greeks del portafoglio;
- Diagnostica della copertura, inclusi rischio residuo e condizionamento del sistema.

## 3. Dynamic Hedging – `hedging_backtest.m`

La funzione `hedging_backtest.m` estende la strategia iniziale all'intero periodo di osservazione, simulando la gestione dinamica della copertura.

A ogni giornata di mercato vengono aggiornati:

- Prezzi dei futures e quotazioni delle opzioni;
- Volatility smile;
- Correlazione tra i futures;
- Posizioni target e relative esposizioni di rischio.

Le posizioni vengono effettivamente aggiornate soltanto nelle date previste dal calendario di ribilanciamento.

### Frequenze confrontate

Vengono analizzate quattro politiche di ribilanciamento:

| Strategia | Frequenza |
|---|---:|
| Daily | 1 giorno |
| 2-day | 2 giorni |
| 5-day | 5 giorni |
| 10-day | 10 giorni |

Sono inoltre previsti ribilanciamenti obbligatori in corrispondenza di eventi operativi specifici:

- 23 febbraio 2021: chiusura delle opzioni April;
- 24 febbraio 2021: ultimo fixing assegnato al contratto April;
- 26 febbraio 2021: liquidazione finale di tutte le posizioni.

## 4. Theoretical vs Executable Hedge

Il backtest produce due distinte configurazioni della strategia.

| Configurazione | Descrizione |
|---|---|
| **Theoretical Hedge** | Utilizza le quantità teoriche calcolate dal modello, senza vincoli di arrotondamento. |
| **Executable Hedge** | Utilizza quantità intere di contratti, rappresentando le posizioni effettivamente implementabili. |

Il confronto permette di misurare l'impatto dei vincoli di negoziazione sulla performance della copertura.

## 5. P&L Calculation

Il P&L viene calcolato giornalmente considerando le seguenti componenti:

- **Structure P&L:** variazione giornaliera del valore della struttura Asian;
- **Futures P&L:** mark-to-market delle posizioni futures;
- **Options P&L:** mark-to-market delle posizioni in opzioni;
- **Interest:** interessi maturati sul saldo di cassa;
- **Transaction Costs:** costi sostenuti per l'apertura, la modifica e la chiusura delle posizioni.

Il P&L giornaliero è determinato dalla somma delle componenti economiche, al netto dei costi di transazione.

Il P&L cumulato rappresenta la performance complessiva della strategia durante il periodo di backtesting.

## 6. Performance Analysis

Le diverse frequenze di ribilanciamento vengono confrontate attraverso i seguenti indicatori:

| Indicatore | Significato |
|---|---|
| **Total P&L** | Risultato economico cumulato |
| **Mean Squared Daily P&L (MSE)** | Misura dell'errore di copertura giornaliero |
| **Transaction Costs** | Costi complessivi di negoziazione |
| **Turnover** | Volume complessivo delle operazioni |
| **Mean Residual Risk** | Rischio residuo medio della copertura |

L'analisi permette di valutare il trade-off tra efficacia della copertura e costi di implementazione.

Una frequenza maggiore comporta generalmente un aggiornamento più frequente delle posizioni e un turnover più elevato. Una frequenza inferiore riduce l'attività di negoziazione, ma può lasciare il portafoglio maggiormente esposto alle variazioni di mercato tra due ribilanciamenti.

## 7. Independent Validation

I risultati del backtest sono verificati attraverso script di validazione indipendenti.

I controlli riguardano:

- Correttezza del calendario di ribilanciamento;
- Mark-to-market di futures e opzioni;
- Calcolo dei costi di transazione;
- Calcolo degli interessi;
- Riconciliazione del P&L giornaliero e cumulato;
- Liquidazione finale delle posizioni.

L'obiettivo è verificare la coerenza dei risultati prodotti dalla strategia e dal motore di backtesting.
