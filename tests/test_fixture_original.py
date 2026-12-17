"""O SQL original, sem alteração de lógica, sobre a fixture mínima. Reproduz os ASSERTs de sql/02_validacoes_demo.sql."""
from conftest import q


def test_granularidade_usina_mes_unica(original):
    r = q(original, "SELECT COUNT(*) n, COUNT(DISTINCT (usina, mes_ref)) d FROM detalhe").iloc[0]
    assert r.n == r.d == 4


def test_rateio_reconcilia_com_o_cliente(original):
    # cliente C01: consumo 100 kWh, usinas entregam 60 + 40 -> compensa 100 kWh = 0,10 MWh, nem mais, nem menos
    total = q(original, "SELECT SUM(compensacao_mwh) t FROM detalhe WHERE tipo_dado='Projetado'").t[0]
    assert abs(total - 0.10) < 1e-6


def test_rateio_proporcional_a_energia_de_cada_usina(original):
    r = q(original, "SELECT usina, compensacao_mwh FROM detalhe WHERE tipo_dado='Projetado' ORDER BY usina")
    assert list(r.compensacao_mwh) == [0.06, 0.04]


def test_realizado_ate_o_ultimo_mes_fechado(original):
    r = q(original, "SELECT mes_ref::VARCHAR m, tipo_dado FROM detalhe GROUP BY ALL ORDER BY 1")
    assert list(zip(r.m, r.tipo_dado)) == [("2025-06-01", "Realizado"), ("2025-07-01", "Projetado")]
