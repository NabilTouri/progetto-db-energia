"""
Generatore dei dati di esempio per il progetto di Basi di Dati.

Produce sql/dati.sql: aziende, stabilimenti e persone INVENTATE, con un mese di
letture ogni 15 minuti (novembre 2026) coerenti con la produzione:
  - le macchine consumano di piu' quando lavorano, poco in standby e durante i fermi;
  - il contatore di reparto misura la somma delle sue utenze (con un piccolo errore);
  - il POD misura i reparti piu' una quota NON monitorata (illuminazione esterna,
    perdite, uffici senza contatore...), diversa per ogni stabilimento.

Uso:   python scripts/genera_dati.py            (scrive sql/dati.sql)
Poi:   psql "$DATABASE_URL" -f sql/dati.sql
Il seme casuale e' fisso: rieseguendo lo script si ottengono sempre gli stessi dati.
"""

import random
from datetime import date, datetime, timedelta
from pathlib import Path

random.seed(2026)

INIZIO = datetime(2026, 11, 1)
GIORNI = 30
QUARTO = timedelta(minutes=15)
OUT = Path(__file__).resolve().parent.parent / "sql" / "dati.sql"

# --------------------------------------------------------------------------
# Anagrafiche (tutte inventate)
# --------------------------------------------------------------------------

CLIENTI = [
    # piva, ragione sociale, settore, email
    ("03481250176", "Meccanica Sebina Srl", "Lavorazioni meccaniche di precisione", "energia@meccanicasebina.it"),
    ("02957310984", "Stampaggi Benacensi Spa", "Stampaggio lamiera", "facility@stampaggibenacensi.it"),
    ("04120680172", "Torneria Bassa Bresciana Srl", "Torneria automatica", None),
    ("01876540985", "Viterie Valcamonica Srl", "Viteria e bulloneria", "amministrazione@viterievalcamonica.it"),
]

# codice, nome, via, civico, cap, citta, cliente, turni lavorati, ha_gas, quota non monitorata
STABILIMENTI = [
    ("SEB01", "Sede di Iseo",        "Via dell'Industria", "14", "25049", "Iseo",             "03481250176", "MP",  True,  0.12),
    ("SEB02", "Sede di Rovato",      "Via Franciacorta",   "220", "25038", "Rovato",          "03481250176", "MP",  False, 0.18),
    ("BEN01", "Sede di Lonato",      "Via Mantova",        "61", "25017", "Lonato del Garda", "02957310984", "MPN", True,  0.09),
    ("BAS01", "Sede di Manerbio",    "Via Artigianato",    "7",  "25025", "Manerbio",         "04120680172", "MP",  True,  0.22),
    ("VAL01", "Sede di Darfo",       "Via Nazionale",      "88", "25047", "Darfo Boario Terme", "01876540985", "MP", False, 0.15),
]

FORNITORI = [
    ("08812340155", "Energia Padana Spa", "Corso Venezia", "40", "20121", "Milano"),
    ("09455610962", "Alpi Power Srl",     "Via Sondrio",   "3",  "23100", "Sondrio"),
    ("07733120988", "Lumbard Gas Srl",    "Via Cefalonia", "55", "25124", "Brescia"),
]

NOMI = ["Marco", "Luca", "Giulia", "Sara", "Paolo", "Andrea", "Francesca", "Matteo",
        "Elena", "Davide", "Chiara", "Stefano", "Alessandro", "Federica", "Simone", "Martina",
        "Giorgio", "Valentina", "Roberto", "Silvia"]
COGNOMI = ["Bianchi", "Rossi", "Ferrari", "Bonetti", "Zanardelli", "Belotti", "Gatti",
           "Mazzoleni", "Pedrali", "Ghidini", "Facchetti", "Cominelli", "Raineri", "Zubani",
           "Tognoli", "Bertoli", "Abeni", "Pasotti", "Lancini", "Chiari"]

