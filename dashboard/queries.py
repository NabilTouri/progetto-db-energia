"""
Query usate dalla dashboard. Sono le query di sql/query.sql con i parametri
(stabilimento, data) al posto dei valori fissi: la dashboard non fa calcoli
propri, mostra solo i risultati del database.
"""

STABILIMENTI = """
SELECT s.codice, s.nome, cl.ragione_sociale AS cliente
FROM stabilimento s JOIN cliente cl ON cl.piva = s.cliente
ORDER BY cl.ragione_sociale, s.nome
"""

# Indicatori del mese: consumo del POD, costo stimato, quota non monitorata, fermi
KPI = """
WITH pod AS (
    SELECT codice FROM contatore
    WHERE misura_stabilimento = %(stab)s AND vettore = 'E'
), quarti AS (
    SELECT l.energia, l.istante - INTERVAL '15 minutes' AS inizio, l.contatore
    FROM lettura l
    WHERE l.contatore = (SELECT codice FROM pod) AND l.valida
), costo AS (
    SELECT SUM(q.energia) AS kwh, SUM(q.energia * p.prezzo) AS euro
    FROM quarti q
         JOIN copertura cp ON cp.contatore = q.contatore
                          AND q.inizio::DATE >= cp.data_attivazione
                          AND (cp.data_cessazione IS NULL OR q.inizio::DATE < cp.data_cessazione)
         JOIN prezzo_fascia p ON p.contratto = cp.contratto AND p.fascia = fascia_oraria(q.inizio)
), figli AS (
    SELECT SUM(g.energia) AS kwh
    FROM contatore c JOIN consumo_giornaliero g ON g.contatore = c.codice
    WHERE c.padre = (SELECT codice FROM pod)
), fermi AS (
    SELECT COUNT(*) AS n,
           SUM(EXTRACT(EPOCH FROM (COALESCE(f.fine, TIMESTAMP '2026-12-01') - f.inizio))) / 3600 AS ore
    FROM fermo_macchina f
    WHERE energia.stabilimento_di_utenza(f.macchina) = %(stab)s
)
SELECT costo.kwh, costo.euro,
       100 * (costo.kwh - figli.kwh) / NULLIF(costo.kwh, 0) AS pct_non_monitorata,
       fermi.n AS fermi, fermi.ore AS ore_fermo
FROM costo, figli, fermi
"""

# Q8 - vista consumo_giornaliero, per il POD dello stabilimento
GIORNALIERO = """
SELECT g.giorno, g.energia AS kwh
FROM consumo_giornaliero g
     JOIN contatore c ON c.codice = g.contatore
WHERE c.misura_stabilimento = %(stab)s AND c.vettore = 'E'
  AND g.giorno BETWEEN DATE '2026-11-01' AND DATE '2026-11-30'
ORDER BY g.giorno
"""

# Q4 - consumo per reparto
REPARTI = """
SELECT r.nome AS reparto, ROUND(SUM(g.energia)) AS kwh
FROM reparto r
     JOIN contatore c           ON c.misura_reparto = r.codice AND c.vettore = 'E'
     JOIN consumo_giornaliero g ON g.contatore = c.codice
WHERE r.stabilimento = %(stab)s
  AND g.giorno BETWEEN DATE '2026-11-01' AND DATE '2026-11-30'
GROUP BY r.nome
ORDER BY kwh DESC
"""

