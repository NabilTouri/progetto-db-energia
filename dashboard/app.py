"""
Dashboard del progetto di Basi di Dati: legge il database in sola lettura
e mostra i risultati delle query. Sotto ogni grafico c'e' la query che lo genera.

Avvio in locale:  streamlit run dashboard/app.py
Connessione: variabile DATABASE_URL oppure st.secrets["DATABASE_URL"].
"""

import os
from datetime import date
from decimal import Decimal

import pandas as pd
import psycopg
import streamlit as st

import queries as Q

st.set_page_config(page_title="Energia PMI", page_icon="⚡", layout="wide")


def url_database():
    try:
        return st.secrets["DATABASE_URL"]
    except Exception:
        return os.environ.get("DATABASE_URL")


@st.cache_data(ttl=600, show_spinner=False)
def esegui(sql, **parametri):
    # una connessione per query: i risultati restano in cache 10 minuti, e se il
    # database chiude le connessioni inattive (Supabase lo fa) non resta niente di rotto
    with psycopg.connect(url_database(), autocommit=True) as conn:
        conn.execute("SET search_path TO energia, public, extensions")
        conn.execute("SET default_transaction_read_only = on")
        with conn.cursor() as cur:
            cur.execute(sql, parametri)
            colonne = [d.name for d in cur.description]
            df = pd.DataFrame(cur.fetchall(), columns=colonne)
    # PostgreSQL restituisce NUMERIC come Decimal: per i grafici servono float
    for c in df.columns:
        if len(df) and isinstance(df[c].dropna().iloc[0] if df[c].notna().any() else None, Decimal):
            df[c] = df[c].astype(float)
    return df


def mostra_query(sql):
    with st.expander("Mostra query"):
        st.code(sql.strip(), language="sql")


if not url_database():
    st.error("Manca DATABASE_URL: impostala nei Secrets di Streamlit o come variabile d'ambiente.")
    st.stop()

# ---------------------------------------------------------------- barra laterale
stabilimenti = esegui(Q.STABILIMENTI)
st.sidebar.title("⚡ Energia PMI")
st.sidebar.caption("Progetto di Basi di Dati 2026/27 · dati di esempio, novembre 2026")
cliente = st.sidebar.selectbox("Cliente", stabilimenti["cliente"].unique())
del_cliente = stabilimenti[stabilimenti["cliente"] == cliente]
nome_stab = st.sidebar.selectbox("Stabilimento", del_cliente["nome"])
stab = del_cliente.loc[del_cliente["nome"] == nome_stab, "codice"].iloc[0]

# ---------------------------------------------------------------- intestazione
st.title(f"{cliente} · {nome_stab}")
kpi = esegui(Q.KPI, stab=stab).iloc[0]
c1, c2, c3, c4 = st.columns(4)
c1.metric("Energia elettrica (POD)", f"{kpi.kwh:,.0f} kWh".replace(",", "."))
c2.metric("Costo stimato", f"{kpi.euro:,.0f} €".replace(",", "."))
c3.metric("Consumo non monitorato", f"{kpi.pct_non_monitorata:.1f} %")
c4.metric("Fermi macchina", f"{int(kpi.fermi)} · {kpi.ore_fermo or 0:.0f} h")
mostra_query(Q.KPI)

tab1, tab2, tab3 = st.tabs(["Consumi", "Non monitorato", "Produzione e fermi"])

# ---------------------------------------------------------------- consumi
with tab1:
    sinistra, destra = st.columns(2)
    with sinistra:
        st.subheader("Consumo giornaliero del POD")
        g = esegui(Q.GIORNALIERO, stab=stab)
        st.bar_chart(g.set_index("giorno")["kwh"], y_label="kWh")
        st.caption("I giorni bassi sono i fine settimana: resta acceso solo quello che non si spegne mai.")
        mostra_query(Q.GIORNALIERO)
    with destra:
        st.subheader("Consumo per reparto")
        r = esegui(Q.REPARTI, stab=stab)
        st.bar_chart(r.set_index("reparto")["kwh"], horizontal=True, x_label="kWh")
        mostra_query(Q.REPARTI)

    st.subheader("Consumo e costo per turno")
    giorno = st.date_input("Giorno", date(2026, 11, 12), min_value=date(2026, 11, 1),
                           max_value=date(2026, 11, 29), format="DD/MM/YYYY")
    t = esegui(Q.TURNI, stab=stab, giorno=giorno)
    st.dataframe(t, hide_index=True, use_container_width=True,
                 column_config={"kwh": st.column_config.NumberColumn("kWh", format="%.1f"),
                                "euro": st.column_config.NumberColumn("Costo (€)", format="%.2f")})
    st.caption("Il costo usa il prezzo della fascia oraria (F1, F2, F3) del contratto attivo quel giorno.")
    mostra_query(Q.TURNI)

# ---------------------------------------------------------------- non monitorato
with tab2:
    st.subheader("Quota di consumo non monitorato, per stabilimento")
    st.caption("POD meno la somma dei contatori di reparto: energia che il cliente paga senza sapere dove va.")
    nm = esegui(Q.NON_MONITORATO)
    st.bar_chart(nm.set_index("stabilimento")["percentuale"], horizontal=True, x_label="% non monitorato")
    st.dataframe(nm, hide_index=True, use_container_width=True)
    mostra_query(Q.NON_MONITORATO)

    st.subheader(f"Utenze senza contatore proprio a {nome_stab}")
    st.caption("Le prime candidate per un nuovo sotto-contatore, dalla più potente.")
    st.dataframe(esegui(Q.SENZA_CONTATORE, stab=stab), hide_index=True, use_container_width=True)
    mostra_query(Q.SENZA_CONTATORE)

# ---------------------------------------------------------------- produzione
with tab3:
    st.subheader("Energia per pezzo prodotto")
    kp = esegui(Q.KWH_PEZZO, stab=stab)
    if kp.empty:
        st.info("Nessuna macchina con contatore proprio in questo stabilimento.")
    else:
        st.dataframe(kp, hide_index=True, use_container_width=True,
                     column_config={"kwh_per_pezzo": st.column_config.NumberColumn("kWh/pezzo", format="%.4f")})
        st.caption("Confronto tra macchine della stessa linea: a parità di articolo, chi consuma di più per pezzo?")
    mostra_query(Q.KWH_PEZZO)

    st.subheader("Energia consumata durante i fermi")
    f = esegui(Q.FERMI, stab=stab)
    if f.empty:
        st.info("Nessun fermo su macchine con contatore proprio.")
    else:
        st.bar_chart(f.set_index("causale")["kwh_durante_i_fermi"], horizontal=True, x_label="kWh")
        st.dataframe(f, hide_index=True, use_container_width=True)
    mostra_query(Q.FERMI)
