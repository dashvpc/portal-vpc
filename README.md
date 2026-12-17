# Portal Atual & VPC

Sistema interno de gestão de marketplaces das empresas Atual (ATUALSHOES /
IZA TONELLI) e VPC (VAREJO PONTO COM / VPC SHOP / YLLENOT).

**Nome definitivo ainda não escolhido.** `portal-vpc` é nome de trabalho.

## Decisões travadas (17/12/2026)

| Decisão | Escolha | Consequência |
|---|---|---|
| Hospedagem | Tudo na VPS Hostinger (KVM 4, Ubuntu 24.04) | Custo fixo. Backup e segurança são nossa responsabilidade, não da plataforma. |
| Banco | PostgreSQL 16 em Docker | Mesmo banco que os módulos do colaborador assumem. |
| Linguagem | TypeScript | Preserva o reaproveitamento dos 10 módulos prontos. |
| Primeiro módulo | Vendas e margem por CNPJ | É a base dos demais e ataca o risco crítico "lucro desconhecido". |

## Regra inegociável do dado

Atual e VPC compartilham operação física, mas **não compartilham identidade
financeira**. Toda tabela de fato carrega `empresa_id`. A consolidação é feita
por consulta, nunca por mistura de registros. Nenhuma visão deste projeto soma
as duas empresas sem expor a origem por CNPJ.

Todo número carrega a origem: `fonte` + `id_externo` + `ingestao_id`. Um valor
que não se consegue rastrear até a fonte não entra em relatório.

## Estrutura

    db/      esquema e visões do PostgreSQL (rodam sozinhos na 1a subida)
    infra/   docker-compose e o passo a passo da VPS
    ingest/  rotinas de carga (CSV, API Olist, APIs dos canais)
    docs/    decisões e mapa dos módulos

## Como a margem é calculada

Tarifas com escopo de **item** entram direto no item. Tarifas com escopo de
**pedido** (frete do vendedor, imposto) são rateadas entre os itens pela
participação de cada um na receita do pedido. O rateio fecha ao centavo.

    MC = receita do item − tarifas diretas − tarifas rateadas − custo

O custo é **congelado no momento da venda** (`pedido_item.custo_unitario`),
copiado do custo vigente naquela data. Sem isso, atualizar o custo de um
produto hoje reescreveria a margem dos meses passados.

A coluna `confiabilidade_custo` mostra qual percentual da receita tem custo
cadastrado. Enquanto ela não estiver perto de 100%, a MC do período é
indicativa, não conclusiva — e precisa aparecer assim na tela.

### Validado com dados fictícios

    receita 159,70 | tarifas 43,80 | custo 59,00 | MC 56,90 | MC% 35,63

Rateio conferido: R$ 24,63 distribuídos sem perda de centavo.

## Próximos passos

1. Rodar o `infra/SETUP-VPS.md` na VPS.
2. Carregar um `reports_sales` real e **reconciliar com o Gestor Seller**.
   Enquanto a reconciliação não bater, nada de cancelar SaaS.
3. Cadastrar custo por SKU com vigência (sem isso a margem não existe).
4. Integrar a API do Olist/Tiny.
5. APIs dos canais, começando pelo Mercado Livre.

## Pendências que travam decisão

- Tabelas de tarifa vieram de 27/10/2026. Conferir se Mercado Livre, Shopee e
  TikTok Shop mudaram desde então antes de precificar por elas.
- Fórmula de MC% a validar com a NOR: percentual sobre receita bruta ou
  líquida de impostos? As duas aparecem como "20%" e significam coisas
  diferentes.
- Tratamento de devolução na MC do período: no mês da venda ou no mês da
  devolução?
