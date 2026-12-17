-- Pipeline de transformação (BigQuery Standard SQL). Tabelas de entrada: cadastro, faturamento, operacao, alocacao.
-- Parâmetros esperados: DATA_INICIO e DATA_REFERENCIA.

CREATE TEMP TABLE detalhe AS

WITH
max_mes_realizado AS (
  SELECT
    LEAST(
      IFNULL(MAX(mes_referencia), DATE '2025-06-01'),
      DATE_TRUNC(DATA_REFERENCIA, MONTH) - INTERVAL 1 MONTH
    ) AS max_mes_real
  FROM faturamento
  WHERE creditos_faturados_k_wh IS NOT NULL AND creditos_faturados_k_wh <> 0
),

dim_usinas AS (
  -- 1. Usinas presentes no cadastro
  SELECT
    UPPER(TRIM(codigo_usina)) AS usina,
    COALESCE(UPPER(TRIM(project)), UPPER(TRIM(codigo_usina))) AS nome_usina,
    UPPER(TRIM(dis_co)) AS disco,
    UPPER(TRIM(owner)) AS gerador,
    energia_gerada_m_wh_permes AS geracao_mwh,
    potencia_instalada_mw AS capacidade_mw,
    status_contratacao AS status,
    'Cadastrada' AS origem_cadastro,
    CASE
      WHEN UPPER(TRIM(owner)) LIKE 'PARCEIRO B%' THEN 'Categoria B'
      ELSE 'Categoria A'
    END AS categoria
  FROM cadastro
  WHERE codigo_usina IS NOT NULL
  -- [PROTEÇÃO] Evita duplicar uma usina se ela for cadastrada duas vezes
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY UPPER(TRIM(codigo_usina))
    ORDER BY status_contratacao
  ) = 1

  UNION DISTINCT

  -- 2. Usinas sem cadastro (apenas projeção)
  SELECT
    UPPER(TRIM(m.usina)) AS usina,
    UPPER(TRIM(m.usina)) AS nome_usina,
    UPPER(TRIM(m.disco)) AS disco,
    UPPER(TRIM(m.gerador)) AS gerador,
    0.0 AS geracao_mwh,
    0.0 AS capacidade_mw,
    'Ativa' AS status,
    'Sem Cadastro (Apenas Projecao)' AS origem_cadastro,
    -- [CORREÇÃO] Mesma regra de categoria do bloco 1
    CASE
      WHEN UPPER(TRIM(m.gerador)) LIKE 'PARCEIRO B%' THEN 'Categoria B'
      ELSE 'Categoria A'
    END AS categoria
  FROM alocacao m
  WHERE UPPER(TRIM(m.usina)) NOT IN (
    SELECT UPPER(TRIM(codigo_usina))
    FROM cadastro
    WHERE codigo_usina IS NOT NULL
  )
),

meses_grade AS (
  SELECT DISTINCT mes_referencia AS mes_ref
  FROM faturamento
  WHERE mes_referencia >= DATA_INICIO
  UNION DISTINCT
  SELECT DISTINCT mes_de_referencia_alvo AS mes_ref
  FROM alocacao
  WHERE mes_de_referencia_alvo >= DATA_INICIO
),

usinas_mes_base AS (
  SELECT
    m.mes_ref,
    u.usina,
    u.disco,
    u.gerador,
    u.categoria,
    u.nome_usina,
    u.status,
    u.origem_cadastro,
    u.capacidade_mw,
    u.geracao_mwh
  FROM meses_grade m
  CROSS JOIN dim_usinas u
),

faturamento_mes AS (
  SELECT
    UPPER(TRIM(usina)) AS usina,
    mes_referencia AS mes_ref,
    SUM(creditos_faturados_k_wh) AS creditos_compensados_k_wh,
    SUM(saldo_eop_k_wh) AS saldo_eop_k_wh
  FROM faturamento
  WHERE mes_referencia >= DATA_INICIO
  GROUP BY UPPER(TRIM(usina)), mes_referencia
),

