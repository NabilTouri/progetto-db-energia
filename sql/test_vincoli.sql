-- =====================================================================
-- Test dei vincoli di schema.sql
-- 1) inserisce un piccolo insieme di dati validi (deve passare tutto);
-- 2) prova inserimenti che violano un vincolo: ognuno deve essere rifiutato.
-- Esecuzione:  psql -d <database> -f schema.sql -f test_vincoli.sql
-- =====================================================================

SET search_path TO energia, public;
\set ON_ERROR_STOP on

BEGIN;
-- parte da tabelle vuote (cancella anche gli eventuali dati di esempio)
TRUNCATE cliente, stabilimento, dipendente, reparto, linea, utenza, macchina_produttiva,
  impianto_servizio, contatore, lettura, fornitore, contratto, prezzo_fascia, copertura, turno,
  ordine_produzione, lavorazione, fermo_macchina RESTART IDENTITY CASCADE;

-- ---------- 1. Dati validi ----------
INSERT INTO cliente VALUES
  ('01234567890', 'Meccanica Franciacorta Srl', 'Lavorazioni meccaniche', 'energia@mecfranciacorta.it'),
  ('09876543210', 'Stampi Garda Spa',            'Stampaggio lamiera',     NULL);

INSERT INTO stabilimento VALUES
  ('BS01', 'Sede di Rovato', 'Via Industriale', '12', '25038', 'Rovato', '01234567890'),
  ('VR01', 'Sede di Lazise', 'Via dell''Artigianato', '4', '37017', 'Lazise', '09876543210');

INSERT INTO dipendente VALUES
  ('D001', 'Marco', 'Bianchi', 'Capo reparto',  'BS01'),
  ('D002', 'Sara',  'Rossi',   'Manutentrice',  'BS01'),
  ('D003', 'Luca',  'Verdi',   'Capo reparto',  'BS01'),
  ('D101', 'Anna',  'Neri',    'Capo reparto',  'VR01'),
  ('D102', 'Paolo', 'Gallo',   'Operatore',     'VR01');

INSERT INTO reparto VALUES
  ('BS01-TOR', 'Tornitura', 850, 'BS01', 'D001'),
  ('BS01-SRV', 'Servizi generali', 300, 'BS01', 'D003'),
  ('VR01-STA', 'Stampaggio', 1200, 'VR01', 'D101');

INSERT INTO linea VALUES
  ('BS01-L1', 'Linea torni CNC', 'BS01-TOR'),
  ('VR01-L1', 'Linea presse',    'VR01-STA');