# Reparti produttivi per tipo di stabilimento: (sigla, nome, superficie, linee)
# ogni linea: (nome, articolo, [(descrizione, modello, costruttore, kW, standby kW o None, pezzi/ora)])
LAYOUT = {
    "SEB": [
        ("TOR", "Tornitura", 900, [
            ("Linea torni CNC", "Albero motore 40 mm", [
                ("Tornio CNC", "NLX 2500", "DMG Mori", 22, 1.5, 28),
                ("Tornio CNC", "NLX 2500", "DMG Mori", 22, 1.5, 28),
                ("Tornio CNC bimandrino", "Puma 2600SY", "Doosan", 30, 2.0, 35)]),
            ("Linea fresatura", "Flangia in acciaio", [
                ("Centro di lavoro", "DMU 65", "DMG Mori", 25, 2.2, 12),
                ("Centro di lavoro", "VF-4", "Haas", 22, None, 10)])]),
        ("TRT", "Trattamenti", 450, [
            ("Linea rettifica", "Albero rettificato", [
                ("Rettificatrice", "S33", "Studer", 18, 1.0, 20),
                ("Lavatrice industriale", "LX-800", "Pero", 15, None, 60)])]),
    ],
    "BEN": [
        ("STA", "Stampaggio", 1600, [
            ("Linea presse grandi", "Staffa in lamiera", [
                ("Pressa 400 t", "SMG 400", "Schuler", 75, 4.0, 600),
                ("Pressa 250 t", "P250", "Schuler", 45, 3.0, 720),
                ("Pressa 250 t", "P250", "Schuler", 45, 3.0, 720)]),
            ("Linea presse piccole", "Rondella sagomata", [
                ("Pressa 100 t", "BSTA 810", "Bruderer", 22, 1.0, 2400),
                ("Pressa 100 t", "BSTA 810", "Bruderer", 22, 1.0, 2400)])]),
        ("SAL", "Saldatura", 700, [
            ("Linea robot di saldatura", "Telaio saldato", [
                ("Isola robot di saldatura", "TA-1400", "Panasonic", 18, 1.2, 30),
                ("Isola robot di saldatura", "TA-1400", "Panasonic", 18, 1.2, 30),
                ("Saldatrice a punti", "PMP 150", "Tecna", 35, None, 90)])]),
    ],
    "BAS": [
        ("TOR", "Torneria automatica", 1100, [
            ("Linea plurimandrino", "Raccordo idraulico", [
                ("Plurimandrino", "MS32", "Index", 40, 2.5, 180),
                ("Plurimandrino", "MS32", "Index", 40, 2.5, 180)]),
            ("Linea fantina mobile", "Perno calibrato", [
                ("Tornio a fantina mobile", "L20", "Citizen", 15, 0.8, 90),
                ("Tornio a fantina mobile", "L20", "Citizen", 15, 0.8, 90),
                ("Tornio a fantina mobile", "SR-20", "Star", 14, None, 85)])]),
        ("TER", "Trattamento termico", 500, [
            ("Linea forni", "Perno temprato", [
                ("Forno di tempra a gas", "TG-900", "Ipsen", 20, 2.0, 400)])]),
    ],
    "VAL": [
        ("STA", "Stampaggio a freddo", 1300, [
            ("Linea stampatrici", "Vite M8", [
                ("Stampatrice a freddo", "NBP-165", "National", 55, 3.0, 6000),
                ("Stampatrice a freddo", "NBP-165", "National", 55, 3.0, 6000)]),
            ("Linea rullatrici", "Vite M8 rullata", [
                ("Rullatrice", "RT-25", "Hartford", 18, 1.0, 7000),
                ("Rullatrice", "RT-25", "Hartford", 18, None, 7000)])]),
        ("CON", "Controllo e confezionamento", 600, [
            ("Linea selezione ottica", "Vite M8 confezionata", [
                ("Selezionatrice ottica", "OS-6", "Dimac", 8, 0.5, 9000),
                ("Confezionatrice", "CF-30", "Bossar", 12, None, 9000)])]),
    ],
}

