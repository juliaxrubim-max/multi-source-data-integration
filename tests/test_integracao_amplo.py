"""Testes sobre os dados ampliados (ACRESCENTADOS na versão demonstrativa)."""
import pandas as pd
from conftest import q


# --- normalização e deduplicação --------------------------------------------------------
def test_codigo_sujo_e_normalizado_e_casa_com_as_outras_fontes(amplo):
    # cadastro tem ' u01 ' e o faturamento tem 'U01': só casam depois de UPPER(TRIM(...))
    r = q(amplo, "SELECT injecao_mwh FROM detalhe WHERE usina='U01' AND mes_ref=DATE '2025-06-01'")
    assert r.injecao_mwh[0] == 60.0


def test_cadastro_duplicado_vira_uma_linha_e_vence_a_ativa(amplo):
    r = q(amplo, "SELECT DISTINCT nome_usina, status, capacidade_mw FROM detalhe WHERE usina='U01'")
    assert len(r) == 1
    assert (r.nome_usina[0], r.status[0], r.capacidade_mw[0]) == ("USINA A", "Ativa", 0.15)


def test_usina_sem_cadastro_entra_pela_projecao(amplo):
    r = q(amplo, "SELECT DISTINCT origem_cadastro, nome_usina, capacidade_mw FROM detalhe WHERE usina='U09'")
    assert list(r.iloc[0]) == ["Sem Cadastro (Apenas Projecao)", "U09", 0.0]


# --- JOINs --------------------------------------------------------------------------------
def test_full_outer_join_preserva_registro_que_existe_em_uma_fonte_so(amplo):
    # U03 em julho: só existe em 'operacao' (injeção), sem faturamento
    r = q(amplo, "SELECT injecao_mwh, compensacao_mwh, saldo_eop_mwh FROM detalhe WHERE usina='U03' AND mes_ref=DATE '2025-07-01'")
    assert list(r.iloc[0]) == [5.0, 0.0, 0.0]


def test_grade_temporal_preenche_zero_onde_nao_houve_movimento(amplo):
    # 4 usinas x 4 meses; U02 em setembro não tem alocação, mas a linha existe, zerada e como projetado
    n = q(amplo, "SELECT COUNT(*) n FROM detalhe").n[0]
    assert n == 16
    r = q(amplo, "SELECT tipo_dado, injecao_mwh, compensacao_mwh FROM detalhe WHERE usina='U02' AND mes_ref=DATE '2025-09-01'")
    assert list(r.iloc[0]) == ["Projetado", 0.0, 0.0]


def test_kwh_para_mwh(amplo):
    # fonte em kWh: 60000 kWh de injeção projetada -> 60 MWh
    assert q(amplo, "SELECT injecao_mwh FROM detalhe WHERE usina='U01' AND mes_ref=DATE '2025-08-01'").injecao_mwh[0] == 60.0


# --- ciclos --------------------------------------------------------------------------------
def test_ciclo_mais_recente_por_distribuidora(amplo):
    # D01 tem ciclos 1 e 2 em agosto; vale o 2 (injeção de U01 = 60, não os 50 do ciclo 1)
    assert q(amplo, "SELECT injecao_mwh FROM detalhe WHERE usina='U01' AND mes_ref=DATE '2025-08-01'").injecao_mwh[0] == 60.0
    # D02 só tem o ciclo 1 e mesmo assim aparece
    assert q(amplo, "SELECT injecao_mwh FROM detalhe WHERE usina='U03' AND mes_ref=DATE '2025-08-01'").injecao_mwh[0] == 20.0


def test_o_antes_ciclo_global_perde_uma_distribuidora(amplo):
    antes = q(amplo, "SELECT DISTINCT disco FROM antes_ciclo WHERE mes_de_referencia_alvo=DATE '2025-08-01'")
    assert list(antes.disco) == ["D01"]  # D02 desapareceu


# --- dupla contabilização e rateio -----------------------------------------------------------
def test_antes_superestima_e_depois_respeita_o_limite_do_cliente(amplo):
    antes = q(amplo, "SELECT SUM(compensado_kwh)/1000 t FROM antes_compensacao WHERE mes_ref=DATE '2025-08-01'").t[0]
    depois = q(amplo, "SELECT SUM(compensacao_mwh) t FROM detalhe WHERE mes_ref=DATE '2025-08-01'").t[0]
    assert antes == 186.0
    assert round(depois, 2) == 139.0


def test_cliente_com_saldo_e_duas_usinas(amplo):
    # C03: limite 50 MWh, saldo 30 MWh. Antes: 42 + 50 = 92 MWh. Depois: 50 MWh.
    antes = q(amplo, "SELECT SUM(compensado_kwh)/1000 t FROM antes_compensacao WHERE numero_cliente='C03'").t[0]
    assert antes == 92.0