operacao_mes AS (
  SELECT
    UPPER(TRIM(usina)) AS usina,
    mes_referencia AS mes_ref,
    SUM(creditos_injetados_k_wh) AS creditos_injetados_k_wh
  FROM operacao
  WHERE mes_referencia >= DATA_INICIO
  GROUP BY UPPER(TRIM(usina)), mes_referencia
),

-- [CORREÇÃO 1] Injeção realizada sem média de 3 meses: sem valor = 0
fonte_realizado AS (
  SELECT
    COALESCE(nj.mes_ref, ct.mes_ref) AS mes_ref,
    COALESCE(nj.usina, ct.usina) AS usina,
    'Realizado' AS tipo_dado,
    ROUND(IFNULL(ct.creditos_injetados_k_wh, 0) / 1000.0, 2) AS injecao_mwh,
    ROUND(IFNULL(nj.creditos_compensados_k_wh, 0) / 1000.0, 2) AS compensacao_mwh,
    ROUND(IFNULL(nj.saldo_eop_k_wh, 0) / 1000.0, 2) AS saldo_eop_mwh
  FROM faturamento_mes nj
  FULL OUTER JOIN operacao_mes ct
    ON nj.usina = ct.usina AND nj.mes_ref = ct.mes_ref
),

-- [CORREÇÃO 7 - AJUSTADA] Ciclo mais recente de cada mês alvo, POR DISCO
-- (os ciclos não rodam no mesmo mês para todas as distribuidoras)
mestra_ciclos AS (
  SELECT
    *,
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
),

-- [CORREÇÃO 8] Compensação calculada por CLIENTE (UC), igual ao relatório de alocação,
-- e depois rateada entre as usinas do cliente. Antes, o saldo e o limite de consumo
-- do cliente eram contados uma vez para CADA usina em que ele aparece.
mestra_uc AS (
  SELECT
    mes_de_referencia_alvo,
    UPPER(TRIM(disco)) AS disco_uc,
    numero_instalacao,
    numero_cliente,
    ANY_VALUE(consumo_compensavel_projetado_mes_alvo_kwh) AS consumo_compensavel_kwh,
    ANY_VALUE(IFNULL(
      GREATEST(0, GREATEST(0, GREATEST(0,
        saldo_bop_projetado_mes_alvo_menos_2_mes_kwh +
        injetado_projetado_total_mes_alvo_menos_2_mes_kwh -
        LEAST(saldo_bop_projetado_mes_alvo_menos_2_mes_kwh + injetado_projetado_total_mes_alvo_menos_2_mes_kwh, consumo_compensavel_projetado_mes_alvo_menos_2_mes_kwh)
      ) +
      injetado_projetado_total_mes_alvo_menos_1_mes_kwh -
      LEAST(
        GREATEST(0, saldo_bop_projetado_mes_alvo_menos_2_mes_kwh + injetado_projetado_total_mes_alvo_menos_2_mes_kwh - LEAST(saldo_bop_projetado_mes_alvo_menos_2_mes_kwh + injetado_projetado_total_mes_alvo_menos_2_mes_kwh, consumo_compensavel_projetado_mes_alvo_menos_2_mes_kwh)) + injetado_projetado_total_mes_alvo_menos_1_mes_kwh,
        consumo_compensavel_projetado_mes_alvo_menos_1_mes_kwh
      ))), 0)) AS saldo_bop_ma_kwh,
    SUM(GREATEST(0, porcentagem_de_alocacao_enviado_usina * injetado_projetado_mes_alvo_usina_kwh)) AS injetado_uc_kwh,
    COUNT(*) AS qtd_usinas_uc
  FROM mestra_ultimo_ciclo
  GROUP BY 1, 2, 3, 4
),

compensacao_uc AS (
  SELECT
    *,
    LEAST(saldo_bop_ma_kwh + injetado_uc_kwh, consumo_compensavel_kwh) AS compensado_uc_kwh
  FROM mestra_uc
),

