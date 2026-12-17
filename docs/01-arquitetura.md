# 1. Arquitetura de integração

![Arquitetura de integração](imagens/arquitetura-integracao.png)

O problema não é desenhar um painel. É **colocar quatro fontes com granularidades diferentes em uma única tabela confiável** e disponibilizá-la em três níveis de agregação.

## As fontes e seus grãos

| Fonte | Grão | Observação |
|---|---|---|
| Cadastro de usinas | 1 linha por usina | pode ter duplicatas; códigos com espaço e caixa diferentes |
| Faturamento | usina x mês | créditos faturados e saldo final do mês |
| Operação | usina x mês | energia efetivamente injetada |
| Alocação de energia | cliente x usina x mês x ciclo | projeção; vários ciclos por mês; o cliente aparece uma vez por usina |

A alocação é a mais delicada: ela está em um grão **mais fino** que o da tabela final. Tudo que é do cliente (saldo, limite de consumo) se repete em cada linha de usina daquele cliente.

## O fluxo, em ordem

| # | Etapa | Técnica | Documento |
|---|---|---|---|
| 1 | Dimensão de usinas (normaliza, deduplica, completa) | `UPPER/TRIM/COALESCE`, `QUALIFY ROW_NUMBER`, `UNION DISTINCT` | [03](03-granularidade-e-joins.md) |
| 2 | Realizado: agrega e integra faturamento e operação | `GROUP BY`, `FULL OUTER JOIN` | [03](03-granularidade-e-joins.md) |
| 3 | Projetado: escolhe o ciclo vigente | `MAX() OVER (PARTITION BY ...)` | [04](04-ciclos-e-janelas.md) |
| 4 | Projetado: calcula por cliente e rateia por usina | `GROUP BY`, `SAFE_DIVIDE`, `IS NOT DISTINCT FROM` | [05](05-dupla-contabilizacao.md) |
| 5 | Une realizado e projetado numa grade completa | `CROSS JOIN`, `UNION ALL`, `SUM() OVER` | [06](06-realizado-e-projetado.md) |
| 6 | Materializa as camadas | `GROUP BY` + regras de negócio | [07](07-camadas-analiticas.md) |

## Por que três tabelas, e não uma

A base detalhada (usina x mês) é a fonte única de verdade. As duas agregadas (gerador x distribuidora x categoria x mês e distribuidora x categoria x mês) existem para que quem consome não precise reaplicar as regras de transformação, e para que os totais não divirjam entre níveis. O teste `test_camadas_agregadas_reconciliam_com_a_base_detalhada` verifica essa igualdade.

## Onde está o código

| Arquivo | Conteúdo |
|---|---|
| [`sql/01_pipeline.sql`](../sql/01_pipeline.sql) | o pipeline completo (tabelas `detalhe`, `por_gerador`, `por_distribuidora`) |
| [`sql/00_dados_ficticios.sql`](../sql/00_dados_ficticios.sql) | fixture mínima, 100% fictícia |
| [`sql/demo/`](../sql/demo) | acrescentado na demo: dados ampliados e reconstruções do "antes" |
