-- Testes demonstrativos acrescentados depois (não faziam parte do SQL original).
ASSERT (SELECT COUNT(*) = COUNT(DISTINCT TO_JSON_STRING(STRUCT(usina,mes_ref))) FROM detalhe) AS 'Granularidade duplicada';
ASSERT (SELECT ABS(SUM(compensacao_mwh)-0.10)<0.000001 FROM detalhe WHERE tipo_dado='Projetado') AS 'Rateio não reconciliado';
