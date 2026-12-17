# 2. Migração de regras de negócio de Excel para SQL

## O ponto de partida

A área acompanhava seus indicadores em planilhas. A metodologia de cálculo (premissas, fórmulas, regras) já existia e tinha sido desenvolvida pela coordenação. Esse é o ponto principal: **eu não criei a metodologia; meu trabalho foi entendê-la, interpretar as fórmulas e traduzi-la para uma estrutura SQL reutilizável**, e descobrir onde a planilha e o banco divergiam.

## Limitações do processo em planilha

| Limitação | Efeito |
|---|---|
| Consolidação manual | cada atualização dependia de refazer o tratamento |
| Fontes diferentes para o mesmo assunto | tabelas de faturamento com valores divergentes |
| Registros removidos ou ausentes | a planilha não mostrava o que faltava |
| Erros de fórmula | nem sempre eram notados na atualização |
| Regra presa à planilha | difícil de reaproveitar em outras análises |
| Granularidades diferentes | conciliar fontes exigia ajuste manual |

## Como foi a tradução

| Na planilha | No SQL |
|---|---|
| Fórmula espalhada em células | CTE nomeada, com um objetivo por etapa |
| Filtro manual de linhas | condição explícita (`WHERE`, `QUALIFY`) |
| PROCV / cruzamento por código | `JOIN` com chave normalizada |
| Última linha digitada | função de janela (`MAX() OVER`, `ROW_NUMBER`) |
| Total por usina copiado | `GROUP BY` materializado em tabela |
| Média simples ou ponderada escolhida à mão | `SUM(x)/SUM(y)` explícito (média ponderada) |

## Reconciliação com a solução legada

O protótipo em planilha foi a referência de homologação. Ao comparar resultados, as divergências tinham origens diferentes, e nem toda diferença era erro da nova consulta:

| Origem da divergência | Como tratei |
|---|---|
| Fonte de dados diferente | investigar finalidade, grão e aderência de cada tabela |
| Registro ausente ou removido na planilha | a consulta estava certa; a planilha, incompleta |
| Fórmula que não cobria todos os registros | limitação da planilha |
| Erro de manutenção em cálculo manual | limitação da planilha |
| Média simples versus média ponderada | diferença metodológica, alinhada com a responsável pela metodologia |

A pergunta de cada divergência era sempre a mesma: **é erro de implementação, limitação da planilha ou diferença metodológica?** Só a terceira exige uma decisão de negócio.

## O que está neste repositório

A homologação contra a planilha foi feita com dados reais, que não estão aqui. Na versão pública, a reconciliação é demonstrada de outra forma, **acrescentada depois**: um cálculo independente em Python (`test_compensacao_reconcilia_com_calculo_independente_em_python`) recalcula a compensação por cliente, sem SQL, e compara com o resultado da tabela. Ele não substitui a homologação original.
