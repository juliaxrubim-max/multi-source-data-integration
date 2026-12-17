# Projeto profissional × versão demonstrativa

Esta separação é intencional. A esquerda está o que existia no trabalho; a direita, o que foi acrescentado **só para este repositório**.

## O que veio do projeto profissional

| Tema | O que foi feito |
|---|---|
| Migração de regras | metodologia que já existia em planilhas traduzida para SQL no BigQuery, preservando as regras e melhorando a consistência |
| Normalização | `UPPER`, `TRIM`, `COALESCE`, `IFNULL` em identificadores, usinas, geradores e distribuidoras |
| Deduplicação | `ROW_NUMBER` com `QUALIFY` na base cadastral |
| Cobertura de usinas | `UNION DISTINCT` entre usinas cadastradas e usinas só presentes na projeção |
| Integração de fontes | agregação por usina e mês; `FULL OUTER JOIN` entre faturamento e operação |
| Série temporal | grade com `CROSS JOIN` entre meses e usinas |
| Unidade | conversão de kWh para MWh |
| Ciclos | `MAX() OVER` por mês e distribuidora |
| Dupla contabilização | cálculo por cliente e rateio proporcional entre usinas, com tratamento de divisão por zero e de identificadores nulos |
| Realizado e projetado | último mês realizado, `UNION ALL` com cortes complementares, saldo com funções de janela |
| Camadas | três tabelas analíticas, com regras de ativa/inativa |
| Homologação | comparação com o protótipo em planilha, com investigação de cada divergência |

## O que foi acrescentado na demo

| Item | Onde |
|---|---|
| Nomes, dados e regra de categoria **fictícios** (nada do ambiente real) | `sql/00_dados_ficticios.sql` |
| `DATA_REFERENCIA` como parâmetro (data fixa, para o resultado ser reproduzível) | `sql/00_dados_ficticios.sql` |
| Dados ampliados: duplicata no cadastro, usina só em uma fonte, usina sem cadastro, dois ciclos, cliente com saldo e duas usinas | `sql/demo/dados_ficticios_ampliados.sql` |
| Reconstrução do **"antes"** da dupla contabilização | `sql/demo/antes_dupla_contagem.sql` |
| Reconstrução do **"antes"** da seleção de ciclo | `sql/demo/antes_ciclo_global.sql` |
| `ASSERT` de granularidade e de rateio | `sql/02_validacoes_demo.sql` |
| Executor local (BigQuery para DuckDB) | `python/bq_para_duckdb.py` |
| 21 testes automatizados, incluindo recálculo independente em Python | `tests/` |
| Diagramas e esta documentação | `docs/` |

Os "antes" são **reconstruções ilustrativas do erro que a lógica evita**. O projeto profissional já nasceu com a lógica corrigida; os valores de comparação (92 x 50 MWh, 186 x 139 MWh) vêm dos dados fictícios, não de dados reais.

## Como os testes foram validados

Além de passarem, foram conferidos **quebrando o SQL de propósito**: trocar o ciclo por distribuidora por um ciclo global, remover a deduplicação e remover o rateio proporcional. Em cada caso, vários testes falharam; com o SQL original restaurado, todos voltaram a passar.

## Limitações

- **O SQL desta versão não foi executado no BigQuery.** O projeto profissional rodou no BigQuery; aqui, a lógica foi validada no DuckDB por um tradutor simples. Diferenças conhecidas: `LEAST`/`GREATEST` com `NULL` se comportam de forma diferente entre os dois (os dados de teste não têm `NULL` nesses pontos) e `ASSERT` só existe no BigQuery.
- **Os dados são fictícios e pequenos.** Servem para demonstrar a lógica, não o desempenho nem o volume.
- **Não há medição de ganho** (tempo, custo, volume) nesta versão pública.
- A homologação contra a planilha usou dados reais e **não está reproduzida aqui**. O recálculo em Python é outro tipo de verificação.
- A dimensão de usinas depende de cadastro ou alocação (ver [doc 03](03-granularidade-e-joins.md)); o desempate da deduplicação é alfabético (ver o mesmo documento).
