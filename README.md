# Progetto di Basi di Dati 2026/27 – Monitoraggio energetico di PMI manifatturiere

Progetto del corso di Basi di Dati (Università degli Studi di Brescia, prof.ssa Rula).
Gruppo: Nabil Touri, Moussa Fofana.

Una società di servizi energetici B2B (ipotetica) segue più aziende manifatturiere.
Il database raccoglie, per ogni cliente, stabilimenti, reparti, linee, macchine e impianti,
i contatori (fiscali e interni) con le letture ogni 15 minuti, i contratti di fornitura e la
produzione (ordini, lavorazioni per turno, fermi macchina). Domande a cui risponde:
quanto consuma ogni reparto e turno, quanta energia serve per ogni pezzo prodotto, quanta
se ne spreca durante i fermi e quanta non è monitorata da nessun sotto-contatore.

## Struttura

```
sql/
  schema.sql          DDL: 18 tabelle, vincoli, funzioni e trigger (PostgreSQL 15+)
  test_vincoli.sql    dati minimi validi + 33 inserimenti che devono essere rifiutati
  dati.sql            dati di esempio generati da scripts/genera_dati.py (novembre 2026)
  query.sql           le query: 3 base, 6 intermedie, 4 avanzate, 2 extra
  ruolo_dashboard.sql utente del database in sola lettura per la dashboard
scripts/genera_dati.py   generatore dei dati (aziende e persone inventate, seme fisso)
dashboard/            dashboard Streamlit in sola lettura (app.py, queries.py)
docs/                 relazione, schema ER, slide
```

## Ricreare il database da zero

Serve un PostgreSQL 15 o successivo: il progetto su Supabase oppure una copia in locale.

### In locale con Docker

```bash
docker run -d --name bd-energia -e POSTGRES_PASSWORD=postgres -p 5432:5432 postgres:17
psql "postgresql://postgres:postgres@localhost:5432/postgres" -f sql/schema.sql
psql "postgresql://postgres:postgres@localhost:5432/postgres" -f sql/test_vincoli.sql
```

L'ultimo comando deve stampare `33 | 0`: 33 violazioni rifiutate, nessuna accettata per errore.
Poi i dati di esempio (4 clienti, 5 stabilimenti, 52 contatori, circa 150.000 letture):

```bash
psql "postgresql://postgres:postgres@localhost:5432/postgres" -f sql/dati.sql
```

Infine le query: `psql "postgresql://postgres:postgres@localhost:5432/postgres" -f sql/query.sql`.

`test_vincoli.sql` e `dati.sql` svuotano e riempiono le stesse tabelle: per avere i dati
di esempio va eseguito `dati.sql` per ultimo. Per rigenerare i dati: `python scripts/genera_dati.py`.

### Su Supabase

1. Copia `.env.example` in `.env` e incolla la connection string del progetto
   (Supabase → Connect → "Session pooler"). Il file `.env` non va mai su GitHub.
2. Esegui gli script:

```bash
source .env
psql "$DATABASE_URL" -f sql/schema.sql
psql "$DATABASE_URL" -f sql/test_vincoli.sql
psql "$DATABASE_URL" -f sql/dati.sql
```

In alternativa `schema.sql` si può incollare nell'editor SQL di Supabase. `test_vincoli.sql`
invece va eseguito con psql, perché usa comandi di psql (`\set`, `\echo`).
Se compare un errore sull'estensione `btree_gist`, attivarla da Database → Extensions.

Le tabelle stanno nello schema `energia`. Per lavorarci da psql:
`SET search_path TO energia;`

## Dashboard

La dashboard (Streamlit) legge il database con un utente in **sola lettura** e mostra i
risultati delle query: consumi giornalieri e per reparto, costo per turno, quota non
monitorata, kWh per pezzo, energia consumata durante i fermi. Sotto ogni grafico c'è
la query che lo genera.

Prima volta, sul database (dopo schema.sql, dati.sql e query.sql):

1. Nell'editor SQL eseguire `CREATE ROLE dashboard_lettura LOGIN PASSWORD '...';`
   con una password generata dal password manager.
2. Eseguire `sql/ruolo_dashboard.sql` (da rieseguire ogni volta che si ricrea lo schema).

In locale:

```bash
pip install -r dashboard/requirements.txt
DATABASE_URL="postgresql://dashboard_lettura:<password>@localhost:5432/postgres" streamlit run dashboard/app.py
```

Online, su Streamlit Community Cloud (gratuito):

1. share.streamlit.io → New app → repository `progetto-db-energia`, file `dashboard/app.py`.
2. In "Advanced settings" → Secrets:
   ```toml
   DATABASE_URL = "postgresql://dashboard_lettura.<id-progetto>:<password>@<host-del-pooler>:5432/postgres"
   ```
   Con il pooler di Supabase il nome utente è `dashboard_lettura.<id-progetto>`.
3. Deploy.

## Regole del repository

- I file in `sql/` sono la fonte di verità: ogni modifica al database passa da qui,
  mai solo dall'editor di Supabase.
- Password e connection string solo nel file `.env` (escluso da `.gitignore`)
  o nei "Secrets" di Streamlit.
- Uso di strumenti di intelligenza artificiale: documentato nella sezione 9 della relazione,
  come chiedono le istruzioni del progetto.
