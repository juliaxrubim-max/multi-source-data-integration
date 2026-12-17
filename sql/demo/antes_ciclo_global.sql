-- ACRESCENTADO NA VERSÃO DEMONSTRATIVA: reconstrução do "antes" da seleção de ciclo.
-- Usa o maior ciclo do mês para TODAS as distribuidoras. Quem não tem esse ciclo desaparece.
CREATE TEMP TABLE antes_ciclo AS
SELECT *
FROM (
  SELECT *, MAX(ciclo_alocacao) OVER (PARTITION BY mes_de_referencia_alvo) AS ciclo_global
  FROM alocacao
  WHERE mes_de_referencia_alvo >= DATA_INICIO
)
WHERE ciclo_alocacao = ciclo_global;