# impianti di servizio del reparto "Servizi generali": (descrizione, categoria, kW, ha contatore)
SERVIZI = [
    ("Compressore aria centrale", "aria_compressa", 37, True),
    ("Illuminazione capannone", "illuminazione", 18, False),
    ("Climatizzazione uffici", "climatizzazione", 25, True),
    ("Uffici e server", "uffici", 10, False),
]

TURNI = {"M": (6, 14), "P": (14, 22), "N": (22, 6)}
CAUSALI = [("guasto", 0.30), ("setup", 0.35), ("mancanza_materiale", 0.15), ("manutenzione", 0.20)]


def q(v):
    """Valore SQL letterale."""
    if v is None:
        return "NULL"
    if isinstance(v, bool):
        return "TRUE" if v else "FALSE"
    if isinstance(v, (int, float)):
        return str(v)
    return "'" + str(v).replace("'", "''") + "'"


def insert(table, rows, cols=None):
    if not rows:
        return ""
    head = f"INSERT INTO {table}" + (f" ({', '.join(cols)})" if cols else "") + " VALUES\n"
    return head + ",\n".join("  (" + ", ".join(q(v) for v in r) + ")" for r in rows) + ";\n\n"


def copy(table, cols, rows):
    out = [f"COPY {table} ({', '.join(cols)}) FROM stdin;"]
    for r in rows:
        out.append("\t".join("\\N" if v is None else str(v) for v in r))
    out.append("\\.\n")
    return "\n".join(out) + "\n"


# --------------------------------------------------------------------------
# Costruzione delle anagrafiche
# --------------------------------------------------------------------------

dipendenti, reparti, linee, utenze, macchine, impianti = [], [], [], [], [], []
contatori, ordini = [], []
info_stab = {}           # codice -> dati utili alla simulazione
matricola = 100

