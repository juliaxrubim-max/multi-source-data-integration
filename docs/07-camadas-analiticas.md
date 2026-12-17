# 7. Camadas analíticas reutilizáveis

A transformação termina em **três tabelas** (no projeto real, materializadas; aqui, tabelas temporárias):

| Tabela | Grão | Para quê |
|---|---|---|
| `detalhe` | usina x mês | fonte única de verdade; qualquer indicador pode ser derivado |
| `por_gerador` | gerador x distribuidora x categoria x mês | acompanhamento por contraparte |
| `por_distribuidora` | distribuidora x categoria x mês | visão regional |

A separação evita recalcular a lógica de transformação a cada consulta e garante que os totais **batam entre os níveis**.

## Regras de negócio nas agregações

Capacidade e geração contratada só contam usinas **ativas**. Já a movimentação de energia (injeção e compensação) **continua** contando para uma usina inativa que ainda tenha movimento. Isso é codificado em três indicadores:

```sql
CASE WHEN LOWER(TRIM(status)) = 'ativa' THEN 1 ELSE 0 END                                  AS eh_ativa,
CASE WHEN LOWER(TRIM(status)) = 'ativa' THEN 1 WHEN injecao_mwh > 0 THEN 1 ELSE 0 END      AS deve_incluir_injecao,
CASE WHEN LOWER(TRIM(status)) = 'ativa' THEN 1 WHEN compensacao_mwh > 0 THEN 1 ELSE 0 END  AS deve_incluir_compensacao
```

Exemplo (fictício, jun/2025, distribuidora D02, gerador PARCEIRO A): a usina U03 está **rescindida**, mas injetou 25 MWh.

| Indicador | Valor | Por quê |
|---|---|---|
| Capacidade | 0,00 MW | usina inativa |
| Injeção | 25,00 MWh | ainda houve movimento |
| Usinas ativas | 0 | |
| Usinas totais | 1 | entra por ter movimento |

O teste `test_capacidade_so_conta_usinas_ativas_mas_movimento_de_inativa_continua` verifica esse comportamento.

## Taxa de preenchimento

`SAFE_DIVIDE(SUM(compensacao), SUM(injecao))`: a razão é calculada **depois** de somar, e não como média das razões de cada usina. Isso pondera cada usina pelo seu volume (a mesma preocupação com média simples versus ponderada que apareceu na reconciliação com a planilha).

## Conciliação entre as camadas

`test_camadas_agregadas_reconciliam_com_a_base_detalhada` soma a compensação mensal nas três tabelas e exige o mesmo valor (tolerância de 0,01 MWh, por causa do arredondamento a duas casas).
