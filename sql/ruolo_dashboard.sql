-- =====================================================================
-- Utente del database in SOLA LETTURA per la dashboard.
-- Da eseguire come amministratore (editor SQL di Supabase oppure psql).
-- =====================================================================

-- 1) Una volta sola: crea l'utente. Sostituire la password prima di eseguire
--    (generarla con il password manager) e NON salvarla in questo file.
-- CREATE ROLE dashboard_lettura LOGIN PASSWORD 'scrivi-qui-la-password';

-- 2) Ogni volta che si riesegue schema.sql (che ricrea lo schema energia)
--    e poi query.sql, riassegnare i permessi:
GRANT USAGE ON SCHEMA energia TO dashboard_lettura;
GRANT SELECT ON ALL TABLES IN SCHEMA energia TO dashboard_lettura;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA energia TO dashboard_lettura;
ALTER ROLE dashboard_lettura SET default_transaction_read_only = on;
ALTER ROLE dashboard_lettura SET search_path = energia, public, extensions;
