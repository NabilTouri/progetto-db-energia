-- =====================================================================
-- Progetto di Basi di Dati 2026/27 - Le query
-- 3 base, 5 intermedie (+1 insiemistica), 4 avanzate, 2 extra.
-- Periodo dei dati di esempio: novembre 2026.
-- Esecuzione: psql "$DATABASE_URL" -f sql/query.sql
--
-- Nota sulle letture: "istante" e' la FINE del quarto d'ora. Il quarto d'ora
-- inizia quindi a (istante - 15 minuti): e' quello l'orario da usare per
-- giorno, turno e fascia oraria.
-- =====================================================================

SET search_path TO energia, public;


-- ---------------------------------------------------------------------
-- Oggetti di supporto
-- ---------------------------------------------------------------------

-- Fascia oraria ARERA dell'elettrico (semplificata: festivita' nazionali escluse).
-- F1: lun-ven 8-19 | F2: lun-ven 7-8 e 19-23, sabato 7-23 | F3: il resto e la domenica
CREATE OR REPLACE FUNCTION fascia_oraria(t TIMESTAMP)
RETURNS CHAR(2) LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE
        WHEN EXTRACT(ISODOW FROM t) <= 5 AND EXTRACT(HOUR FROM t) BETWEEN 8 AND 18 THEN 'F1'
        WHEN EXTRACT(ISODOW FROM t) <= 5 AND (EXTRACT(HOUR FROM t) = 7
                                              OR EXTRACT(HOUR FROM t) BETWEEN 19 AND 22) THEN 'F2'
        WHEN EXTRACT(ISODOW FROM t) = 6 AND EXTRACT(HOUR FROM t) BETWEEN 7 AND 22 THEN 'F2'
        ELSE 'F3'
    END
$$;


-- =====================================================================
-- QUERY BASE
-- =====================================================================

-- Q1 (base) - Macchine produttive del reparto Stampaggio di Lonato con potenza
-- nominale oltre 40 kW, dalla piu' potente.
SELECT u.codice, u.descrizione, m.costruttore, m.modello, u.potenza_nominale_kw
FROM utenza u
     JOIN macchina_produttiva m ON m.utenza = u.codice
     JOIN linea l               ON l.codice = m.linea
WHERE l.reparto = 'BEN01-STA'
  AND u.potenza_nominale_kw > 40
ORDER BY u.potenza_nominale_kw DESC, u.codice;


-- Q2 (base) - Letture non valide del POD di Lonato nella seconda settimana
-- di novembre: servono a capire se il contatore ha avuto problemi di trasmissione.
SELECT istante, energia
FROM lettura
WHERE contatore = 'C-BEN01-POD'
  AND NOT valida
  AND istante BETWEEN TIMESTAMP '2026-11-08 00:00' AND TIMESTAMP '2026-11-15 00:00'
ORDER BY istante;


-- Q3 (base) - Contratti attivi al 15 novembre 2026, con cliente e fornitore.
SELECT c.codice, cl.ragione_sociale AS cliente, f.ragione_sociale AS fornitore,
       c.vettore, c.data_inizio, c.data_fine
FROM contratto c
     JOIN cliente cl  ON cl.piva = c.cliente
     JOIN fornitore f ON f.piva  = c.fornitore
WHERE c.data_inizio <= DATE '2026-11-15'
  AND (c.data_fine IS NULL OR c.data_fine >= DATE '2026-11-15')
ORDER BY cl.ragione_sociale, c.vettore;


-- =====================================================================
-- QUERY INTERMEDIE
-- =====================================================================

-- Q8 (intermedia, vista) - Consumo giornaliero di ogni contatore.
-- Definita qui perche' la usano le query 4, 5, 9, 11 e 13.
-- Le letture non valide non entrano nel totale ma vengono contate.
CREATE OR REPLACE VIEW consumo_giornaliero AS
SELECT l.contatore,
       (l.istante - INTERVAL '15 minutes')::DATE        AS giorno,
       SUM(l.energia) FILTER (WHERE l.valida)            AS energia,
       COUNT(*) FILTER (WHERE NOT l.valida)              AS letture_non_valide
FROM lettura l
GROUP BY l.contatore, (l.istante - INTERVAL '15 minutes')::DATE;