# Q7 - consumo e costo per turno in una data
TURNI = """
WITH quarti AS (
    SELECT l.energia, l.istante - INTERVAL '15 minutes' AS inizio, c.codice AS pod
    FROM lettura l JOIN contatore c ON c.codice = l.contatore
    WHERE c.misura_stabilimento = %(stab)s AND c.vettore = 'E' AND l.valida
      AND l.istante >  %(giorno)s::TIMESTAMP + INTERVAL '6 hours'
      AND l.istante <= %(giorno)s::TIMESTAMP + INTERVAL '30 hours'
)
SELECT t.codice AS turno,
       to_char(t.ora_inizio, 'HH24:MI') || '-' || to_char(t.ora_fine, 'HH24:MI') AS orario,
       ROUND(SUM(q.energia), 1) AS kwh,
       ROUND(SUM(q.energia * p.prezzo), 2) AS euro
FROM quarti q
     JOIN turno t ON (t.ora_inizio < t.ora_fine
                      AND q.inizio::TIME >= t.ora_inizio AND q.inizio::TIME < t.ora_fine)
                  OR (t.ora_inizio > t.ora_fine
                      AND (q.inizio::TIME >= t.ora_inizio OR q.inizio::TIME < t.ora_fine))
     JOIN copertura cp ON cp.contatore = q.pod
                      AND q.inizio::DATE >= cp.data_attivazione
                      AND (cp.data_cessazione IS NULL OR q.inizio::DATE < cp.data_cessazione)
     JOIN prezzo_fascia p ON p.contratto = cp.contratto AND p.fascia = fascia_oraria(q.inizio)
GROUP BY t.codice, t.ora_inizio, t.ora_fine
ORDER BY t.ora_inizio
"""

# Q13 - quota non monitorata per tutti gli stabilimenti
NON_MONITORATO = """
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
SELECT s.nome AS stabilimento, ROUND(p.kwh) AS kwh_pod, ROUND(f.kwh) AS kwh_monitorati,
       ROUND(p.kwh - f.kwh) AS kwh_non_monitorati,
       ROUND(100 * (p.kwh - f.kwh) / p.kwh, 1) AS percentuale
FROM pod p JOIN figli f ON f.padre = p.codice JOIN stabilimento s ON s.codice = p.stabilimento
ORDER BY percentuale DESC
"""

# Q6 - utenze senza contatore proprio, nello stabilimento scelto
SENZA_CONTATORE = """
SELECT u.descrizione, CASE u.tipo WHEN 'M' THEN 'macchina' ELSE 'impianto' END AS tipo,
       u.potenza_nominale_kw AS kw
FROM utenza u
     LEFT JOIN contatore c ON c.misura_utenza = u.codice
WHERE c.codice IS NULL
  AND energia.stabilimento_di_utenza(u.codice) = %(stab)s
ORDER BY u.potenza_nominale_kw DESC, u.descrizione
"""

# Q15 - kWh per pezzo
KWH_PEZZO = """
SELECT u.descrizione AS macchina, l.nome AS linea, ROUND(e.kwh) AS kwh, p.pezzi,
       ROUND(e.kwh / NULLIF(p.pezzi, 0), 4) AS kwh_per_pezzo
FROM macchina_produttiva m
     JOIN utenza u  ON u.codice = m.utenza
     JOIN linea l   ON l.codice = m.linea
     JOIN reparto r ON r.codice = l.reparto
     JOIN (SELECT c.misura_utenza, SUM(g.energia) AS kwh
           FROM contatore c JOIN consumo_giornaliero g ON g.contatore = c.codice
           WHERE c.vettore = 'E' GROUP BY c.misura_utenza) e ON e.misura_utenza = m.utenza
     JOIN (SELECT macchina, SUM(pezzi_prodotti) AS pezzi
           FROM lavorazione GROUP BY macchina) p ON p.macchina = m.utenza
WHERE r.stabilimento = %(stab)s
ORDER BY l.nome, kwh_per_pezzo
"""

# Q12 - energia consumata durante i fermi, per causale
FERMI = """
WITH per_fermo AS (
    SELECT f.id, f.causale,
           COALESCE(f.fine, TIMESTAMP '2026-12-01') - f.inizio AS durata,
           (SELECT SUM(l.energia) FROM lettura l
            WHERE l.contatore = c.codice AND l.valida
              AND l.istante > f.inizio
              AND l.istante - INTERVAL '15 minutes' < COALESCE(f.fine, TIMESTAMP '2026-12-01')) AS kwh
    FROM fermo_macchina f
         JOIN contatore c ON c.misura_utenza = f.macchina AND c.vettore = 'E'
    WHERE energia.stabilimento_di_utenza(f.macchina) = %(stab)s
)
SELECT causale, COUNT(*) AS fermi,
       ROUND(SUM(EXTRACT(EPOCH FROM durata)) / 3600, 1) AS ore,
       ROUND(SUM(kwh), 1) AS kwh_durante_i_fermi
FROM per_fermo
GROUP BY causale
ORDER BY kwh_durante_i_fermi DESC
"""