for (cod, nome, via, civ, cap, citta, cli, turni, gas, quota) in STABILIMENTI:
    tipo = cod[:3]
    s = {"turni": turni, "gas": gas, "quota": quota, "reparti": [], "macchine": [],
         "impianti": [], "dip": []}
    info_stab[cod] = s

    # dipendenti: un responsabile per reparto + operatori e manutentori
    n_rep = len(LAYOUT[tipo]) + 1
    ruoli = ["Capo reparto"] * n_rep + ["Manutentore", "Manutentore", "Operatore", "Operatore",
                                         "Operatore", "Energy manager"]
    for ruolo in ruoli:
        matricola += 1
        m = f"D{matricola}"
        dipendenti.append((m, random.choice(NOMI), random.choice(COGNOMI), ruolo, cod))
        s["dip"].append((m, ruolo))
    capi = [m for m, r in s["dip"] if r == "Capo reparto"]

    # contatori fiscali
    pod = f"C-{cod}-POD"
    contatori.append(dict(codice=pod, data_installazione="2019-03-01", vettore="E", tensione_v=15000,
                          numero_fasi=3, codice_fornitura=f"IT0{random.randint(10, 99)}E{random.randint(10**7, 10**8 - 1)}",
                          misura_stabilimento=cod))
    if gas:
        contatori.append(dict(codice=f"C-{cod}-PDR", data_installazione="2019-03-01", vettore="G",
                              calibro="G65", coeff_correzione=1.0215,
                              codice_fornitura=str(random.randint(10**13, 10**14 - 1)),
                              misura_stabilimento=cod))

    # reparti produttivi
    for i, (sig, rnome, sup, lin) in enumerate(LAYOUT[tipo]):
        rcod = f"{cod}-{sig}"
        reparti.append((rcod, rnome, sup, cod, capi[i]))
        s["reparti"].append(rcod)
        rcont = f"C-{rcod}"
        contatori.append(dict(codice=rcont, data_installazione="2023-02-15", vettore="E", tensione_v=400,
                              numero_fasi=3, padre=pod, misura_reparto=rcod))
        for j, (lnome, articolo, mac) in enumerate(lin, start=1):
            lcod = f"{rcod}-L{j}"
            linee.append((lcod, lnome, rcod))
            for k, (descr, modello, costr, kw, stby, rate) in enumerate(mac, start=1):
                ucod = f"U-{lcod}-M{k}"
                anno = random.choice([2012, 2015, 2017, 2019, 2021, 2023, None])
                utenze.append((ucod, f"{descr} {k}", kw, anno, "M"))
                macchine.append((ucod, modello, costr, stby, lcod))
                is_gas = "gas" in descr.lower()
                mdata = dict(cod=ucod, kw=kw, stby=stby, rate=rate, reparto=rcod, articolo=articolo,
                             linea=lcod, gas=is_gas)
                s["macchine"].append(mdata)
                if is_gas:
                    contatori.append(dict(codice=f"C-{ucod}", data_installazione="2024-01-10", vettore="G",
                                          calibro="G16", coeff_correzione=1.0215,
                                          padre=f"C-{cod}-PDR", misura_utenza=ucod))
                elif random.random() < 0.55:
                    contatori.append(dict(codice=f"C-{ucod}", data_installazione="2024-01-10", vettore="E",
                                          tensione_v=400, numero_fasi=3, padre=rcont, misura_utenza=ucod))

    # reparto servizi generali
    rcod = f"{cod}-SRV"
    reparti.append((rcod, "Servizi generali", 350, cod, capi[-1]))
    s["reparti"].append(rcod)
    rcont = f"C-{rcod}"
    contatori.append(dict(codice=rcont, data_installazione="2023-02-15", vettore="E", tensione_v=400,
                          numero_fasi=3, padre=pod, misura_reparto=rcod))
    for k, (descr, cat, kw, ha_cont) in enumerate(SERVIZI, start=1):
        ucod = f"U-{rcod}-S{k}"
        utenze.append((ucod, descr, kw, random.choice([2016, 2018, 2020, None]), "S"))
        impianti.append((ucod, cat, rcod))
        s["impianti"].append(dict(cod=ucod, kw=kw, cat=cat, reparto=rcod))
        if ha_cont:
            contatori.append(dict(codice=f"C-{ucod}", data_installazione="2024-01-10", vettore="E",
                                  tensione_v=400, numero_fasi=3, padre=rcont, misura_utenza=ucod))

    # ordini di produzione: due per articolo nel mese
    articoli = sorted({m["articolo"] for m in s["macchine"]})
    s["ordini"] = {}
    n = 1
    for art in articoli:
        for k in range(2):
            numero = f"OP-26-{n:04d}"
            n += 1
            ordini.append((numero, cod, art, 0, (INIZIO - timedelta(days=5) + timedelta(days=14 * k)).date()))
            s["ordini"].setdefault(art, []).append(numero)

# --------------------------------------------------------------------------
# Contratti, prezzi e coperture
# --------------------------------------------------------------------------

contratti, prezzi, coperture = [], [], []
for idx, (piva, rs, *_r) in enumerate(CLIENTI):
    stabs = [st for st in STABILIMENTI if st[6] == piva]
    # elettrico: contratto vecchio fino al 30/06/2026, nuovo dal 01/07/2026 (cambio fornitore)
    old, new = f"CE-{idx + 1}-2025", f"CE-{idx + 1}-2026"
    contratti.append((old, "E", "2025-01-01", "2026-06-30", piva, FORNITORI[idx % 2][0]))
    contratti.append((new, "E", "2026-07-01", None, piva, FORNITORI[(idx + 1) % 2][0]))
    base = 0.118 + 0.006 * idx
    for c, sconto in ((old, 0.0), (new, -0.007)):
        prezzi += [(c, "F1", round(base + 0.031 + sconto, 5)), (c, "F2", round(base + 0.014 + sconto, 5)),
                   (c, "F3", round(base + sconto, 5))]
    for st in stabs:
        coperture.append((old, f"C-{st[0]}-POD", "2025-01-01", "2026-07-01"))
        coperture.append((new, f"C-{st[0]}-POD", "2026-07-01", None))
    if any(st[8] for st in stabs):
        g = f"CG-{idx + 1}-2025"
        contratti.append((g, "G", "2025-10-01", None, piva, FORNITORI[2][0]))
        prezzi.append((g, "F0", round(0.47 + 0.01 * idx, 5)))
        for st in stabs:
            if st[8]:
                coperture.append((g, f"C-{st[0]}-PDR", "2025-10-01", None))