-- padre + figlio nella stessa transazione (totalita' differita)
INSERT INTO utenza VALUES
  ('U-TORNIO-01', 'Tornio CNC 1', 22.0, 2019, 'M'),
  ('U-TORNIO-02', 'Tornio CNC 2', 22.0, 2021, 'M'),
  ('U-COMPR-01',  'Compressore centrale', 37.0, 2015, 'S'),
  ('U-PRESSA-01', 'Pressa 250 t', 45.0, 2012, 'M');
INSERT INTO macchina_produttiva (utenza, modello, costruttore, potenza_standby_kw, linea) VALUES
  ('U-TORNIO-01', 'NLX 2500', 'DMG Mori', 1.5, 'BS01-L1'),
  ('U-TORNIO-02', 'NLX 2500', 'DMG Mori', NULL, 'BS01-L1'),
  ('U-PRESSA-01', 'P250', 'Schuler', 3.0, 'VR01-L1');
INSERT INTO impianto_servizio (utenza, categoria, reparto) VALUES
  ('U-COMPR-01', 'aria_compressa', 'BS01-SRV');

-- gerarchia: POD -> reparto -> utenza
INSERT INTO contatore VALUES
  ('C-BS01-POD', '2020-01-10', 'E', 400, 3, NULL, NULL, 'IT001E12345678', NULL, 'BS01', NULL, NULL),
  ('C-BS01-PDR', '2020-01-10', 'G', NULL, NULL, 'G16', 1.0234, '01234567890123', NULL, 'BS01', NULL, NULL),
  ('C-BS01-TOR', '2023-03-01', 'E', 400, 3, NULL, NULL, NULL, 'C-BS01-POD', NULL, 'BS01-TOR', NULL),
  ('C-TORNIO-01','2023-03-01', 'E', 400, 3, NULL, NULL, NULL, 'C-BS01-TOR', NULL, NULL, 'U-TORNIO-01'),
  ('C-COMPR-01', '2023-03-01', 'E', 400, 3, NULL, NULL, NULL, 'C-BS01-POD', NULL, NULL, 'U-COMPR-01'),
  ('C-VR01-POD', '2018-05-20', 'E', 15000, 3, NULL, NULL, 'IT012E87654321', NULL, 'VR01', NULL, NULL);

INSERT INTO lettura VALUES
  ('C-BS01-POD',  '2026-11-02 08:15', 61.250, TRUE),
  ('C-BS01-TOR',  '2026-11-02 08:15', 18.400, TRUE),
  ('C-TORNIO-01', '2026-11-02 08:15',  4.900, TRUE);

INSERT INTO fornitore VALUES
  ('11122233344', 'Energia Lombarda Spa', 'Corso Italia', '1', '20122', 'Milano'),
  ('55566677788', 'Gas Nord Srl',         'Via Roma',     '8', '25121', 'Brescia');

INSERT INTO contratto VALUES
  ('CTR-E-2025', 'E', '2025-01-01', '2026-12-31', '01234567890', '11122233344'),
  ('CTR-G-2025', 'G', '2025-01-01', NULL,         '01234567890', '55566677788'),
  ('CTR-E-VR',   'E', '2024-07-01', NULL,         '09876543210', '11122233344');

INSERT INTO prezzo_fascia VALUES
  ('CTR-E-2025', 'F1', 0.14200), ('CTR-E-2025', 'F2', 0.12900), ('CTR-E-2025', 'F3', 0.10800),
  ('CTR-G-2025', 'F0', 0.48500);

INSERT INTO copertura VALUES
  ('CTR-E-2025', 'C-BS01-POD', '2025-01-01', '2026-12-31'),
  ('CTR-G-2025', 'C-BS01-PDR', '2025-01-01', NULL),
  ('CTR-E-VR',   'C-VR01-POD', '2024-07-01', NULL);

INSERT INTO turno VALUES ('M', '06:00', '14:00'), ('P', '14:00', '22:00'), ('N', '22:00', '06:00');

INSERT INTO ordine_produzione (numero, stabilimento, articolo, quantita_richiesta, data_emissione) VALUES
  ('OP-2026-0451', 'BS01', 'Albero motore 40 mm', 1200, '2026-10-28'),
  ('OP-2026-0451', 'VR01', 'Staffa in lamiera',  5000, '2026-10-30');   -- stesso numero, altro stabilimento: ammesso

INSERT INTO lavorazione VALUES
  ('U-TORNIO-01', '2026-11-02', 'M', 1, 310),
  ('U-TORNIO-01', '2026-11-02', 'P', 1, 295);

INSERT INTO fermo_macchina (macchina, inizio, fine, causale, registrato_da) VALUES
  ('U-TORNIO-01', '2026-11-02 10:00', '2026-11-02 10:45', 'setup', 'D002'),
  ('U-TORNIO-02', '2026-11-02 09:00', NULL,               'guasto', 'D002');

COMMIT;
\echo '>>> Dati validi inseriti correttamente'


-- ---------- 2. Violazioni: ognuna deve essere rifiutata ----------
\set ON_ERROR_STOP off

CREATE TEMP TABLE esito (n SERIAL, test TEXT, rifiutato BOOLEAN, messaggio TEXT);

CREATE OR REPLACE FUNCTION pg_temp.deve_fallire(p_test TEXT, p_sql TEXT) RETURNS VOID
LANGUAGE plpgsql AS $$
BEGIN
    BEGIN
        EXECUTE p_sql;
        -- forza i controlli differiti dentro il blocco
        SET CONSTRAINTS ALL IMMEDIATE;
        -- se arriva qui il vincolo NON ha funzionato: annulla e segnala
        RAISE EXCEPTION 'accettato_per_errore';
    EXCEPTION WHEN OTHERS THEN
        INSERT INTO esito (test, rifiutato, messaggio)
        VALUES (p_test, SQLERRM <> 'accettato_per_errore', SQLERRM);
    END;
    SET CONSTRAINTS ALL DEFERRED;
END $$;

SELECT FROM pg_temp.deve_fallire('P.IVA non di 11 cifre',
  $$INSERT INTO cliente VALUES ('1234', 'X', 'Y', NULL)$$);
SELECT FROM pg_temp.deve_fallire('Responsabile di un altro stabilimento',
  $$INSERT INTO reparto VALUES ('BS01-VER', 'Verniciatura', 400, 'BS01', 'D102')$$);
SELECT FROM pg_temp.deve_fallire('Dipendente responsabile di due reparti',
  $$INSERT INTO reparto VALUES ('BS01-VER', 'Verniciatura', 400, 'BS01', 'D001')$$);
SELECT FROM pg_temp.deve_fallire('Utenza senza figlio (totalita'')',
  $$INSERT INTO utenza VALUES ('U-ORFANA', 'Senza tipo', 5, NULL, 'M')$$);
SELECT FROM pg_temp.deve_fallire('Utenza sia macchina sia impianto (esclusivita'')',
  $$INSERT INTO impianto_servizio (utenza, categoria, reparto) VALUES ('U-TORNIO-02', 'altro', 'BS01-SRV')$$);
SELECT FROM pg_temp.deve_fallire('Cancellare il figlio lasciando il padre',
  $$DELETE FROM impianto_servizio WHERE utenza = 'U-COMPR-01'$$);
SELECT FROM pg_temp.deve_fallire('Contatore elettrico con attributi del gas',
  $$INSERT INTO contatore VALUES ('C-X', '2024-01-01', 'E', 400, 3, 'G16', 1.0, NULL, 'C-BS01-POD', NULL, 'BS01-TOR', NULL)$$);
SELECT FROM pg_temp.deve_fallire('Contatore che misura due cose',
  $$INSERT INTO contatore VALUES ('C-X', '2024-01-01', 'E', 400, 3, NULL, NULL, NULL, 'C-BS01-POD', NULL, 'BS01-SRV', 'U-TORNIO-02')$$);
SELECT FROM pg_temp.deve_fallire('Contatore interno senza padre',
  $$INSERT INTO contatore VALUES ('C-X', '2024-01-01', 'E', 400, 3, NULL, NULL, NULL, NULL, NULL, 'BS01-SRV', NULL)$$);
SELECT FROM pg_temp.deve_fallire('POD con formato errato',
  $$INSERT INTO contatore VALUES ('C-X', '2024-01-01', 'E', 400, 3, NULL, NULL, 'POD123', NULL, 'VR01', NULL, NULL)$$);
SELECT FROM pg_temp.deve_fallire('Secondo POD elettrico nello stesso stabilimento',
  $$INSERT INTO contatore VALUES ('C-X', '2024-01-01', 'E', 400, 3, NULL, NULL, 'IT001E99999999', NULL, 'BS01', NULL, NULL)$$);
SELECT FROM pg_temp.deve_fallire('Sottocontatore gas sotto un padre elettrico',
  $$INSERT INTO contatore VALUES ('C-X', '2024-01-01', 'G', NULL, NULL, 'G4', 1.0, NULL, 'C-BS01-POD', NULL, 'BS01-SRV', NULL)$$);
SELECT FROM pg_temp.deve_fallire('Padre in un altro stabilimento',
  $$INSERT INTO contatore VALUES ('C-X', '2024-01-01', 'E', 400, 3, NULL, NULL, NULL, 'C-VR01-POD', NULL, 'BS01-SRV', NULL)$$);
SELECT FROM pg_temp.deve_fallire('Ciclo nella gerarchia',
  $$UPDATE contatore SET padre = 'C-TORNIO-01' WHERE codice = 'C-BS01-TOR'$$);
SELECT FROM pg_temp.deve_fallire('Lettura non allineata al quarto d''ora',
  $$INSERT INTO lettura VALUES ('C-BS01-POD', '2026-11-02 08:20', 10, TRUE)$$);
SELECT FROM pg_temp.deve_fallire('Lettura con energia negativa',
  $$INSERT INTO lettura VALUES ('C-BS01-POD', '2026-11-02 08:30', -1, TRUE)$$);
SELECT FROM pg_temp.deve_fallire('Lettura duplicata (stesso contatore e istante)',
  $$INSERT INTO lettura VALUES ('C-BS01-POD', '2026-11-02 08:15', 1, TRUE)$$);
SELECT FROM pg_temp.deve_fallire('Contratto con data fine prima dell''inizio',
  $$INSERT INTO contratto VALUES ('CTR-X', 'E', '2026-01-01', '2025-01-01', '01234567890', '11122233344')$$);
SELECT FROM pg_temp.deve_fallire('Fascia inesistente',
  $$INSERT INTO prezzo_fascia VALUES ('CTR-E-2025', 'F4', 0.1)$$);
SELECT FROM pg_temp.deve_fallire('Copertura sovrapposta sullo stesso contatore',
  $$INSERT INTO copertura VALUES ('CTR-E-2025', 'C-BS01-POD', '2026-06-01', NULL)$$);
SELECT FROM pg_temp.deve_fallire('Copertura di un contatore interno',
  $$INSERT INTO copertura VALUES ('CTR-E-2025', 'C-BS01-TOR', '2025-01-01', NULL)$$);
SELECT FROM pg_temp.deve_fallire('Contratto gas su un POD elettrico',
  $$INSERT INTO copertura VALUES ('CTR-G-2025', 'C-VR01-POD', '2027-01-01', NULL)$$);
SELECT FROM pg_temp.deve_fallire('Contratto di un altro cliente',
  $$INSERT INTO copertura VALUES ('CTR-E-VR', 'C-BS01-POD', '2027-01-01', NULL)$$);
SELECT FROM pg_temp.deve_fallire('Fermo sovrapposto sulla stessa macchina',
  $$INSERT INTO fermo_macchina (macchina, inizio, fine, causale, registrato_da)
    VALUES ('U-TORNIO-01', '2026-11-02 10:30', '2026-11-02 11:00', 'guasto', 'D002')$$);
SELECT FROM pg_temp.deve_fallire('Fermo dopo un fermo ancora aperto',
  $$INSERT INTO fermo_macchina (macchina, inizio, fine, causale, registrato_da)
    VALUES ('U-TORNIO-02', '2026-11-05 08:00', '2026-11-05 09:00', 'setup', 'D002')$$);
SELECT FROM pg_temp.deve_fallire('Fermo registrato da un dipendente di un altro stabilimento',
  $$INSERT INTO fermo_macchina (macchina, inizio, fine, causale, registrato_da)
    VALUES ('U-TORNIO-01', '2026-11-03 10:00', '2026-11-03 10:30', 'setup', 'D101')$$);
SELECT FROM pg_temp.deve_fallire('Fermo su un impianto di servizio',
  $$INSERT INTO fermo_macchina (macchina, inizio, fine, causale, registrato_da)
    VALUES ('U-COMPR-01', '2026-11-03 10:00', '2026-11-03 10:30', 'guasto', 'D002')$$);
SELECT FROM pg_temp.deve_fallire('Causale di fermo non prevista',
  $$INSERT INTO fermo_macchina (macchina, inizio, fine, causale, registrato_da)
    VALUES ('U-TORNIO-01', '2026-11-04 10:00', '2026-11-04 10:30', 'pausa caffe''', 'D002')$$);
SELECT FROM pg_temp.deve_fallire('Lavorazione su un ordine di un altro stabilimento',
  $$INSERT INTO lavorazione VALUES ('U-TORNIO-01', '2026-11-02', 'N', 2, 100)$$);
SELECT FROM pg_temp.deve_fallire('Due lavorazioni stessa macchina, giorno e turno',
  $$INSERT INTO lavorazione VALUES ('U-TORNIO-01', '2026-11-02', 'M', 1, 10)$$);
SELECT FROM pg_temp.deve_fallire('Pezzi prodotti negativi',
  $$INSERT INTO lavorazione VALUES ('U-TORNIO-02', '2026-11-02', 'M', 1, -5)$$);
SELECT FROM pg_temp.deve_fallire('Cancellare un cliente con stabilimenti',
  $$DELETE FROM cliente WHERE piva = '01234567890'$$);
SELECT FROM pg_temp.deve_fallire('Cancellare un contatore che ha sottocontatori',
  $$DELETE FROM contatore WHERE codice = 'C-BS01-TOR'$$);

\echo '>>> Esito dei test di violazione'
SELECT n, test, CASE WHEN rifiutato THEN 'OK, rifiutato' ELSE 'ERRORE: accettato' END AS esito, messaggio
FROM esito ORDER BY n;

SELECT count(*) FILTER (WHERE rifiutato) AS rifiutati_correttamente,
       count(*) FILTER (WHERE NOT rifiutato) AS accettati_per_errore
FROM esito;

-- Controlli che invece devono riuscire
\echo '>>> Effetti a cascata (devono riuscire)'
BEGIN;
UPDATE stabilimento SET codice = 'BS02' WHERE codice = 'BS01';       -- ON UPDATE CASCADE
SELECT codice, stabilimento FROM reparto ORDER BY codice;
DELETE FROM contatore WHERE codice = 'C-TORNIO-01';                    -- le letture spariscono (CASCADE)
SELECT count(*) AS letture_rimaste_tornio FROM lettura WHERE contatore = 'C-TORNIO-01';
ROLLBACK;