-- Rateio da compensação do cliente entre as usinas dele,
-- proporcional à energia que cada usina entrega ao cliente
compensacao_usina AS (
  SELECT
    m.mes_de_referencia_alvo,
    UPPER(TRIM(m.usina)) AS usina,
    c.compensado_uc_kwh * IFNULL(
      SAFE_DIVIDE(GREATEST(0, m.porcentagem_de_alocacao_enviado_usina * m.injetado_projetado_mes_alvo_usina_kwh), c.injetado_uc_kwh),
      1 / c.qtd_usinas_uc
    ) AS compensado_kwh
  FROM mestra_ultimo_ciclo m
  JOIN compensacao_uc c
    ON  c.mes_de_referencia_alvo = m.mes_de_referencia_alvo
    AND c.disco_uc = UPPER(TRIM(m.disco))
    AND c.numero_instalacao IS NOT DISTINCT FROM m.numero_instalacao
    AND c.numero_cliente    IS NOT DISTINCT FROM m.numero_cliente
),

fonte_projetado AS (
  SELECT
    i.mes_ref,
    i.usina,
    'Projetado' AS tipo_dado,
    i.injecao_mwh,
    ROUND(IFNULL(c.compensado_kwh, 0) / 1000.0, 2) AS compensacao_mwh,
    CAST(NULL AS FLOAT64) AS saldo_eop_mwh
  FROM (
    -- [CORREÇÃO 6] Injeção total da usina
    SELECT
      mes_de_referencia_alvo AS mes_ref,
      UPPER(TRIM(usina)) AS usina,
      ROUND(GREATEST(0, ANY_VALUE(injetado_projetado_mes_alvo_usina_kwh)) / 1000.0, 2) AS injecao_mwh
    FROM mestra_ultimo_ciclo
    GROUP BY 1, 2
  ) i
  LEFT JOIN (
    SELECT mes_de_referencia_alvo AS mes_ref, usina, SUM(compensado_kwh) AS compensado_kwh
    FROM compensacao_usina
    GROUP BY 1, 2
  ) c
    ON c.mes_ref = i.mes_ref AND c.usina = i.usina
),

unificado_estrito AS (
  SELECT r.*
  FROM fonte_realizado r
  CROSS JOIN max_mes_realizado m
  WHERE r.mes_ref <= m.max_mes_real

  UNION ALL

  SELECT p.*
  FROM fonte_projetado p
  CROSS JOIN max_mes_realizado m
  WHERE p.mes_ref > m.max_mes_real
),

dados_finais AS (
  SELECT
    grid.mes_ref,
    COALESCE(grid.disco, 'N/A') AS disco,
    COALESCE(grid.gerador, 'N/A') AS gerador,
    grid.categoria,
    grid.usina,
    COALESCE(grid.nome_usina, grid.usina) AS nome_usina,
    COALESCE(grid.status, 'Ativa') AS status,
    grid.origem_cadastro,
    ROUND(COALESCE(grid.capacidade_mw, 0), 2) AS capacidade_mw,
    ROUND(COALESCE(grid.geracao_mwh, 0), 2) AS geracao_contratada_mwh,
    COALESCE(u_data.tipo_dado, CASE WHEN grid.mes_ref <= m.max_mes_real THEN 'Realizado' ELSE 'Projetado' END) AS tipo_dado,
    IFNULL(u_data.injecao_mwh, 0.0) AS injecao_mwh,
    IFNULL(u_data.compensacao_mwh, 0.0) AS compensacao_mwh,
    IFNULL(u_data.saldo_eop_mwh, 0.0) AS saldo_eop_mwh,
    m.max_mes_real
  FROM usinas_mes_base grid
  LEFT JOIN unificado_estrito u_data
    ON grid.usina = u_data.usina AND grid.mes_ref = u_data.mes_ref
  CROSS JOIN max_mes_realizado m
),

