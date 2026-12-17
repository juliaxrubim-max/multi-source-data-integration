# 6. Consolidação de dados realizados e projetados

## O problema

A tabela final precisa mostrar o histórico **realizado** e a **projeção futura** na mesma série, sem sobrepor os dois e com saldos coerentes entre eles.

## Passo 1: achar o último mês realizado

```sql
max_mes_realizado AS (
  SELECT LEAST(
           IFNULL(MAX(mes_referencia), DATE '2025-06-01'),
           DATE_TRUNC(DATA_REFERENCIA, MONTH) - INTERVAL 1 MONTH
         ) AS max_mes_real
  FROM faturamento
  WHERE creditos_faturados_k_wh IS NOT NULL AND creditos_faturados_k_wh <> 0
)
```

Dois limites, vale o menor: (a) o último mês **com faturamento real** e (b) o último mês **fechado**. Um mês só entra como realizado se tiver faturamento e já tiver terminado. Com `DATA_REFERENCIA = 15/08/2025`, o resultado é **jul/2025**.

## Passo 2: unir sem sobreposição

```sql
unificado_estrito AS (
  SELECT r.* FROM fonte_realizado r CROSS JOIN max_mes_realizado m WHERE r.mes_ref <= m.max_mes_real
  UNION ALL
  SELECT p.* FROM fonte_projetado p CROSS JOIN max_mes_realizado m WHERE p.mes_ref >  m.max_mes_real
)
```

Os dois filtros são complementares (`<=` e `>`), então um mês nunca aparece nos dois. `UNION ALL`, e não `UNION`, porque não há linhas repetidas a eliminar e `UNION` pagaria uma deduplicação desnecessária. O teste `test_sem_sobreposicao_entre_realizado_e_projetado` verifica.

## Passo 3: saldo projetado com funções de janela

O saldo de um mês projetado não vem da fonte. É o **último saldo realizado** mais o acumulado de (injeção − compensação) dos meses projetados:

```sql
MAX(CASE WHEN d.mes_ref = d.max_mes_real THEN d.saldo_eop_mwh END)
  OVER (PARTITION BY d.usina, d.disco, d.gerador) AS saldo_ultimo_realizado,
SUM(CASE WHEN d.tipo_dado = 'Projetado' THEN d.injecao_mwh - d.compensacao_mwh ELSE 0 END)
  OVER (PARTITION BY d.usina, d.disco, d.gerador ORDER BY d.mes_ref
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS acumulado_projetado
```

A primeira janela "espalha" o saldo de julho por todas as linhas da usina. A segunda faz um acumulado que só soma meses projetados (os realizados contribuem com zero).

Exemplo, usina U01 (valores fictícios, MWh):

| mês | tipo | injeção | compensação | saldo |
|---|---|---|---|---|
| jul/2025 | Realizado | 65,00 | 60,00 | **12,00** (da fonte) |
| ago/2025 | Projetado | 60,00 | 62,75 | 12,00 + (60 − 62,75) = **9,25** |
| set/2025 | Projetado | 70,00 | 40,00 | 9,25 + (70 − 40) = **39,25** |

O teste `test_saldo_projetado_acumula_a_partir_do_ultimo_realizado` cobre os dois valores.

## Detalhe: o tipo do dado na grade

Quando uma usina não tem linha em nenhuma das fontes (por exemplo, U02 em setembro), o tipo é decidido pelo calendário: `CASE WHEN mes_ref <= max_mes_real THEN 'Realizado' ELSE 'Projetado' END`. Assim a linha zerada da grade também sabe de que lado do corte está.
