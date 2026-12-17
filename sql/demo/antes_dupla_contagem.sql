-- ACRESCENTADO NA VERSÃO DEMONSTRATIVA: reconstrução do "antes".
-- Calcula a compensação na granularidade cliente x usina, sem consolidar o cliente.
-- O saldo anterior e o limite de consumo do cliente são aplicados uma vez para CADA usina dele.
-- Não é uma consulta do projeto profissional: serve para mostrar o erro que a lógica original evita.
CREATE TEMP TABLE antes_compensacao AS
WITH ciclos AS (
  SELECT *, MAX(ciclo_alocacao) OVER (PARTITION BY mes_de_referencia_alvo, LOWER(TRIM(disco))) AS ciclo_mais_recente
  FROM alocacao
  WHERE mes_de_referencia_alvo >= DATA_INICIO
),
vigente AS (
  SELECT * EXCEPT (ciclo_mais_recente) FROM ciclos WHERE ciclo_alocacao = ciclo_mais_recente
),
com_saldo AS (
  SELECT
    *,
    IFNULL(
      GREATEST(0, GREATEST(0, GREATEST(0,
        saldo_bop_projetado_mes_alvo_menos_2_mes_kwh + injetado_projetado_total_mes_alvo_menos_2_mes_kwh -
        LEAST(saldo_bop_projetado_mes_alvo_menos_2_mes_kwh + injetado_projetado_total_mes_alvo_menos_2_mes_kwh, consumo_compensavel_projetado_mes_alvo_menos_2_mes_kwh)
      ) + injetado_projetado_total_mes_alvo_menos_1_mes_kwh -
      LEAST(
        GREATEST(0, saldo_bop_projetado_mes_alvo_menos_2_mes_kwh + injetado_projetado_total_mes_alvo_menos_2_mes_kwh - LEAST(saldo_bop_projetado_mes_alvo_menos_2_mes_kwh + injetado_projetado_total_mes_alvo_menos_2_mes_kwh, consumo_compensavel_projetado_mes_alvo_menos_2_mes_kwh)) + injetado_projetado_total_mes_alvo_menos_1_mes_kwh,
        consumo_compensavel_projetado_mes_alvo_menos_1_mes_kwh
      ))), 0) AS saldo_bop_ma_kwh
  FROM vigente
)
SELECT
  mes_de_referencia_alvo AS mes_ref,
  UPPER(TRIM(usina)) AS usina,
  numero_cliente,
  -- ERRO: o saldo e o limite do cliente entram inteiros em cada linha de usina
  LEAST(saldo_bop_ma_kwh + GREATEST(0, porcentagem_de_alocacao_enviado_usina * injetado_projetado_mes_alvo_usina_kwh),
        consumo_compensavel_projetado_mes_alvo_kwh) AS compensado_kwh
FROM com_saldo;
