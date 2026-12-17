# 5. Dupla contabilização, rateio proporcional e reconciliação

![Antes e depois da correção](imagens/antes-depois-dupla-contabilizacao.png)

## O problema

Um cliente pode receber energia de **várias usinas**. A tabela de alocação tem uma linha por cliente **e** usina, mas o **saldo disponível** e o **limite de consumo** pertencem ao cliente. Se a compensação é calculada linha a linha, esses dois valores são aplicados uma vez por usina.

## O "antes" (reconstrução demonstrativa)

> Esta consulta **não faz parte do projeto profissional**. Foi escrita depois, em [`sql/demo/antes_dupla_contagem.sql`](../sql/demo/antes_dupla_contagem.sql), para mostrar o erro que a lógica original evita.

```sql
LEAST(saldo_bop_ma_kwh + (alocacao_pct * injecao_usina), consumo_compensavel) AS compensado_kwh
-- aplicado em cada linha cliente x usina
```

Cliente fictício **C03**: limite 50 MWh, saldo anterior 30 MWh, recebe 12 MWh da usina A e 20 MWh da usina B.

| Linha | Cálculo | Resultado |
|---|---|---|
| C03 x Usina A | min(30 + 12, 50) | 42 MWh |
| C03 x Usina B | min(30 + 20, 50) | 50 MWh |
| **Total** | | **92 MWh** (o limite do cliente é 50) |

## A solução em cinco etapas

Tal como está em [`sql/01_pipeline.sql`](../sql/01_pipeline.sql):

| # | Etapa | CTE |
|---|---|---|
| 1 | Consolidar no grão do cliente (mês, distribuidora, instalação, cliente) | `mestra_uc` |
| 2 | Calcular a energia disponível e o limite do cliente | `mestra_uc` |
| 3 | Determinar o total compensado do cliente | `compensacao_uc` |
| 4 | Distribuir proporcionalmente entre as usinas | `compensacao_usina` |
| 5 | Consolidar de novo em usina x mês | `fonte_projetado` |

### Etapas 1 a 3: o cliente é calculado uma vez

```sql
mestra_uc AS (
  SELECT mes_de_referencia_alvo, UPPER(TRIM(disco)) AS disco_uc, numero_instalacao, numero_cliente,
    ANY_VALUE(consumo_compensavel_projetado_mes_alvo_kwh) AS consumo_compensavel_kwh,
    ANY_VALUE(IFNULL( /* saldo anterior, em duas janelas mensais */ ..., 0)) AS saldo_bop_ma_kwh,
    SUM(GREATEST(0, porcentagem_de_alocacao_enviado_usina * injetado_projetado_mes_alvo_usina_kwh)) AS injetado_uc_kwh,
    COUNT(*) AS qtd_usinas_uc
  FROM mestra_ultimo_ciclo
  GROUP BY 1, 2, 3, 4
),
compensacao_uc AS (
  SELECT *, LEAST(saldo_bop_ma_kwh + injetado_uc_kwh, consumo_compensavel_kwh) AS compensado_uc_kwh
  FROM mestra_uc
)
```

**Por que `ANY_VALUE`.** Consumo e saldo são atributos do cliente e **iguais em todas as suas linhas**. `ANY_VALUE` colapsa sem somar. Usar `SUM` aqui reintroduziria o erro. Já a injeção é somada (`SUM`), porque é a contribuição de cada usina.

Saída (`compensacao_uc`), valores fictícios em kWh:

| cliente | consumo (limite) | saldo anterior | injeção recebida | **compensado** |
|---|---|---|---|---|
| C01 | 100.000 | 0 | 44.000 | 44.000 |
| C02 | 20.000 | 0 | 24.000 | 20.000 |
| C03 | 50.000 | 30.000 | 32.000 | **50.000** |
| C04 | 25.000 | 0 | 30.000 | 25.000 |

### Etapa 4: rateio proporcional

```sql
compensacao_usina AS (
  SELECT m.mes_de_referencia_alvo, UPPER(TRIM(m.usina)) AS usina,
    c.compensado_uc_kwh * IFNULL(
      SAFE_DIVIDE(GREATEST(0, m.porcentagem_de_alocacao_enviado_usina * m.injetado_projetado_mes_alvo_usina_kwh), c.injetado_uc_kwh),
      1 / c.qtd_usinas_uc) AS compensado_kwh
  FROM mestra_ultimo_ciclo m
  JOIN compensacao_uc c
    ON c.mes_de_referencia_alvo = m.mes_de_referencia_alvo
   AND c.disco_uc = UPPER(TRIM(m.disco))
   AND c.numero_instalacao IS NOT DISTINCT FROM m.numero_instalacao
   AND c.numero_cliente    IS NOT DISTINCT FROM m.numero_cliente
)
```

Três decisões:

| Decisão | Motivo |
|---|---|
| Peso = energia da usina para o cliente / energia total recebida | a usina que mais entrega responde por mais da compensação |
| `SAFE_DIVIDE` + `IFNULL(..., 1/qtd_usinas)` | evita divisão por zero; se o cliente não recebeu nada, divide em partes iguais |
| `IS NOT DISTINCT FROM` na chave | com `=`, `NULL = NULL` não é verdadeiro e a linha com identificador nulo sumiria do rateio |

Saída (`compensacao_usina`, ago/2025), em kWh:

| usina | cliente | compensado |
|---|---|---|
| U01 | C01 | 24.000 |
| U01 | C02 | 20.000 |
| U01 | C03 | **18.750** (50.000 x 12/32) |
| U02 | C01 | 20.000 |
| U02 | C03 | **31.250** (50.000 x 20/32) |
| U03 | C04 | 16.667 |
| U09 | C04 | 8.333 |

## Reconciliação dos valores

Três verificações, todas automatizadas:

| Verificação | Teste |
|---|---|
| O rateio de cada cliente soma o que o cliente compensou (C03: 18,75 + 31,25 = 50) | `test_rateio_proporcional_entre_usinas_do_cliente` |
| O total mensal bate com um recálculo independente em Python (pandas, sem SQL) | `test_compensacao_reconcilia_com_calculo_independente_em_python` |
| O "antes" excede e o "depois" respeita o limite | `test_antes_superestima_e_depois_respeita_o_limite_do_cliente` |

No conjunto fictício de agosto/2025: **antes, 186 MWh; depois, 139 MWh** (47 MWh que não existiam).

## Como interpretar `preenchimento_pct` acima de 100%

Em U02 (ago/2025), a compensação é 51,25 MWh e a injeção, 40 MWh (**128%**). Não é erro: o cliente C03 consome também o **saldo acumulado** de meses anteriores, então a compensação do mês pode superar a injeção do mês.