-- [CORREÇÃO 5] Saldo projetado = último saldo realizado + Σ(injeção − compensação) dos meses projetados
com_saldo AS (
  SELECT
    d.*,
    MAX(CASE WHEN d.mes_ref = d.max_mes_real THEN d.saldo_eop_mwh END)
      OVER (PARTITION BY d.usina, d.disco, d.gerador) AS saldo_ultimo_realizado,
    SUM(CASE WHEN d.tipo_dado = 'Projetado' THEN d.injecao_mwh - d.compensacao_mwh ELSE 0 END)
      OVER (
        PARTITION BY d.usina, d.disco, d.gerador
        ORDER BY d.mes_ref
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
      ) AS acumulado_projetado
  FROM dados_finais d
)

SELECT
  mes_ref,
  disco,
  gerador,
  categoria,
  usina,
  nome_usina,
  status,
  origem_cadastro,
  capacidade_mw,
  geracao_contratada_mwh,
  tipo_dado,
  injecao_mwh,
  compensacao_mwh,
  CASE
    WHEN tipo_dado = 'Projetado'
      THEN ROUND(IFNULL(saldo_ultimo_realizado, 0) + acumulado_projetado, 2)
    ELSE saldo_eop_mwh
  END AS saldo_eop_mwh,
  ROUND(SAFE_DIVIDE(compensacao_mwh, injecao_mwh), 4) AS preenchimento_pct,

  -- DATA E HORA DE ATUALIZAÇÃO (FUSO DE BRASÍLIA)
  CURRENT_DATETIME('America/Sao_Paulo') AS atualizado_em

FROM com_saldo
ORDER BY mes_ref ASC, disco ASC, gerador ASC, usina ASC;

CREATE TEMP TABLE por_gerador AS
WITH filtro_regra_negocio AS (
  SELECT
    mes_ref,
    disco,
    gerador,
    categoria,
    tipo_dado,
    usina,
    status,
    capacidade_mw,
    geracao_contratada_mwh,
    injecao_mwh,
    compensacao_mwh,
    saldo_eop_mwh,
    
    CASE WHEN LOWER(TRIM(status)) = 'ativa' THEN 1 ELSE 0 END AS eh_ativa,
    CASE WHEN LOWER(TRIM(status)) = 'ativa' THEN 1 WHEN injecao_mwh > 0 THEN 1 ELSE 0 END AS deve_incluir_injecao,
    CASE WHEN LOWER(TRIM(status)) = 'ativa' THEN 1 WHEN compensacao_mwh > 0 THEN 1 ELSE 0 END AS deve_incluir_compensacao

  FROM detalhe
  WHERE gerador <> 'N/A'
)

SELECT
  mes_ref,
  disco,
  gerador,
  categoria,
  ANY_VALUE(tipo_dado) AS tipo_dado,

  COUNT(DISTINCT CASE WHEN deve_incluir_injecao = 1 OR deve_incluir_compensacao = 1 THEN usina END) AS qtd_usinas_totais,
  COUNT(DISTINCT CASE WHEN eh_ativa = 1 THEN usina END) AS qtd_usinas_ativas,

  ROUND(SUM(CASE WHEN eh_ativa = 1 THEN capacidade_mw ELSE 0 END), 2) AS capacidade_total_mw,
  ROUND(SUM(CASE WHEN eh_ativa = 1 THEN geracao_contratada_mwh ELSE 0 END), 2) AS geracao_contratada_mwh,
  ROUND(SUM(CASE WHEN deve_incluir_injecao = 1 THEN injecao_mwh ELSE 0 END), 2) AS injecao_mwh,
  ROUND(SUM(CASE WHEN deve_incluir_compensacao = 1 THEN compensacao_mwh ELSE 0 END), 2) AS compensacao_mwh,
  
  ROUND(SAFE_DIVIDE(
    SUM(CASE WHEN deve_incluir_compensacao = 1 THEN compensacao_mwh ELSE 0 END),
    SUM(CASE WHEN deve_incluir_injecao = 1 THEN injecao_mwh ELSE 0 END)
  ), 4) AS preenchimento_pct,
  
  ROUND(SUM(CASE WHEN deve_incluir_compensacao = 1 THEN saldo_eop_mwh ELSE 0 END), 2) AS saldo_acumulado_mwh