# --------------------------------------------------------------------------
# Simulazione di un mese: lavorazioni, fermi, letture
# --------------------------------------------------------------------------

slots = [INIZIO + QUARTO * i for i in range(GIORNI * 96)]


def turno_di(t, turni_stab):
    """Turno lavorato a cui appartiene l'istante t (o None) e data del turno."""
    h = t.hour
    for c, (a, b) in TURNI.items():
        if c not in turni_stab:
            continue
        if a < b and a <= h < b:
            giorno = t.date()
        elif a > b and (h >= a or h < b):
            giorno = t.date() if h >= a else (t - timedelta(days=1)).date()
        else:
            continue
        if giorno.weekday() < 5:           # si lavora dal lunedi' al venerdi'
            return c, giorno
    return None, None


lavorazioni, fermi = [], []
carico = {}                                 # (utenza, slot) -> kWh elettrici nel quarto d'ora
carico_gas = {}                             # (utenza, slot) -> Sm3 di gas nel quarto d'ora

for cod, s in info_stab.items():
    dip_fermi = [m for m, r in s["dip"] if r in ("Manutentore", "Operatore", "Capo reparto")]
    for m in s["macchine"]:
        # fermi del mese: da 0 a 5 per macchina, durante i turni lavorati
        intervalli = []
        for _ in range(random.choice([0, 0, 1, 2, 3, 4, 5])):
            for _try in range(20):
                t0 = random.choice(slots)
                tc, _g = turno_di(t0, s["turni"])
                if tc is None:
                    continue
                t0 = t0 + timedelta(minutes=random.randint(0, 14))
                durata = timedelta(minutes=random.choice([15, 20, 30, 45, 60, 90, 120, 180, 240]))
                t1 = t0 + durata
                if any(a < t1 and t0 < b for a, b in intervalli):
                    continue
                causale = random.choices([c for c, _ in CAUSALI], [w for _, w in CAUSALI])[0]
                intervalli.append((t0, t1))
                fermi.append([m["cod"], t0, t1, causale, random.choice(dip_fermi)])
                break
        m["fermi"] = intervalli

        # lavorazioni: una per macchina, giorno e turno lavorato
        visti = set()
        for t in slots:
            tc, g = turno_di(t, s["turni"])
            if tc is None or (g, tc) in visti:
                continue
            visti.add((g, tc))
            ore_ferme = sum(max(0, (min(b, t + timedelta(hours=8)) - max(a, t)).total_seconds())
                            for a, b in intervalli) / 3600
            pezzi = int(m["rate"] * max(0, 8 - ore_ferme - 0.5) * random.uniform(0.82, 1.0))
            ordine = s["ordini"][m["articolo"]][0 if g.day <= 15 else 1]
            lavorazioni.append((m["cod"], g, tc, cod, ordine, pezzi))

        # profilo di carico
        for t in slots:
            tc, _g = turno_di(t, s["turni"])
            fermo = any(a < t + QUARTO and t < b for a, b in intervalli)
            if m["gas"]:
                # forno: Sm3 di gas per quarto d'ora (circa 18 Sm3/h a regime, 3 di mantenimento)
                v = (18 if tc and not fermo else 3) * 0.25 * random.uniform(0.9, 1.1)
                carico_gas[(m["cod"], t)] = v
            if tc and not fermo:
                kw = m["kw"] * random.uniform(0.55, 0.85)
            elif tc and fermo:
                kw = (m["stby"] or m["kw"] * 0.04) * random.uniform(0.9, 1.3)
            else:
                # fuori turno: chi ha lo standby resta acceso, le altre quasi spente
                kw = (m["stby"] or m["kw"] * 0.01) * random.uniform(0.8, 1.2)
            carico[(m["cod"], t)] = kw * 0.25

    for im in s["impianti"]:
        for t in slots:
            tc, _g = turno_di(t, s["turni"])
            ufficio = t.weekday() < 5 and 8 <= t.hour < 18
            if im["cat"] == "aria_compressa":
                f = 0.7 if tc else 0.18           # le perdite d'aria fanno lavorare il compressore anche di notte
            elif im["cat"] == "illuminazione":
                f = 0.9 if tc else 0.08
            elif im["cat"] == "climatizzazione":
                f = 0.55 if ufficio else 0.05
            else:
                f = 0.6 if ufficio else 0.12
            carico[(im["cod"], t)] = im["kw"] * f * random.uniform(0.9, 1.1) * 0.25

