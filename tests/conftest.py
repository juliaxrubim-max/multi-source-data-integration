from pathlib import Path

import pytest

from bq_para_duckdb import executa

SQL = Path(__file__).resolve().parents[1] / "sql"


@pytest.fixture(scope="session")
def original():
    """Fixture mínima do SQL original (2 usinas, 1 cliente)."""
    con, _ = executa([SQL / "00_dados_ficticios.sql", SQL / "01_pipeline.sql"])
    return con


@pytest.fixture(scope="session")
def amplo():
    """Dados ampliados da demo + pipeline original + reconstruções do 'antes'."""
    con, _ = executa(
        [
            SQL / "demo/dados_ficticios_ampliados.sql",
            SQL / "01_pipeline.sql",
            SQL / "demo/antes_dupla_contagem.sql",
            SQL / "demo/antes_ciclo_global.sql",
        ]
    )
    return con


def q(con, sql):
    return con.execute(sql).df()
