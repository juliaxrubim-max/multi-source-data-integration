-- ACRESCENTADO NA VERSÃO DEMONSTRATIVA. Dados 100% fictícios, desenhados para exercitar cada regra:
--  * cadastro com código sujo (' u01 ') e linha duplicada          -> normalização e deduplicação
--  * usina só em operação num mês, outra só em faturamento          -> FULL OUTER JOIN
--  * usina sem cadastro (U09) e usina inativa com movimento (U03)   -> UNION DISTINCT e regra de status
--  * distribuidora D01 com 2 ciclos de alocação, D02 só com o ciclo 1 -> ciclo por distribuidora
--  * clientes ligados a várias usinas, com saldo anterior           -> dupla contabilização e rateio
-- Valores em kWh (como nas fontes). "Hoje" fixo em 15/08/2025: o último mês fechado é julho.
DECLARE DATA_INICIO DATE DEFAULT DATE '2025-06-01';
DECLARE DATA_REFERENCIA DATE DEFAULT DATE '2025-08-15';

CREATE TEMP TABLE cadastro AS
SELECT ' u01 ' AS codigo_usina, 'Usina A' AS project, 'D01' AS dis_co, 'Parceiro A' AS owner, 100.0 AS energia_gerada_m_wh_permes, 0.15 AS potencia_instalada_mw, 'Ativa' AS status_contratacao
UNION ALL SELECT 'U01', 'Usina A (antigo)', 'D01', 'Parceiro A', 90.0, 0.12, 'Suspensa'   -- duplicada
UNION ALL SELECT 'U02', 'Usina B', 'D01', 'Parceiro B', 60.0, 0.09, 'Ativa'
UNION ALL SELECT 'U03', 'Usina C', 'D02', 'Parceiro A', 40.0, 0.06, 'Rescindida';        -- inativa

CREATE TEMP TABLE faturamento AS
SELECT 'U01' AS usina, DATE '2025-06-01' AS mes_referencia, 50000.0 AS creditos_faturados_k_wh, 10000.0 AS saldo_eop_k_wh
UNION ALL SELECT 'U01', DATE '2025-07-01', 60000.0, 12000.0
UNION ALL SELECT 'U02', DATE '2025-06-01', 30000.0, 10000.0
UNION ALL SELECT 'U02', DATE '2025-07-01', 30000.0, 15000.0
UNION ALL SELECT 'U03', DATE '2025-06-01', 20000.0, 5000.0;                              -- U03 não fatura em julho

CREATE TEMP TABLE operacao AS
SELECT 'U01' AS usina, DATE '2025-06-01' AS mes_referencia, 60000.0 AS creditos_injetados_k_wh
UNION ALL SELECT 'U01', DATE '2025-07-01', 65000.0
UNION ALL SELECT 'U02', DATE '2025-06-01', 40000.0
UNION ALL SELECT 'U02', DATE '2025-07-01', 35000.0
UNION ALL SELECT 'U03', DATE '2025-06-01', 25000.0
UNION ALL SELECT 'U03', DATE '2025-07-01', 5000.0;                                       -- só em operação

-- Colunas: mes_alvo, disco, cliente, instalacao, ciclo, usina, gerador, consumo, saldo_-2, inj_-2, cons_-2, inj_-1, cons_-1, % alocação, injeção da usina
CREATE TEMP TABLE alocacao AS
-- Ago/2025, D01, ciclo 1 (desatualizado: deve ser descartado)
SELECT DATE '2025-08-01' AS mes_de_referencia_alvo, 'D01' AS disco, 'C01' AS numero_cliente, 'I01' AS numero_instalacao, 1 AS ciclo_alocacao, 'U01' AS usina, 'Parceiro A' AS gerador,
  80000.0 AS consumo_compensavel_projetado_mes_alvo_kwh, 0.0 AS saldo_bop_projetado_mes_alvo_menos_2_mes_kwh, 0.0 AS injetado_projetado_total_mes_alvo_menos_2_mes_kwh,
  0.0 AS consumo_compensavel_projetado_mes_alvo_menos_2_mes_kwh, 0.0 AS injetado_projetado_total_mes_alvo_menos_1_mes_kwh, 0.0 AS consumo_compensavel_projetado_mes_alvo_menos_1_mes_kwh,
  0.4 AS porcentagem_de_alocacao_enviado_usina, 50000.0 AS injetado_projetado_mes_alvo_usina_kwh
-- Ago/2025, D01, ciclo 2 (vigente)
UNION ALL SELECT DATE '2025-08-01','D01','C01','I01',2,'U01','Parceiro A',100000.0, 0.0,0.0,0.0,0.0,0.0, 0.4, 60000.0
UNION ALL SELECT DATE '2025-08-01','D01','C01','I01',2,'U02','Parceiro B',100000.0, 0.0,0.0,0.0,0.0,0.0, 0.5, 40000.0
UNION ALL SELECT DATE '2025-08-01','D01','C02','I02',2,'U01','Parceiro A', 20000.0, 0.0,0.0,0.0,0.0,0.0, 0.4, 60000.0
-- C03 tem saldo anterior de 30 MWh e consumo limitado a 50 MWh: o caso da dupla contagem
UNION ALL SELECT DATE '2025-08-01','D01','C03','I03',2,'U01','Parceiro A', 50000.0, 0.0,30000.0,0.0,0.0,0.0, 0.2, 60000.0
UNION ALL SELECT DATE '2025-08-01','D01','C03','I03',2,'U02','Parceiro B', 50000.0, 0.0,30000.0,0.0,0.0,0.0, 0.5, 40000.0
-- Ago/2025, D02, só ciclo 1: é o ciclo vigente desta distribuidora
UNION ALL SELECT DATE '2025-08-01','D02','C04','I04',1,'U03','Parceiro A', 25000.0, 0.0,0.0,0.0,0.0,0.0, 1.0, 20000.0
UNION ALL SELECT DATE '2025-08-01','D02','C04','I04',1,'U09','Parceiro C', 25000.0, 0.0,0.0,0.0,0.0,0.0, 1.0, 10000.0
-- Set/2025, D01, ciclo 1
UNION ALL SELECT DATE '2025-09-01','D01','C01','I01',1,'U01','Parceiro A', 40000.0, 0.0,0.0,0.0,0.0,0.0, 1.0, 70000.0;
