-- =====================================================================
-- Progetto di Basi di Dati 2026/27 - Touri Nabil, Fofana Moussa
-- Monitoraggio dei consumi energetici di PMI manifatturiere
--
-- Schema logico (DDL) per PostgreSQL 15 o successivo.
-- Esecuzione su un database vuoto:   psql -d <database> -f schema.sql
-- Lo script si puo' rieseguire: in testa cancella lo schema precedente.
-- =====================================================================

BEGIN;
SET client_min_messages = warning;   -- nasconde gli avvisi del DROP ... CASCADE

-- Serve per i vincoli EXCLUDE che vietano periodi sovrapposti
-- (coperture contrattuali e fermi macchina). Creata fuori dallo schema del
-- progetto, cosi' non viene cancellata quando lo script si riesegue.
CREATE EXTENSION IF NOT EXISTS btree_gist;

DROP SCHEMA IF EXISTS energia CASCADE;
CREATE SCHEMA energia;
SET search_path TO energia, public, extensions;


-- ---------------------------------------------------------------------
-- 1. CLIENTI E STABILIMENTI
-- ---------------------------------------------------------------------

CREATE TABLE cliente (
    piva             CHAR(11)      PRIMARY KEY,
    ragione_sociale  VARCHAR(120)  NOT NULL,
    settore          VARCHAR(60)   NOT NULL,
    email            VARCHAR(120)  UNIQUE,                      -- opzionale
    CONSTRAINT ck_cliente_piva  CHECK (piva ~ '^[0-9]{11}$'),
    CONSTRAINT ck_cliente_email CHECK (email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[a-z]{2,}$')
);

-- L'attributo composto Indirizzo e' scomposto nei suoi campi (ristrutturazione).
CREATE TABLE stabilimento (
    codice   VARCHAR(10)   PRIMARY KEY,
    nome     VARCHAR(80)   NOT NULL,
    via      VARCHAR(100)  NOT NULL,
    civico   VARCHAR(10)   NOT NULL,
    cap      CHAR(5)       NOT NULL,
    citta    VARCHAR(60)   NOT NULL,
    cliente  CHAR(11)      NOT NULL
        REFERENCES cliente (piva) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_stabilimento_cap CHECK (cap ~ '^[0-9]{5}$'),
    CONSTRAINT uq_stabilimento_nome UNIQUE (cliente, nome)
);

CREATE TABLE dipendente (
    matricola     VARCHAR(10)  PRIMARY KEY,
    nome          VARCHAR(60)  NOT NULL,
    cognome       VARCHAR(60)  NOT NULL,
    ruolo         VARCHAR(60)  NOT NULL,
    stabilimento  VARCHAR(10)  NOT NULL
        REFERENCES stabilimento (codice) ON UPDATE CASCADE ON DELETE RESTRICT,
    -- Superchiave ridondante ma necessaria: e' il bersaglio della chiave
    -- esterna composta di reparto (responsabile dello stesso stabilimento).
    CONSTRAINT uq_dipendente_stab UNIQUE (matricola, stabilimento)
);

-- Responsabile: 1:1 tradotta con chiave esterna NOT NULL + UNIQUE lato reparto.
-- La chiave esterna composta (responsabile, stabilimento) impone che il
-- responsabile lavori nello stesso stabilimento del reparto, senza trigger.
CREATE TABLE reparto (
    codice         VARCHAR(10)    PRIMARY KEY,
    nome           VARCHAR(60)    NOT NULL,
    superficie_m2  NUMERIC(9,2)   NOT NULL,
    stabilimento   VARCHAR(10)    NOT NULL
        REFERENCES stabilimento (codice) ON UPDATE CASCADE ON DELETE RESTRICT,
    responsabile   VARCHAR(10)    NOT NULL,
    CONSTRAINT ck_reparto_superficie CHECK (superficie_m2 > 0),
    CONSTRAINT uq_reparto_nome UNIQUE (stabilimento, nome),
    CONSTRAINT uq_reparto_responsabile UNIQUE (responsabile),
    CONSTRAINT fk_reparto_responsabile FOREIGN KEY (responsabile, stabilimento)
        REFERENCES dipendente (matricola, stabilimento) ON UPDATE CASCADE ON DELETE RESTRICT
);

CREATE TABLE linea (
    codice   VARCHAR(20)  PRIMARY KEY,
    nome     VARCHAR(60)  NOT NULL,
    reparto  VARCHAR(10)  NOT NULL
        REFERENCES reparto (codice) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT uq_linea_nome UNIQUE (reparto, nome)
);


-- ---------------------------------------------------------------------
-- 2. UTENZE (generalizzazione totale ed esclusiva)
--    Utenza -> MacchinaProduttiva | ImpiantoServizio
--    Tradotta mantenendo padre e figli: i figli hanno associazioni proprie
--    (linea, reparto, lavorazioni, fermi).
--    Esclusivita': colonna "tipo" nel padre + chiave esterna (utenza, tipo).
--    Totalita': trigger differito a fine transazione (sezione 6).
-- ---------------------------------------------------------------------

CREATE TABLE utenza (
    codice               VARCHAR(20)   PRIMARY KEY,
    descrizione          VARCHAR(120)  NOT NULL,
    potenza_nominale_kw  NUMERIC(8,2)  NOT NULL,
    anno_installazione   SMALLINT,                                -- opzionale
    tipo                 CHAR(1)       NOT NULL,
    CONSTRAINT ck_utenza_potenza CHECK (potenza_nominale_kw > 0),
    CONSTRAINT ck_utenza_anno    CHECK (anno_installazione BETWEEN 1950 AND 2100),
    CONSTRAINT ck_utenza_tipo    CHECK (tipo IN ('M', 'S')),      -- M = macchina, S = servizio
    CONSTRAINT uq_utenza_tipo    UNIQUE (codice, tipo)
);

CREATE TABLE macchina_produttiva (
    utenza              VARCHAR(20)   PRIMARY KEY,
    tipo                CHAR(1)       NOT NULL DEFAULT 'M',
    modello             VARCHAR(60)   NOT NULL,
    costruttore         VARCHAR(60)   NOT NULL,
    potenza_standby_kw  NUMERIC(8,2),                             -- opzionale
    linea               VARCHAR(20)   NOT NULL
        REFERENCES linea (codice) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_macchina_tipo    CHECK (tipo = 'M'),
    CONSTRAINT ck_macchina_standby CHECK (potenza_standby_kw >= 0),
    CONSTRAINT fk_macchina_utenza FOREIGN KEY (utenza, tipo)
        REFERENCES utenza (codice, tipo) ON UPDATE CASCADE ON DELETE CASCADE
);

CREATE TABLE impianto_servizio (
    utenza     VARCHAR(20)  PRIMARY KEY,
    tipo       CHAR(1)      NOT NULL DEFAULT 'S',
    categoria  VARCHAR(20)  NOT NULL,
    reparto    VARCHAR(10)  NOT NULL
        REFERENCES reparto (codice) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_impianto_tipo CHECK (tipo = 'S'),
    CONSTRAINT ck_impianto_categoria CHECK (categoria IN
        ('illuminazione', 'climatizzazione', 'aria_compressa', 'uffici', 'altro')),
    CONSTRAINT fk_impianto_utenza FOREIGN KEY (utenza, tipo)
        REFERENCES utenza (codice, tipo) ON UPDATE CASCADE ON DELETE CASCADE
);


-- ---------------------------------------------------------------------
-- 3. CONTATORI E LETTURE
--    Generalizzazione Contatore -> Elettrico | Gas accorpata nel padre:
--    i figli hanno pochi attributi e nessuna associazione propria.
--    Ogni contatore misura esattamente UNA cosa: lo stabilimento intero
--    (contatore fiscale, con POD/PDR), un reparto oppure una utenza.
-- ---------------------------------------------------------------------

CREATE TABLE contatore (
    codice               VARCHAR(20)   PRIMARY KEY,
    data_installazione   DATE          NOT NULL,
    vettore              CHAR(1)       NOT NULL,                  -- E = elettrico, G = gas
    -- attributi del figlio Elettrico
    tensione_v           INTEGER,
    numero_fasi          SMALLINT,
    -- attributi del figlio Gas
    calibro              VARCHAR(5),
    coeff_correzione     NUMERIC(6,4),
    -- POD (elettrico) o PDR (gas): solo per i contatori fiscali
    codice_fornitura     VARCHAR(20)   UNIQUE,
    -- associazione ricorsiva Sottocontatore (ruolo: padre)
    padre                VARCHAR(20)
        REFERENCES contatore (codice) ON UPDATE CASCADE ON DELETE RESTRICT,
    -- cosa misura: esattamente una delle tre
    misura_stabilimento  VARCHAR(10)
        REFERENCES stabilimento (codice) ON UPDATE CASCADE ON DELETE RESTRICT,
    misura_reparto       VARCHAR(10)
        REFERENCES reparto (codice) ON UPDATE CASCADE ON DELETE RESTRICT,
    misura_utenza        VARCHAR(20)
        REFERENCES utenza (codice) ON UPDATE CASCADE ON DELETE RESTRICT,

    CONSTRAINT ck_contatore_vettore CHECK (vettore IN ('E', 'G')),
    -- accorpamento della generalizzazione (t,e): solo gli attributi del proprio figlio
    CONSTRAINT ck_contatore_figlio CHECK (
           (vettore = 'E' AND tensione_v IS NOT NULL AND numero_fasi IS NOT NULL
                          AND calibro IS NULL AND coeff_correzione IS NULL)
        OR (vettore = 'G' AND calibro IS NOT NULL AND coeff_correzione IS NOT NULL
                          AND tensione_v IS NULL AND numero_fasi IS NULL)),
    CONSTRAINT ck_contatore_tensione CHECK (tensione_v > 0),
    CONSTRAINT ck_contatore_fasi     CHECK (numero_fasi IN (1, 3)),
    CONSTRAINT ck_contatore_coeff    CHECK (coeff_correzione > 0),
    CONSTRAINT ck_contatore_misura   CHECK (
        num_nonnulls(misura_stabilimento, misura_reparto, misura_utenza) = 1),
    -- fiscale = misura lo stabilimento = radice della gerarchia = ha il POD/PDR
    CONSTRAINT ck_contatore_fiscale CHECK (
            (misura_stabilimento IS NOT NULL) = (padre IS NULL)
        AND (misura_stabilimento IS NOT NULL) = (codice_fornitura IS NOT NULL)),
    -- formato del POD (IT + 3 cifre del distributore + E + 8 cifre) e del PDR (14 cifre)
    CONSTRAINT ck_contatore_pod CHECK (
           codice_fornitura IS NULL
        OR (vettore = 'E' AND codice_fornitura ~ '^IT[0-9]{3}E[0-9]{8}$')
        OR (vettore = 'G' AND codice_fornitura ~ '^[0-9]{14}$')),
    CONSTRAINT ck_contatore_no_autoanello CHECK (padre <> codice),
    -- un solo contatore fiscale per vettore in ogni stabilimento,
    -- al massimo un contatore per vettore su ogni reparto, uno per utenza
    CONSTRAINT uq_contatore_stab    UNIQUE (misura_stabilimento, vettore),
    CONSTRAINT uq_contatore_reparto UNIQUE (misura_reparto, vettore),
    CONSTRAINT uq_contatore_utenza  UNIQUE (misura_utenza)
);

-- Entita' debole: identificata da contatore + istante.
-- "energia" e' quella consumata nei 15 minuti che finiscono in "istante"
-- (kWh per l'elettrico, Sm3 per il gas).
CREATE TABLE lettura (
    contatore  VARCHAR(20)     NOT NULL
        REFERENCES contatore (codice) ON UPDATE CASCADE ON DELETE CASCADE,
    istante    TIMESTAMP(0)    NOT NULL,
    energia    NUMERIC(12,3)   NOT NULL,
    valida     BOOLEAN         NOT NULL DEFAULT TRUE,
    PRIMARY KEY (contatore, istante),
    CONSTRAINT ck_lettura_energia CHECK (energia >= 0),
    CONSTRAINT ck_lettura_quarto  CHECK (
        date_trunc('minute', istante) = istante
        AND EXTRACT(MINUTE FROM istante)::INT % 15 = 0)
);


-- ---------------------------------------------------------------------
-- 4. FORNITORI, CONTRATTI, PREZZI, COPERTURE
-- ---------------------------------------------------------------------

CREATE TABLE fornitore (
    piva             CHAR(11)      PRIMARY KEY,
    ragione_sociale  VARCHAR(120)  NOT NULL,
    via              VARCHAR(100)  NOT NULL,
    civico           VARCHAR(10)   NOT NULL,
    cap              CHAR(5)       NOT NULL,
    citta            VARCHAR(60)   NOT NULL,
    CONSTRAINT ck_fornitore_piva CHECK (piva ~ '^[0-9]{11}$'),
    CONSTRAINT ck_fornitore_cap  CHECK (cap ~ '^[0-9]{5}$')
);

CREATE TABLE contratto (
    codice       VARCHAR(20)  PRIMARY KEY,
    vettore      CHAR(1)      NOT NULL,
    data_inizio  DATE         NOT NULL,
    data_fine    DATE,                                            -- NULL = a tempo indeterminato
    cliente      CHAR(11)     NOT NULL
        REFERENCES cliente (piva) ON UPDATE CASCADE ON DELETE RESTRICT,
    fornitore    CHAR(11)     NOT NULL
        REFERENCES fornitore (piva) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_contratto_vettore CHECK (vettore IN ('E', 'G')),
    CONSTRAINT ck_contratto_date    CHECK (data_fine > data_inizio)
);

-- Entita' debole: identificata da contratto + fascia.
-- F1, F2, F3 = fasce orarie dell'elettrico; F0 = prezzo unico (monorario, gas).
CREATE TABLE prezzo_fascia (
    contratto  VARCHAR(20)    NOT NULL
        REFERENCES contratto (codice) ON UPDATE CASCADE ON DELETE CASCADE,
    fascia     CHAR(2)        NOT NULL,
    prezzo     NUMERIC(8,5)   NOT NULL,                           -- euro/kWh o euro/Sm3
    PRIMARY KEY (contratto, fascia),
    CONSTRAINT ck_prezzo_fascia CHECK (fascia IN ('F0', 'F1', 'F2', 'F3')),
    CONSTRAINT ck_prezzo_valore CHECK (prezzo > 0)
);

-- Associazione N:M con attributi. Un contatore puo' cambiare contratto nel
-- tempo (piu' righe), ma non puo' avere due coperture nello stesso periodo.
CREATE TABLE copertura (
    contratto         VARCHAR(20)  NOT NULL
        REFERENCES contratto (codice) ON UPDATE CASCADE ON DELETE CASCADE,
    contatore         VARCHAR(20)  NOT NULL
        REFERENCES contatore (codice) ON UPDATE CASCADE ON DELETE CASCADE,
    data_attivazione  DATE         NOT NULL,
    data_cessazione   DATE,                                       -- NULL = ancora attiva
    PRIMARY KEY (contratto, contatore, data_attivazione),
    CONSTRAINT ck_copertura_date CHECK (data_cessazione > data_attivazione),
    CONSTRAINT ex_copertura_sovrapposta EXCLUDE USING gist (
        contatore WITH =,
        daterange(data_attivazione, data_cessazione, '[)') WITH &&)
);


-- ---------------------------------------------------------------------
-- 5. PRODUZIONE: TURNI, ORDINI, LAVORAZIONI, FERMI
-- ---------------------------------------------------------------------

-- Turni uguali per tutti gli stabilimenti. Il turno di notte attraversa
-- la mezzanotte: per convenzione appartiene alla data in cui inizia.
CREATE TABLE turno (
    codice      CHAR(1)  PRIMARY KEY,
    ora_inizio  TIME(0)  NOT NULL UNIQUE,
    ora_fine    TIME(0)  NOT NULL UNIQUE,
    CONSTRAINT ck_turno_codice CHECK (codice IN ('M', 'P', 'N')),  -- mattina, pomeriggio, notte
    CONSTRAINT ck_turno_orari  CHECK (ora_inizio <> ora_fine)
);

-- Il numero d'ordine e' unico solo dentro lo stabilimento che lo emette:
-- chiave surrogata + UNIQUE sulla coppia naturale.
CREATE TABLE ordine_produzione (
    id                  INTEGER       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    numero              VARCHAR(20)   NOT NULL,
    stabilimento        VARCHAR(10)   NOT NULL
        REFERENCES stabilimento (codice) ON UPDATE CASCADE ON DELETE RESTRICT,
    articolo            VARCHAR(80)   NOT NULL,
    quantita_richiesta  INTEGER       NOT NULL,
    data_emissione      DATE          NOT NULL,
    CONSTRAINT uq_ordine_numero UNIQUE (stabilimento, numero),
    CONSTRAINT ck_ordine_quantita CHECK (quantita_richiesta > 0)
);

-- Identificatore esterno: macchina + data + turno.
CREATE TABLE lavorazione (
    macchina        VARCHAR(20)  NOT NULL
        REFERENCES macchina_produttiva (utenza) ON UPDATE CASCADE ON DELETE RESTRICT,
    data            DATE         NOT NULL,
    turno           CHAR(1)      NOT NULL
        REFERENCES turno (codice) ON UPDATE CASCADE ON DELETE RESTRICT,
    ordine          INTEGER      NOT NULL
        REFERENCES ordine_produzione (id) ON UPDATE CASCADE ON DELETE RESTRICT,
    pezzi_prodotti  INTEGER      NOT NULL,
    PRIMARY KEY (macchina, data, turno),
    CONSTRAINT ck_lavorazione_pezzi CHECK (pezzi_prodotti >= 0)
);

CREATE TABLE fermo_macchina (
    id             INTEGER       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    macchina       VARCHAR(20)   NOT NULL
        REFERENCES macchina_produttiva (utenza) ON UPDATE CASCADE ON DELETE RESTRICT,
    inizio         TIMESTAMP(0)  NOT NULL,
    fine           TIMESTAMP(0),                                  -- NULL = fermo in corso
    causale        VARCHAR(20)   NOT NULL,
    registrato_da  VARCHAR(10)   NOT NULL
        REFERENCES dipendente (matricola) ON UPDATE CASCADE ON DELETE RESTRICT,
    CONSTRAINT ck_fermo_causale CHECK (causale IN
        ('guasto', 'setup', 'mancanza_materiale', 'manutenzione')),
    CONSTRAINT ck_fermo_durata CHECK (fine > inizio),
    CONSTRAINT ex_fermo_sovrapposto EXCLUDE USING gist (
        macchina WITH =,
        tsrange(inizio, fine, '[)') WITH &&)
);


-- ---------------------------------------------------------------------
-- 6. VINCOLI CHE RICHIEDONO PIU' TABELLE (funzioni e trigger)
-- ---------------------------------------------------------------------

-- Stabilimento in cui si trova un'utenza (macchina: linea -> reparto;
-- impianto: reparto).
CREATE FUNCTION stabilimento_di_utenza(p_utenza VARCHAR)
RETURNS VARCHAR LANGUAGE sql STABLE AS $$
    SELECT r.stabilimento
    FROM macchina_produttiva m
         JOIN linea l   ON l.codice = m.linea
         JOIN reparto r ON r.codice = l.reparto
    WHERE m.utenza = p_utenza
    UNION ALL
    SELECT r.stabilimento
    FROM impianto_servizio i
         JOIN reparto r ON r.codice = i.reparto
    WHERE i.utenza = p_utenza
$$;

-- Stabilimento misurato da un contatore, a partire da cosa misura.
CREATE FUNCTION stabilimento_misurato(p_stab VARCHAR, p_reparto VARCHAR, p_utenza VARCHAR)
RETURNS VARCHAR LANGUAGE sql STABLE AS $$
    SELECT COALESCE(
        p_stab,
        (SELECT stabilimento FROM reparto WHERE codice = p_reparto),
        stabilimento_di_utenza(p_utenza))
$$;

CREATE FUNCTION stabilimento_di_contatore(p_contatore VARCHAR)
RETURNS VARCHAR LANGUAGE sql STABLE AS $$
    SELECT stabilimento_misurato(misura_stabilimento, misura_reparto, misura_utenza)
    FROM contatore WHERE codice = p_contatore
$$;

-- V1-V3. Gerarchia dei contatori: il padre misura lo stesso vettore, sta nello
-- stesso stabilimento e la gerarchia non ha cicli.
CREATE FUNCTION trg_contatore_gerarchia() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_padre contatore%ROWTYPE;
    v_cursore VARCHAR := NEW.padre;
    v_passi INT := 0;
BEGIN
    IF NEW.padre IS NULL THEN
        RETURN NEW;
    END IF;
    SELECT * INTO v_padre FROM contatore WHERE codice = NEW.padre;
    IF v_padre.vettore <> NEW.vettore THEN
        RAISE EXCEPTION 'Il contatore % (vettore %) non puo'' stare sotto % (vettore %)',
            NEW.codice, NEW.vettore, v_padre.codice, v_padre.vettore;
    END IF;
    IF stabilimento_di_contatore(NEW.padre)
       IS DISTINCT FROM stabilimento_misurato(NEW.misura_stabilimento, NEW.misura_reparto, NEW.misura_utenza) THEN
        RAISE EXCEPTION 'Il contatore % e il suo padre % sono in stabilimenti diversi',
            NEW.codice, NEW.padre;
    END IF;
    WHILE v_cursore IS NOT NULL LOOP
        IF v_cursore = NEW.codice THEN
            RAISE EXCEPTION 'Ciclo nella gerarchia dei contatori passando da %', NEW.codice;
        END IF;
        v_passi := v_passi + 1;
        EXIT WHEN v_passi > 100;
        SELECT padre INTO v_cursore FROM contatore WHERE codice = v_cursore;
    END LOOP;
    RETURN NEW;
END $$;

CREATE TRIGGER contatore_gerarchia
    BEFORE INSERT OR UPDATE OF padre, vettore, misura_stabilimento, misura_reparto, misura_utenza
    ON contatore FOR EACH ROW EXECUTE FUNCTION trg_contatore_gerarchia();

-- V4-V5. Copertura: solo contatori fiscali, stesso vettore del contratto,
-- stabilimento del cliente a cui e' intestato il contratto.
CREATE FUNCTION trg_copertura_coerenza() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_contatore contatore%ROWTYPE;
    v_contratto contratto%ROWTYPE;
BEGIN
    SELECT * INTO v_contatore FROM contatore WHERE codice = NEW.contatore;
    SELECT * INTO v_contratto FROM contratto WHERE codice = NEW.contratto;
    IF v_contatore.misura_stabilimento IS NULL THEN
        RAISE EXCEPTION 'Il contatore % non e'' fiscale: solo POD e PDR hanno un contratto',
            NEW.contatore;
    END IF;
    IF v_contatore.vettore <> v_contratto.vettore THEN
        RAISE EXCEPTION 'Il contratto % (vettore %) non puo'' coprire il contatore % (vettore %)',
            NEW.contratto, v_contratto.vettore, NEW.contatore, v_contatore.vettore;
    END IF;
    IF (SELECT cliente FROM stabilimento WHERE codice = v_contatore.misura_stabilimento)
       <> v_contratto.cliente THEN
        RAISE EXCEPTION 'Il contratto % e'' intestato a un cliente diverso da quello del contatore %',
            NEW.contratto, NEW.contatore;
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER copertura_coerenza
    BEFORE INSERT OR UPDATE ON copertura
    FOR EACH ROW EXECUTE FUNCTION trg_copertura_coerenza();

-- V6. Un fermo e' registrato da un dipendente dello stabilimento della macchina.
CREATE FUNCTION trg_fermo_coerenza() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF (SELECT stabilimento FROM dipendente WHERE matricola = NEW.registrato_da)
       <> stabilimento_di_utenza(NEW.macchina) THEN
        RAISE EXCEPTION 'Il dipendente % non lavora nello stabilimento della macchina %',
            NEW.registrato_da, NEW.macchina;
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER fermo_coerenza
    BEFORE INSERT OR UPDATE OF macchina, registrato_da ON fermo_macchina
    FOR EACH ROW EXECUTE FUNCTION trg_fermo_coerenza();

-- V7. Una lavorazione appartiene a un ordine dello stesso stabilimento della macchina.
CREATE FUNCTION trg_lavorazione_coerenza() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF (SELECT stabilimento FROM ordine_produzione WHERE id = NEW.ordine)
       <> stabilimento_di_utenza(NEW.macchina) THEN
        RAISE EXCEPTION 'L''ordine % non e'' dello stabilimento della macchina %',
            NEW.ordine, NEW.macchina;
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER lavorazione_coerenza
    BEFORE INSERT OR UPDATE OF macchina, ordine ON lavorazione
    FOR EACH ROW EXECUTE FUNCTION trg_lavorazione_coerenza();

-- V8. Totalita' della generalizzazione Utenza: a fine transazione ogni utenza
-- deve avere la riga del proprio figlio. Il controllo e' differito perche' padre e
-- figlio si inseriscono con due INSERT separati nella stessa transazione.
CREATE FUNCTION trg_utenza_totale() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM utenza WHERE codice = NEW.codice)
       AND NOT EXISTS (SELECT 1 FROM macchina_produttiva WHERE utenza = NEW.codice)
       AND NOT EXISTS (SELECT 1 FROM impianto_servizio   WHERE utenza = NEW.codice) THEN
        RAISE EXCEPTION 'L''utenza % non e'' ne'' una macchina produttiva ne'' un impianto di servizio',
            NEW.codice;
    END IF;
    RETURN NULL;
END $$;

CREATE CONSTRAINT TRIGGER utenza_totale
    AFTER INSERT OR UPDATE ON utenza
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION trg_utenza_totale();

-- Stesso controllo quando si cancella la riga del figlio lasciando il padre.
CREATE FUNCTION trg_figlio_cancellato() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM utenza WHERE codice = OLD.utenza)
       AND NOT EXISTS (SELECT 1 FROM macchina_produttiva WHERE utenza = OLD.utenza)
       AND NOT EXISTS (SELECT 1 FROM impianto_servizio   WHERE utenza = OLD.utenza) THEN
        RAISE EXCEPTION 'L''utenza % e'' rimasta senza figlio: cancellare l''utenza o reinserirne il tipo',
            OLD.utenza;
    END IF;
    RETURN NULL;
END $$;

CREATE CONSTRAINT TRIGGER macchina_cancellata
    AFTER DELETE ON macchina_produttiva
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION trg_figlio_cancellato();

CREATE CONSTRAINT TRIGGER impianto_cancellato
    AFTER DELETE ON impianto_servizio
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION trg_figlio_cancellato();

COMMIT;
