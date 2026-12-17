# 3. Granularidade, normalização, deduplicação e JOINs

Tudo abaixo roda em [`sql/01_pipeline.sql`](../sql/01_pipeline.sql). As tabelas de exemplo são **fictícias** e foram geradas pelo próprio pipeline sobre [`sql/demo/dados_ficticios_ampliados.sql`](../sql/demo/dados_ficticios_ampliados.sql).

## 3.1 Normalização e deduplicação do cadastro

**Problema.** O mesmo código chega como `' u01 '` no cadastro e `'U01'` no faturamento, e o cadastro tem uma segunda linha para a mesma usina. Sem tratar, o JOIN não casa ou duplica a usina.

```sql
SELECT UPPER(TRIM(codigo_usina)) AS usina, COALESCE(UPPER(TRIM(project)), UPPER(TRIM(codigo_usina))) AS nome_usina, ...
FROM cadastro
WHERE codigo_usina IS NOT NULL
QUALIFY ROW_NUMBER() OVER (
  PARTITION BY UPPER(TRIM(codigo_usina))
  ORDER BY status_contratacao
) = 1
```

| Entrada (cadastro) | |
|---|---|
| `' u01 '` · Usina A · Ativa | |
| `'U01'` · Usina A (antigo) · Suspensa | duplicada |

| Saída (`dim_usinas`) | nome_usina | status |
|---|---|---|
| U01 | USINA A | Ativa |

**Por que `QUALIFY`.** Evita uma subconsulta só para filtrar `ROW_NUMBER() = 1`. A normalização entra na **partição**, para que `' u01 '` e `'U01'` sejam o mesmo grupo.

**Ponto de atenção.** `ORDER BY status_contratacao` desempata por ordem alfabética do texto. Funciona no exemplo (`'Ativa'` antes de `'Suspensa'`), mas é uma regra frágil: se os rótulos mudarem, a escolha muda. Uma evolução natural seria desempatar por data de atualização do cadastro.

## 3.2 Usinas sem cadastro: `UNION DISTINCT` e o cuidado com `NOT IN`

**Problema.** A projeção pode trazer usinas que ainda não estão no cadastro. Se ficarem de fora, a projeção perde energia.

```sql
... FROM cadastro ...
UNION DISTINCT
SELECT UPPER(TRIM(m.usina)), ..., 'Sem Cadastro (Apenas Projecao)' AS origem_cadastro, ...
FROM alocacao m
WHERE UPPER(TRIM(m.usina)) NOT IN (
  SELECT UPPER(TRIM(codigo_usina)) FROM cadastro WHERE codigo_usina IS NOT NULL
)
```

**Por que o `IS NOT NULL` na subconsulta.** Se `NOT IN` receber um único `NULL` na lista, o resultado de toda comparação vira desconhecido e **nenhuma linha passa**. O filtro dentro da subconsulta protege contra isso.

| dim_usinas | disco | gerador | origem_cadastro |
|---|---|---|---|
| U01 | D01 | PARCEIRO A | Cadastrada |
| U02 | D01 | PARCEIRO B | Cadastrada |
| U03 | D02 | PARCEIRO A | Cadastrada (rescindida) |
| U09 | D02 | PARCEIRO C | Sem Cadastro (Apenas Projecao) |

## 3.3 Integração das fontes realizadas: `FULL OUTER JOIN`

**Problema.** Faturamento e operação são fontes diferentes, e uma usina pode ter registro em uma só num mês. Um `INNER JOIN` descartaria a linha; um `LEFT JOIN` depende de qual lado se escolhe como base.

```sql
SELECT COALESCE(nj.mes_ref, ct.mes_ref) AS mes_ref, COALESCE(nj.usina, ct.usina) AS usina,
       ROUND(IFNULL(ct.creditos_injetados_k_wh, 0) / 1000.0, 2) AS injecao_mwh,   -- kWh -> MWh
       ROUND(IFNULL(nj.creditos_compensados_k_wh, 0) / 1000.0, 2) AS compensacao_mwh
FROM faturamento_mes nj
FULL OUTER JOIN operacao_mes ct ON nj.usina = ct.usina AND nj.mes_ref = ct.mes_ref
```

| Entrada | usina | mês | faturamento (kWh) | operação (kWh) |
|---|---|---|---|---|
| | U03 | jul/2025 | (não existe) | 5.000 |
| | U02 | jul/2025 | 30.000 | 35.000 |

| Saída (`fonte_realizado`) | usina | mês | injeção (MWh) | compensação (MWh) |
|---|---|---|---|---|
| | U03 | jul/2025 | 5,0 | 0,0 |
| | U02 | jul/2025 | 35,0 | 30,0 |

**Por que `COALESCE` nas chaves.** Em um `FULL OUTER JOIN`, a chave vem de um lado ou do outro. Sem `COALESCE`, a linha que só existe na operação sairia com `usina` nula. O `IFNULL(..., 0)` define que "sem registro" significa zero.

**Conversão de unidade.** As fontes vêm em kWh. Dividir por 1.000 no ponto de integração dá uma unidade comum (MWh) a tudo que vem depois.

## 3.4 Série completa: `CROSS JOIN`

**Problema.** Uma usina sem movimento em um mês simplesmente não tem linha. Para séries temporais e somas por mês, a ausência vira buraco.

```sql
meses_grade AS (SELECT DISTINCT mes_referencia AS mes_ref FROM faturamento WHERE mes_referencia >= DATA_INICIO
                UNION DISTINCT
                SELECT DISTINCT mes_de_referencia_alvo FROM alocacao WHERE mes_de_referencia_alvo >= DATA_INICIO),
usinas_mes_base AS (SELECT m.mes_ref, u.* FROM meses_grade m CROSS JOIN dim_usinas u)
```

4 meses x 4 usinas = **16 linhas**, exatamente uma por (usina, mês). A base detalhada é então montada com `LEFT JOIN` a partir dessa grade, e os valores ausentes viram zero. O teste `test_grade_temporal_preenche_zero_onde_nao_houve_movimento` cobre esse caso (U02 em setembro).

## 3.5 Resumo das escolhas de JOIN

| Situação | JOIN | Motivo |
|---|---|---|
| Integrar duas fontes que podem ter registros isolados | `FULL OUTER` | não perder nenhum lado |
| Garantir uma linha por usina e mês | `CROSS JOIN` das dimensões | grade completa, depois `LEFT JOIN` |
| Excluir usinas que já existem no cadastro | `NOT IN` com guarda de nulo | simples e seguro com a guarda |
| Ligar compensação do cliente às linhas de usina | `JOIN` com `IS NOT DISTINCT FROM` | trata chaves nulas como iguais ([doc 05](05-dupla-contabilizacao.md)) |

## Limitação conhecida

A base detalhada parte da grade `meses x dim_usinas`. Uma usina que aparece **só** no faturamento ou na operação, sem estar no cadastro nem na alocação, **não entra na dimensão** e, portanto, não aparece no detalhe. Para os dados da área isso era coerente com o processo; num ambiente diferente, valeria incluir uma verificação que liste essas usinas.
