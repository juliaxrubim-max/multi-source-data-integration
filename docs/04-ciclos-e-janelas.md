# 4. Seleção de ciclos com funções de janela

## O problema

A alocação de energia é recalculada em **ciclos**. Para um mesmo mês, pode haver vários ciclos, e **as distribuidoras não rodam o mesmo ciclo ao mesmo tempo**. Pegar "o último ciclo da base" é simples e errado: distribuidoras que ainda estão em um ciclo anterior ficam sem dados, e as que já avançaram misturam versões.

## A solução

```sql
mestra_ciclos AS (
  SELECT *,
    MAX(ciclo_alocacao) OVER (
      PARTITION BY mes_de_referencia_alvo, LOWER(TRIM(disco))
    ) AS ciclo_mais_recente
  FROM alocacao
  WHERE mes_de_referencia_alvo >= DATA_INICIO
),
mestra_ultimo_ciclo AS (
  SELECT * EXCEPT (ciclo_mais_recente)
  FROM mestra_ciclos
  WHERE ciclo_alocacao = ciclo_mais_recente
)
```

A janela calcula o maior ciclo **por mês alvo e por distribuidora**, mantendo todas as linhas. O filtro seguinte fica só com as linhas do ciclo vigente.

## Exemplo (dados fictícios, agosto/2025)

Entrada, linhas de alocação:

| mês alvo | distribuidora | ciclo | cliente | usina |
|---|---|---|---|---|
| ago/2025 | D01 | 1 | C01 | U01 |
| ago/2025 | D01 | 2 | C01 | U01 |
| ago/2025 | D01 | 2 | C01 | U02 |
| ago/2025 | D01 | 2 | C02 | U01 |
| ago/2025 | D01 | 2 | C03 | U01, U02 |
| ago/2025 | D02 | 1 | C04 | U03, U09 |

Resultado: D01 usa o **ciclo 2** (5 linhas); D02 usa o **ciclo 1**, que para ela é o mais recente.

### O "antes": ciclo global

[`sql/demo/antes_ciclo_global.sql`](../sql/demo/antes_ciclo_global.sql) reconstrói a alternativa ingênua, `PARTITION BY mes_de_referencia_alvo` (sem distribuidora):

| mês alvo | distribuidoras que sobram |
|---|---|
| ago/2025 | **só D01** (D02 desapareceu) |

O teste `test_o_antes_ciclo_global_perde_uma_distribuidora` mostra o efeito. No pipeline correto, a energia de U03 e U09 (30 MWh de injeção projetada) continua presente.

## Por que janela, e não outras opções

| Alternativa | Problema |
|---|---|
| `MAX(ciclo)` global em subconsulta | ignora a distribuidora |
| `GROUP BY` + `JOIN` de volta | funciona, mas exige uma segunda leitura e uma chave de junção |
| `ROW_NUMBER() ... = 1` | escolhe uma linha, não o conjunto de linhas do ciclo vigente |

`MAX() OVER` mantém as linhas originais, filtra por igualdade e não precisa de `JOIN` adicional.

## Detalhe de normalização

`LOWER(TRIM(disco))` na partição evita que `'D01'` e `'d01 '` virem dois grupos, cada um com seu "último ciclo".
