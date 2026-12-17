-- DADOS 100% FICTÍCIOS. Quatro tabelas mínimas que reproduzem a forma das fontes reais.
-- BigQuery Standard SQL. Parâmetros: início da série e "data de hoje" (fixa, para o resultado ser reproduzível).
DECLARE DATA_INICIO DATE DEFAULT DATE '2025-06-01';
DECLARE DATA_REFERENCIA DATE DEFAULT DATE '2025-07-15';  -- fixa para o resultado ser reproduzível; a lógica usa essa data para achar o último mês fechado

CREATE TEMP TABLE cadastro AS
SELECT ' U01 ' codigo_usina, 'Usina A' project, 'D01' dis_co, 'Parceiro A' owner, 0.06 energia_gerada_m_wh_permes, 0.01 potencia_instalada_mw, 'Ativa' status_contratacao
UNION ALL SELECT 'U02','Usina B','D01','Parceiro B',0.04,0.01,'Ativa';
CREATE TEMP TABLE faturamento AS
SELECT 'U01' usina, DATE '2025-06-01' mes_referencia, 50.0 creditos_faturados_k_wh, 10.0 saldo_eop_k_wh
UNION ALL SELECT 'U02',DATE '2025-06-01',30.0,10.0;
CREATE TEMP TABLE operacao AS
SELECT 'U01' usina, DATE '2025-06-01' mes_referencia, 60.0 creditos_injetados_k_wh
UNION ALL SELECT 'U02',DATE '2025-06-01',40.0;
CREATE TEMP TABLE alocacao AS
SELECT DATE '2025-07-01' mes_de_referencia_alvo, 'D01' disco, 'C01' numero_cliente, 'I01' numero_instalacao, 2 ciclo_alocacao, 'U01' usina, 'Parceiro A' gerador,
100.0 consumo_compensavel_projetado_mes_alvo_kwh, 0.0 saldo_bop_projetado_mes_alvo_menos_2_mes_kwh, 0.0 injetado_projetado_total_mes_alvo_menos_2_mes_kwh, 0.0 consumo_compensavel_projetado_mes_alvo_menos_2_mes_kwh, 0.0 injetado_projetado_total_mes_alvo_menos_1_mes_kwh, 0.0 consumo_compensavel_projetado_mes_alvo_menos_1_mes_kwh, 1.0 porcentagem_de_alocacao_enviado_usina, 60.0 injetado_projetado_mes_alvo_usina_kwh
UNION ALL SELECT DATE '2025-07-01','D01','C01','I01',2,'U02','Parceiro B',100.0,0.0,0.0,0.0,0.0,0.0,1.0,40.0;