# chiusura dei turni notturni a cavallo di fine mese: un fermo resta aperto
ultimo = max(fermi, key=lambda f: f[1])     # e' per forza l'ultimo fermo della sua macchina
ultimo[2] = None

# letture: utenze con contatore, reparti, POD, PDR
cont_by_codice = {c["codice"]: c for c in contatori}
letture = []


def aggiungi(cod_cont, valori):
    for t, v in zip(slots, valori):
        istante = t + QUARTO                   # l'energia e' quella del quarto d'ora che finisce qui
        valida = random.random() > 0.003
        letture.append((cod_cont, istante.strftime("%Y-%m-%d %H:%M:%S"),
                        f"{(v if valida else 0):.3f}", "t" if valida else "f"))


for cod, s in info_stab.items():
    tutte = s["macchine"] + s["impianti"]
    per_reparto = {r: [u for u in tutte if u["reparto"] == r] for r in s["reparti"]}
    tot_reparti = [0.0] * len(slots)
    for r, us in per_reparto.items():
        serie = [sum(carico[(u["cod"], t)] for u in us) * random.uniform(0.995, 1.005) for t in slots]
        aggiungi(f"C-{r}", serie)
        tot_reparti = [a + b for a, b in zip(tot_reparti, serie)]
    pod = [v / (1 - s["quota"]) * random.uniform(0.98, 1.02) for v in tot_reparti]
    aggiungi(f"C-{cod}-POD", pod)
    for u in tutte:
        c = f"C-{u['cod']}"
        if c in cont_by_codice:
            fonte = carico_gas if u.get("gas") else carico
            aggiungi(c, [fonte[(u["cod"], t)] * random.uniform(0.995, 1.005) for t in slots])
    if s["gas"]:
        forni = [m for m in s["macchine"] if m["gas"]]
        riscaldamento = []
        for t in slots:
            ufficio = t.weekday() < 5 and 7 <= t.hour < 19
            riscaldamento.append((9 if ufficio else 3) * 0.25 * random.uniform(0.85, 1.15))
        pdr = [r + sum(carico_gas[(f['cod'], t)] for f in forni) for r, t in zip(riscaldamento, slots)]
        aggiungi(f"C-{cod}-PDR", pdr)

# quantita' richiesta degli ordini: pezzi prodotti piu' un piccolo margine
prodotti = {}
for (_m, _g, _t, st, num, pz) in lavorazioni:
    prodotti[(st, num)] = prodotti.get((st, num), 0) + pz
ordini = [(num, st, art, max(100, int(prodotti.get((st, num), 0) * random.uniform(0.97, 1.05) / 100) * 100), d)
          for (num, st, art, _q, d) in ordini]

# --------------------------------------------------------------------------
# Scrittura di sql/dati.sql
# --------------------------------------------------------------------------

COLS_CONT = ["codice", "data_installazione", "vettore", "tensione_v", "numero_fasi", "calibro",
             "coeff_correzione", "codice_fornitura", "padre", "misura_stabilimento", "misura_reparto",
             "misura_utenza"]

# i padri prima dei figli
def liv(c):
    p = cont_by_codice[c].get("padre")
    return 0 if p is None else 1 + liv(p)
