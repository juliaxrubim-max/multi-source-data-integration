# multi-source-data-integration

Case de **Analytics Engineering**: integração de quatro fontes com granularidades diferentes, migração de regras de negócio de Excel para SQL e construção de tabelas analíticas reutilizáveis no BigQuery.

![BigQuery](https://img.shields.io/badge/BigQuery-SQL-4285F4?logo=googlebigquery&logoColor=white)
![Python](https://img.shields.io/badge/Python-3.10+-3776AB?logo=python&logoColor=white)
![DuckDB](https://img.shields.io/badge/DuckDB-testes%20locais-FFF000?logoColor=black)
![Tests](https://img.shields.io/badge/testes-21%20passando-2EA44F)
![Git](https://img.shields.io/badge/Git-F05032?logo=git&logoColor=white)
![IA](https://img.shields.io/badge/IA-uso%20declarado-6E56CF)

> **Dados 100% fictícios.** Nenhum dado, nome de empresa, cliente, plataforma ou consulta real está neste repositório. O foco é a **arquitetura de transformação**, não um dashboard.

## O problema

Uma área acompanhava indicadores operacionais em planilhas, com consolidação manual e fontes que não concordavam entre si. A metodologia de cálculo já existia. O desafio era **traduzi-la para uma estrutura de dados centralizada** sem perder as regras e sem herdar os erros do processo manual: fontes em grãos diferentes, registros isolados, ciclos assíncronos e um cliente ligado a várias usinas que fazia o mesmo saldo ser contado várias vezes.

![Arquitetura](docs/imagens/arquitetura-integracao.png)

## O que este case demonstra

| Tema | Técnica | Documento |
|---|---|---|
| Arquitetura de integração | quatro fontes, três camadas | [01](docs/01-arquitetura.md) |
| Excel para SQL | tradução das regras e reconciliação com a planilha | [02](docs/02-excel-para-sql.md) |
| Granularidade, normalização, dedup, JOINs | `QUALIFY`, `UNION DISTINCT`, `FULL OUTER JOIN`, `CROSS JOIN` | [03](docs/03-granularidade-e-joins.md) |
| Ciclos | `MAX() OVER (PARTITION BY ...)` | [04](docs/04-ciclos-e-janelas.md) |
| **Dupla contabilização, antes e depois** | consolidar no cliente, rateio proporcional | [05](docs/05-dupla-contabilizacao.md) |
| Realizado e projetado | `UNION ALL` com cortes, saldo com janela | [06](docs/06-realizado-e-projetado.md) |
| Camadas analíticas | três tabelas reconciliadas | [07](docs/07-camadas-analiticas.md) |
| O que é do trabalho e o que é da demo | | [original-vs-demonstrativo](docs/original-vs-demonstrativo.md) |

## A correção central, em uma imagem

![Antes e depois](docs/imagens/antes-depois-dupla-contabilizacao.png)

## Estrutura

```
sql/
  00_dados_ficticios.sql        fixture mínima (BigQuery)
  01_pipeline.sql               o pipeline: detalhe, por_gerador, por_distribuidora
  02_validacoes_demo.sql        ASSERTs (acrescentados na demo)
  demo/                         dados ampliados e reconstruções do "antes"
python/bq_para_duckdb.py        executor local para validar a lógica
tests/                          21 testes (pytest)
docs/                           um documento por tema, com tabelas de entrada e saída
```

## Como rodar

```bash
pip install -r requirements.txt   # duckdb, pandas, pytest
pytest                            # roda o pipeline no DuckDB e confere as regras
```

Os SQL são escritos em **BigQuery Standard SQL**. Para rodar no BigQuery, execute `00_dados_ficticios.sql` (ou os dados ampliados) e depois `01_pipeline.sql` na mesma sessão. O tradutor em `python/bq_para_duckdb.py` existe só para validar a lógica localmente.

## O que veio do trabalho e o que é da demo

| Do projeto profissional | Acrescentado na versão demonstrativa |
|---|---|
| Toda a transformação: normalização, dedup, JOINs, grade, ciclos, cálculo por cliente e rateio, realizado e projetado, três camadas | Dados fictícios e ampliados |
| Homologação contra a planilha (com dados reais) | Reconstrução do "antes" da dupla contabilização e do ciclo global |
| | Testes automatizados e recálculo independente em Python |
| | Executor local, diagramas e documentação |

Detalhes e limitações em [`docs/original-vs-demonstrativo.md`](docs/original-vs-demonstrativo.md).

## Como a IA foi usada

Usei IA para organizar a documentação, escrever os testes e montar os diagramas. A lógica SQL, as regras de negócio e a decisão do que mostrar são do projeto original. No pipeline, as únicas mudanças foram o mascaramento de nomes e a data de referência virar parâmetro. Os testes foram validados quebrando o SQL de propósito.

## Limitações

- O SQL deste repositório foi validado no **DuckDB, não no BigQuery**.
- Dados fictícios e pequenos: demonstram a lógica, não volume nem desempenho.
- Sem medição de ganho de tempo, custo ou volume.
- A metodologia de cálculo foi desenvolvida pela coordenação da área; o trabalho aqui foi entendê-la e traduzi-la.
