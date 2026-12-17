"""Executa os SQL do projeto (escritos para BigQuery) no DuckDB, localmente.

Não substitui o BigQuery: traduz só as construções que diferem entre os dois dialetos,
para validar a LÓGICA das consultas sem um projeto na nuvem. Diferenças conhecidas:

* ``LEAST``/``GREATEST``: o BigQuery devolve NULL se algum argumento for NULL; o DuckDB ignora
  os NULL. Nos dados de teste não há NULL nesses pontos (o código original já protege com IFNULL).
* ``ASSERT`` não existe no DuckDB; as mesmas verificações estão em ``tests/``.
* Qualquer coisa fora desse subconjunto precisa ser testada no BigQuery.
"""
import re
from pathlib import Path

import duckdb


def parametros(sql: str) -> dict[str, str]:
    """Lê ``DECLARE NOME TIPO DEFAULT valor;``"""
    return {m.group(1): m.group(2) for m in re.finditer(r"DECLARE\s+(\w+)\s+\w+\s+DEFAULT\s+([^;]+);", sql)}


def traduz(sql: str) -> str:
    sql = re.sub(r"--[^\n]*", "", sql)  # comentários de linha
    sql = re.sub(r"DATE_TRUNC\((.+?),\s*MONTH\)", r"date_trunc('month', \1)", sql)
    params = parametros(sql)
    sql = re.sub(r"DECLARE\s+[^;]+;", "", sql)
    for nome, valor in params.items():
        sql = re.sub(rf"\b{nome}\b", f"({valor})", sql)
    sql = re.sub(r"\bEXCEPT\s*\(", "EXCLUDE (", sql)       # SELECT * EXCEPT (col)
    sql = sql.replace("UNION DISTINCT", "UNION")
    sql = sql.replace("FLOAT64", "DOUBLE")
    sql = re.sub(r"CURRENT_DATETIME\([^)]*\)", "now()", sql)
    sql = re.sub(r"(?im)^\s*ASSERT\b[^;]*;", "", sql)
    return sql


def abre_conexao() -> duckdb.DuckDBPyConnection:
    con = duckdb.connect()
    con.execute("CREATE MACRO safe_divide(a, b) AS a / NULLIF(b, 0)")
    return con


def executa(caminhos, con=None):
    """Roda os arquivos como um único script (como no BigQuery) e devolve a conexão e os resultados dos SELECT soltos."""
    con = con or abre_conexao()
    texto = "\n".join(Path(c).read_text(encoding="utf-8") for c in caminhos)
    sql = traduz(f"{texto}")
    resultados = []
    for stmt in [s.strip() for s in sql.split(";") if s.strip()]:
        cur = con.execute(stmt)
        if re.match(r"(?is)^(select|with)\b", stmt):
            resultados.append(cur.df())
    return con, resultados