def test_compensacao_reconcilia_com_calculo_independente_em_python(amplo):
    """Oráculo: recalcula por cliente em pandas, sem SQL, e compara o total por mês."""
    a = q(amplo, "SELECT * FROM alocacao")
    a["vig"] = a.groupby(["mes_de_referencia_alvo", a.disco.str.lower().str.strip()]).ciclo_alocacao.transform("max")
    a = a[a.ciclo_alocacao == a.vig]
    a["inj_linha"] = (a.porcentagem_de_alocacao_enviado_usina * a.injetado_projetado_mes_alvo_usina_kwh).clip(lower=0)

    def saldo(r):  # só o caso usado nos dados: mês -2 com injeção e sem consumo
        s2 = max(0, r.saldo_bop_projetado_mes_alvo_menos_2_mes_kwh + r.injetado_projetado_total_mes_alvo_menos_2_mes_kwh
                 - min(r.saldo_bop_projetado_mes_alvo_menos_2_mes_kwh + r.injetado_projetado_total_mes_alvo_menos_2_mes_kwh,
                       r.consumo_compensavel_projetado_mes_alvo_menos_2_mes_kwh))
        return max(0, s2 + r.injetado_projetado_total_mes_alvo_menos_1_mes_kwh
                   - min(s2 + r.injetado_projetado_total_mes_alvo_menos_1_mes_kwh, r.consumo_compensavel_projetado_mes_alvo_menos_1_mes_kwh))

    a["saldo"] = a.apply(saldo, axis=1)
    g = a.groupby(["mes_de_referencia_alvo", "disco", "numero_cliente"]).agg(
        cons=("consumo_compensavel_projetado_mes_alvo_kwh", "first"), saldo=("saldo", "first"), inj=("inj_linha", "sum")
    )
    g["comp"] = (g.saldo + g.inj).clip(upper=g.cons)
    esperado = g.groupby(level=0).comp.sum() / 1000
    obtido = q(amplo, "SELECT mes_ref, SUM(compensacao_mwh) t FROM detalhe WHERE tipo_dado='Projetado' GROUP BY 1").set_index("mes_ref").t
    for mes in esperado.index:
        assert abs(obtido[pd.Timestamp(mes)] - esperado[mes]) < 0.02  # arredondamento a 2 casas por usina


def test_rateio_proporcional_entre_usinas_do_cliente(amplo):
    r = q(amplo, "SELECT usina, compensacao_mwh FROM detalhe WHERE mes_ref=DATE '2025-08-01' AND usina IN ('U01','U02') ORDER BY usina")
    assert list(r.compensacao_mwh) == [62.75, 51.25]  # C03 (50 MWh) dividido 12/32 e 20/32


# --- realizado x projetado -------------------------------------------------------------------
def test_sem_sobreposicao_entre_realizado_e_projetado(amplo):
    r = q(amplo, "SELECT MAX(mes_ref) FILTER (WHERE tipo_dado='Realizado') r, MIN(mes_ref) FILTER (WHERE tipo_dado='Projetado') p FROM detalhe")
    assert r.r[0] < r.p[0]
    assert q(amplo, "SELECT COUNT(*) - COUNT(DISTINCT (usina, mes_ref)) d FROM detalhe").d[0] == 0


def test_saldo_projetado_acumula_a_partir_do_ultimo_realizado(amplo):
    # U01: saldo realizado de julho = 12; agosto: 12 + (60 - 62,75) = 9,25; setembro: 9,25 + (70 - 40) = 39,25
    r = q(amplo, "SELECT mes_ref::VARCHAR m, saldo_eop_mwh s FROM detalhe WHERE usina='U01' AND tipo_dado='Projetado' ORDER BY 1")
    assert list(r.s) == [9.25, 39.25]


# --- camadas analíticas -----------------------------------------------------------------------
def test_camadas_agregadas_reconciliam_com_a_base_detalhada(amplo):
    det = q(amplo, "SELECT mes_ref, SUM(compensacao_mwh) t FROM detalhe GROUP BY 1")
    ger = q(amplo, "SELECT mes_ref, SUM(compensacao_mwh) t FROM por_gerador GROUP BY 1")
    dis = q(amplo, "SELECT mes_ref, SUM(compensacao_mwh) t FROM por_distribuidora GROUP BY 1")
    m = det.merge(ger, on="mes_ref", suffixes=("_d", "_g")).merge(dis, on="mes_ref")
    assert ((m.t_d - m.t_g).abs() < 0.01).all() and ((m.t_d - m.t).abs() < 0.01).all()


def test_capacidade_so_conta_usinas_ativas_mas_movimento_de_inativa_continua(amplo):
    # U03 (rescindida) ainda injetou 25 MWh em junho: entra na injeção, não na capacidade
    r = q(amplo, "SELECT capacidade_total_mw cap, injecao_mwh inj FROM por_gerador WHERE mes_ref=DATE '2025-06-01' AND gerador='PARCEIRO A' AND disco='D02'").iloc[0]
    assert (r.cap, r.inj) == (0.0, 25.0)


# --- limitação documentada ---------------------------------------------------------------------
def test_usina_so_no_faturamento_fica_fora_do_detalhe(tmp_path):
    """Documenta uma limitação: sem cadastro e sem alocação, a usina não entra na dimensão."""
    from pathlib import Path
    from bq_para_duckdb import executa

    sql = Path(__file__).resolve().parents[1] / "sql"
    seed = (sql / "demo/dados_ficticios_ampliados.sql").read_text(encoding="utf-8")
    extra = tmp_path / "seed_extra.sql"
    extra.write_text(seed + "\nINSERT INTO faturamento VALUES ('U10', DATE '2025-06-01', 1000.0, 0.0);\n", encoding="utf-8")
    con, _ = executa([extra, sql / "01_pipeline.sql"])
    assert q(con, "SELECT COUNT(*) n FROM detalhe WHERE usina='U10'").n[0] == 0