SELECT * FROM consumo_giornaliero
WHERE contatore = 'C-SEB01-POD'
ORDER BY giorno
LIMIT 7;


-- Q4 (intermedia, join su piu' di 3 tabelle + GROUP BY) - Consumo elettrico di
-- novembre per cliente, stabilimento e reparto, letto dai contatori di reparto.
SELECT cl.ragione_sociale AS cliente, s.nome AS stabilimento, r.nome AS reparto,
       ROUND(SUM(g.energia)) AS kwh_novembre
FROM cliente cl
     JOIN stabilimento s        ON s.cliente = cl.piva
     JOIN reparto r             ON r.stabilimento = s.codice
     JOIN contatore c           ON c.misura_reparto = r.codice AND c.vettore = 'E'
     JOIN consumo_giornaliero g ON g.contatore = c.codice
WHERE g.giorno BETWEEN DATE '2026-11-01' AND DATE '2026-11-30'
GROUP BY cl.ragione_sociale, s.nome, r.nome
ORDER BY cl.ragione_sociale, s.nome, kwh_novembre DESC;


-- Q5 (intermedia, HAVING) - Reparti che a novembre hanno superato 20.000 kWh.
SELECT r.codice, r.nome, ROUND(SUM(g.energia)) AS kwh_novembre
FROM reparto r
     JOIN contatore c           ON c.misura_reparto = r.codice AND c.vettore = 'E'
     JOIN consumo_giornaliero g ON g.contatore = c.codice
WHERE g.giorno BETWEEN DATE '2026-11-01' AND DATE '2026-11-30'
GROUP BY r.codice, r.nome
HAVING SUM(g.energia) > 20000
ORDER BY kwh_novembre DESC;


-- Q6 (intermedia, outer join) - Utenze senza un contatore proprio: il loro
-- consumo si vede solo dentro il contatore del reparto. E' la lista delle
-- prossime utenze da strumentare, dalla piu' potente.
SELECT u.codice, u.descrizione,
       CASE u.tipo WHEN 'M' THEN 'macchina' ELSE 'impianto' END AS tipo,
       u.potenza_nominale_kw
FROM utenza u
     LEFT JOIN contatore c ON c.misura_utenza = u.codice
WHERE c.codice IS NULL
ORDER BY u.potenza_nominale_kw DESC, u.codice;


-- Q7 (intermedia, parametrica) - Consumo e costo dell'energia elettrica per
-- turno, per uno stabilimento e una data scelti. Il costo usa il prezzo della
-- fascia oraria del contratto che copriva il POD in quella data.
-- Il turno di notte (22-06) appartiene alla data in cui inizia.
PREPARE consumo_costo_turno(VARCHAR, DATE) AS
WITH quarti AS (
    SELECT l.energia,
           l.istante - INTERVAL '15 minutes' AS inizio,
           c.codice AS pod
    FROM lettura l
         JOIN contatore c ON c.codice = l.contatore
    WHERE c.misura_stabilimento = $1
      AND c.vettore = 'E'
      AND l.valida
      AND l.istante >  $2::TIMESTAMP + INTERVAL '6 hours'
      AND l.istante <= $2::TIMESTAMP + INTERVAL '30 hours'
)
SELECT t.codice AS turno, t.ora_inizio, t.ora_fine,
       ROUND(SUM(q.energia), 1)            AS kwh,
       ROUND(SUM(q.energia * p.prezzo), 2) AS costo_euro
FROM quarti q
     JOIN turno t ON (t.ora_inizio < t.ora_fine
                      AND q.inizio::TIME >= t.ora_inizio AND q.inizio::TIME < t.ora_fine)
                  OR (t.ora_inizio > t.ora_fine
                      AND (q.inizio::TIME >= t.ora_inizio OR q.inizio::TIME < t.ora_fine))
     JOIN copertura cp ON cp.contatore = q.pod
                      AND q.inizio::DATE >= cp.data_attivazione
                      AND (cp.data_cessazione IS NULL OR q.inizio::DATE < cp.data_cessazione)
     JOIN prezzo_fascia p ON p.contratto = cp.contratto
                         AND p.fascia = fascia_oraria(q.inizio)
GROUP BY t.codice, t.ora_inizio, t.ora_fine
ORDER BY t.ora_inizio;

EXECUTE consumo_costo_turno('BEN01', '2026-11-12');
DEALLOCATE consumo_costo_turno;


-- Q14 (intermedia, operatore insiemistico) - Macchine che a novembre si sono
-- guastate senza avere avuto nessun fermo per manutenzione nello stesso mese.
SELECT macchina FROM fermo_macchina
WHERE causale = 'guasto' AND inizio >= DATE '2026-11-01' AND inizio < DATE '2026-12-01'
EXCEPT
SELECT macchina FROM fermo_macchina
WHERE causale = 'manutenzione' AND inizio >= DATE '2026-11-01' AND inizio < DATE '2026-12-01'
ORDER BY macchina;


-- =====================================================================
-- QUERY AVANZATE
-- =====================================================================

-- Q9 (avanzata, sottoquery correlata) - Macchine con contatore proprio che a
-- novembre hanno consumato piu' della media delle macchine misurate del loro reparto.
WITH consumo_macchina AS (
    SELECT c.misura_utenza AS macchina, l.reparto, SUM(g.energia) AS kwh
    FROM contatore c
         JOIN macchina_produttiva m ON m.utenza = c.misura_utenza
         JOIN linea l               ON l.codice = m.linea
         JOIN consumo_giornaliero g ON g.contatore = c.codice
    WHERE c.vettore = 'E'
      AND g.giorno BETWEEN DATE '2026-11-01' AND DATE '2026-11-30'
    GROUP BY c.misura_utenza, l.reparto
)
SELECT cm.reparto, cm.macchina, u.descrizione, ROUND(cm.kwh) AS kwh,
       ROUND((SELECT AVG(cm2.kwh) FROM consumo_macchina cm2 WHERE cm2.reparto = cm.reparto)) AS media_reparto
FROM consumo_macchina cm
     JOIN utenza u ON u.codice = cm.macchina
WHERE cm.kwh > (SELECT AVG(cm2.kwh)
                FROM consumo_macchina cm2
                WHERE cm2.reparto = cm.reparto)
ORDER BY cm.reparto, cm.kwh DESC;


-- Q10 (avanzata, NOT EXISTS / divisione) - Reparti in cui OGNI macchina
-- produttiva ha avuto almeno un fermo a novembre (non esiste una macchina del
-- reparto senza fermi). Si escludono i reparti senza macchine.
SELECT r.codice, r.nome
FROM reparto r
WHERE EXISTS (SELECT 1
              FROM macchina_produttiva m JOIN linea l ON l.codice = m.linea
              WHERE l.reparto = r.codice)
  AND NOT EXISTS (
        SELECT 1
        FROM macchina_produttiva m JOIN linea l ON l.codice = m.linea
        WHERE l.reparto = r.codice
          AND NOT EXISTS (
                SELECT 1 FROM fermo_macchina f
                WHERE f.macchina = m.utenza
                  AND f.inizio >= DATE '2026-11-01' AND f.inizio < DATE '2026-12-01'))
ORDER BY r.codice;


-- Q11 (avanzata, massimo di un aggregato con HAVING annidato) - Lo stabilimento,
-- tra tutti i clienti, con il consumo elettrico di novembre piu' alto.
SELECT s.codice, s.nome, cl.ragione_sociale, ROUND(SUM(g.energia)) AS kwh_novembre
FROM stabilimento s
     JOIN cliente cl            ON cl.piva = s.cliente
     JOIN contatore c           ON c.misura_stabilimento = s.codice AND c.vettore = 'E'
     JOIN consumo_giornaliero g ON g.contatore = c.codice
WHERE g.giorno BETWEEN DATE '2026-11-01' AND DATE '2026-11-30'
GROUP BY s.codice, s.nome, cl.ragione_sociale
HAVING SUM(g.energia) >= ALL (
        SELECT SUM(g2.energia)
        FROM contatore c2
             JOIN consumo_giornaliero g2 ON g2.contatore = c2.codice
        WHERE c2.misura_stabilimento IS NOT NULL AND c2.vettore = 'E'
          AND g2.giorno BETWEEN DATE '2026-11-01' AND DATE '2026-11-30'
        GROUP BY c2.misura_stabilimento);


-- Q12 (avanzata, join su intervalli temporali) - Energia consumata dalle
-- macchine con contatore proprio DURANTE i fermi, per causale: e' energia
-- pagata senza produrre. Un quarto d'ora conta per intero se si sovrappone al
-- fermo (approssimazione per eccesso di al massimo 15 minuti per estremo);
-- un fermo ancora aperto conta fino all'ultima lettura del mese.
WITH per_fermo AS (
    SELECT f.id, f.causale,
           COALESCE(f.fine, TIMESTAMP '2026-12-01') - f.inizio AS durata,
           (SELECT SUM(l.energia)
            FROM lettura l
            WHERE l.contatore = c.codice
              AND l.valida
              AND l.istante > f.inizio
              AND l.istante - INTERVAL '15 minutes' < COALESCE(f.fine, TIMESTAMP '2026-12-01')) AS kwh
    FROM fermo_macchina f
         JOIN contatore c ON c.misura_utenza = f.macchina AND c.vettore = 'E'
)
SELECT causale,
       COUNT(*)                                          AS fermi,
       ROUND(SUM(EXTRACT(EPOCH FROM durata)) / 3600, 1)  AS ore_di_fermo,
       ROUND(SUM(kwh), 1)                                AS kwh_durante_i_fermi,
       ROUND(SUM(kwh) / (SUM(EXTRACT(EPOCH FROM durata)) / 3600), 2) AS kw_medi_da_fermo
FROM per_fermo
GROUP BY causale
ORDER BY kwh_durante_i_fermi DESC;


-- =====================================================================
-- QUERY EXTRA (per la dashboard)
-- =====================================================================

-- Q13 (extra) - Quota di consumo NON monitorato per stabilimento: quanto misura
-- il POD meno la somma dei suoi figli diretti (i contatori di reparto).
WITH pod AS (
    SELECT c.codice, c.misura_stabilimento AS stabilimento, SUM(g.energia) AS kwh
    FROM contatore c JOIN consumo_giornaliero g ON g.contatore = c.codice
    WHERE c.misura_stabilimento IS NOT NULL AND c.vettore = 'E'
      AND g.giorno BETWEEN DATE '2026-11-01' AND DATE '2026-11-30'
    GROUP BY c.codice, c.misura_stabilimento
), figli AS (
    SELECT c.padre, SUM(g.energia) AS kwh
    FROM contatore c JOIN consumo_giornaliero g ON g.contatore = c.codice
    WHERE g.giorno BETWEEN DATE '2026-11-01' AND DATE '2026-11-30'
    GROUP BY c.padre
)
SELECT p.stabilimento, ROUND(p.kwh) AS kwh_pod, ROUND(f.kwh) AS kwh_monitorati,
       ROUND(p.kwh - f.kwh) AS kwh_non_monitorati,
       ROUND(100 * (p.kwh - f.kwh) / p.kwh, 1) AS percentuale_non_monitorata
FROM pod p JOIN figli f ON f.padre = p.codice
ORDER BY percentuale_non_monitorata DESC;


-- Q15 (extra) - Energia per pezzo prodotto (kWh/pezzo) delle macchine con
-- contatore elettrico proprio: l'indicatore che il cliente usa per confrontare
-- macchine che fanno lo stesso articolo.
SELECT m.utenza, u.descrizione, l.nome AS linea,
       ROUND(e.kwh) AS kwh, p.pezzi,
       ROUND(e.kwh / NULLIF(p.pezzi, 0), 4) AS kwh_per_pezzo
FROM macchina_produttiva m
     JOIN utenza u ON u.codice = m.utenza
     JOIN linea l  ON l.codice = m.linea
     JOIN (SELECT c.misura_utenza, SUM(g.energia) AS kwh
           FROM contatore c JOIN consumo_giornaliero g ON g.contatore = c.codice
           WHERE c.vettore = 'E' GROUP BY c.misura_utenza) e ON e.misura_utenza = m.utenza
     JOIN (SELECT macchina, SUM(pezzi_prodotti) AS pezzi
           FROM lavorazione GROUP BY macchina) p ON p.macchina = m.utenza
ORDER BY l.nome, kwh_per_pezzo;