contatori.sort(key=lambda c: liv(c["codice"]))

parti = [
    "-- Dati di esempio generati da scripts/genera_dati.py (seme 2026). Aziende e persone inventate.\n",
    "-- Esecuzione (dopo schema.sql):  psql \"$DATABASE_URL\" -f sql/dati.sql\n\n",
    "\\set ON_ERROR_STOP on\n",
    "BEGIN;\nSET search_path TO energia, public, extensions;\n",
    "TRUNCATE cliente, stabilimento, dipendente, reparto, linea, utenza, macchina_produttiva,\n"
    "  impianto_servizio, contatore, lettura, fornitore, contratto, prezzo_fascia, copertura, turno,\n"
    "  ordine_produzione, lavorazione, fermo_macchina RESTART IDENTITY CASCADE;\n\n",
    insert("cliente", CLIENTI),
    insert("stabilimento", [st[:7] for st in STABILIMENTI]),
    insert("dipendente", dipendenti),
    insert("reparto", reparti),
    insert("linea", linee),
    insert("utenza", utenze),
    insert("macchina_produttiva", macchine, ["utenza", "modello", "costruttore", "potenza_standby_kw", "linea"]),
    insert("impianto_servizio", impianti, ["utenza", "categoria", "reparto"]),
    insert("contatore", [tuple(c.get(k) for k in COLS_CONT) for c in contatori], COLS_CONT),
    insert("fornitore", FORNITORI),
    insert("contratto", contratti),
    insert("prezzo_fascia", prezzi),
    insert("copertura", coperture),
    insert("turno", [("M", "06:00", "14:00"), ("P", "14:00", "22:00"), ("N", "22:00", "06:00")]),
    insert("ordine_produzione", [(n, st, a, qt, d) for (n, st, a, qt, d) in ordini],
           ["numero", "stabilimento", "articolo", "quantita_richiesta", "data_emissione"]),
    # lavorazioni: l'ordine si trova dal suo numero dentro lo stabilimento
    "CREATE TEMP TABLE tmp_lavorazione (macchina VARCHAR, data DATE, turno CHAR(1), stabilimento VARCHAR,\n"
    "  numero VARCHAR, pezzi INT);\n",
    copy("tmp_lavorazione", ["macchina", "data", "turno", "stabilimento", "numero", "pezzi"], lavorazioni),
    "INSERT INTO lavorazione (macchina, data, turno, ordine, pezzi_prodotti)\n"
    "SELECT t.macchina, t.data, t.turno, o.id, t.pezzi\n"
    "FROM tmp_lavorazione t JOIN ordine_produzione o ON o.stabilimento = t.stabilimento AND o.numero = t.numero;\n\n",
    copy("fermo_macchina", ["macchina", "inizio", "fine", "causale", "registrato_da"],
         [(m, a.strftime("%Y-%m-%d %H:%M:%S"), b.strftime("%Y-%m-%d %H:%M:%S") if b else None, c, d)
          for (m, a, b, c, d) in fermi]),
    copy("lettura", ["contatore", "istante", "energia", "valida"], letture),
    "COMMIT;\n\n",
    "-- riepilogo\n"
    "SELECT 'clienti' AS tabella, count(*) FROM energia.cliente UNION ALL\n"
    "SELECT 'stabilimenti', count(*) FROM energia.stabilimento UNION ALL\n"
    "SELECT 'utenze', count(*) FROM energia.utenza UNION ALL\n"
    "SELECT 'contatori', count(*) FROM energia.contatore UNION ALL\n"
    "SELECT 'letture', count(*) FROM energia.lettura UNION ALL\n"
    "SELECT 'lavorazioni', count(*) FROM energia.lavorazione UNION ALL\n"
    "SELECT 'fermi', count(*) FROM energia.fermo_macchina;\n",
]
OUT.write_text("".join(parti), encoding="utf-8")
print(f"Scritto {OUT} - {len(letture)} letture, {len(lavorazioni)} lavorazioni, "
      f"{len(fermi)} fermi, {len(contatori)} contatori")