FROM filtro_regra_negocio
GROUP BY
  mes_ref,
  disco,
  gerador,
  categoria

HAVING 
  qtd_usinas_ativas > 0
  OR injecao_mwh > 0
  OR compensacao_mwh > 0

ORDER BY mes_ref ASC, disco ASC, gerador ASC, categoria ASC;

CREATE TEMP TABLE por_distribuidora AS

WITH filtro_regra_negocio AS (
  SELECT
    mes_ref,
    disco,
    categoria,
    gerador,
    tipo_dado,
    usina,
    status,
    capacidade_mw,
    geracao_contratada_mwh,
    injecao_mwh,
    compensacao_mwh,
    saldo_eop_mwh,
    
    CASE WHEN LOWER(TRIM(status)) = 'ativa' THEN 1 ELSE 0 END AS eh_ativa,
    CASE WHEN LOWER(TRIM(status)) = 'ativa' THEN 1 WHEN injecao_mwh > 0 THEN 1 ELSE 0 END AS deve_incluir_injecao,
    CASE WHEN LOWER(TRIM(status)) = 'ativa' THEN 1 WHEN compensacao_mwh > 0 THEN 1 ELSE 0 END AS deve_incluir_compensacao

  FROM detalhe
  WHERE disco <> 'N/A'
)

SELECT
  mes_ref,
  disco,
  categoria,
  ANY_VALUE(tipo_dado) AS tipo_dado,

  -- CONTAGEM CORRIGIDA DE GERADORES (Apenas ativos ou rescindidos com movimentação/saldo)
  COUNT(DISTINCT CASE 
    WHEN eh_ativa = 1 OR injecao_mwh > 0 OR compensacao_mwh > 0 THEN gerador 
  END) AS qtd_geradores,

  -- CONTAGEM CORRIGIDA DE USINAS TOTAIS E ATIVAS
  COUNT(DISTINCT CASE 
    WHEN eh_ativa = 1 OR injecao_mwh > 0 OR compensacao_mwh > 0 THEN usina 
  END) AS qtd_usinas_totais,
  
  COUNT(DISTINCT CASE WHEN eh_ativa = 1 THEN usina END) AS qtd_usinas_ativas,

  -- MÉTRICAS OPERACIONAIS
  ROUND(SUM(CASE WHEN eh_ativa = 1 THEN capacidade_mw ELSE 0 END), 2) AS capacidade_total_mw,
  ROUND(SUM(CASE WHEN eh_ativa = 1 THEN geracao_contratada_mwh ELSE 0 END), 2) AS geracao_contratada_mwh,
  ROUND(SUM(CASE WHEN deve_incluir_injecao = 1 THEN injecao_mwh ELSE 0 END), 2) AS injecao_mwh,
  ROUND(SUM(CASE WHEN deve_incluir_compensacao = 1 THEN compensacao_mwh ELSE 0 END), 2) AS compensacao_mwh,
  
  ROUND(SAFE_DIVIDE(
    SUM(CASE WHEN deve_incluir_compensacao = 1 THEN compensacao_mwh ELSE 0 END),
    SUM(CASE WHEN deve_incluir_injecao = 1 THEN injecao_mwh ELSE 0 END)
  ), 4) AS preenchimento_pct,
  
  ROUND(SUM(CASE WHEN deve_incluir_compensacao = 1 THEN saldo_eop_mwh ELSE 0 END), 2) AS saldo_acumulado_mwh

FROM filtro_regra_negocio
GROUP BY
  mes_ref,
  disco,
  categoria
ORDER BY mes_ref ASC, disco ASC, categoria ASC;
