-- =============================================================
-- Portal Atual & VPC - Esquema base (MVP: Vendas e Margem)
-- PostgreSQL 16+
-- Principio: identidades financeiras separadas por CNPJ.
-- Consolidacao e feita por consulta, NUNCA por mistura de dados.
-- Todo numero carrega a origem (fonte + id externo + ingestao).
-- =============================================================

CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE SCHEMA IF NOT EXISTS core;
CREATE SCHEMA IF NOT EXISTS stg;   -- staging bruto das APIs
SET search_path = core, public;

-- ---------- Tipos ----------
CREATE TYPE core.tipo_canal AS ENUM (
  'mercado_livre','shopee','amazon','tiktok_shop','magalu','site_proprio','outro'
);

CREATE TYPE core.situacao_pedido AS ENUM (
  'aberto','pago','enviado','entregue','cancelado','devolvido','parcialmente_devolvido'
);

-- Tipos de lancamento que reduzem a receita. Separar permite auditar tarifa
-- a tarifa contra a fatura do marketplace (auditoria de tarifas ML).
CREATE TYPE core.tipo_taxa AS ENUM (
  'comissao','tarifa_fixa','frete_vendedor','frete_comprador','desconto_vendedor',
  'desconto_marketplace','imposto','antecipacao','ads','outro'
);

CREATE TYPE core.modalidade_logistica AS ENUM (
  'full','flex','coleta','agencia','correios','fba','dba','local','outro'
);

-- ---------- Empresas e canais ----------
CREATE TABLE core.empresa (
  id              smallserial PRIMARY KEY,
  apelido         text NOT NULL UNIQUE,           -- 'ATUAL' | 'VPC'
  razao_social    text NOT NULL,
  cnpj            char(14) NOT NULL UNIQUE,       -- somente digitos
  regime_tributario text,                         -- 'simples_nacional' (validar com contador)
  ativo           boolean NOT NULL DEFAULT true
);

-- Uma conta de integracao = empresa x canal (ex: ATUAL no Mercado Livre).
CREATE TABLE core.conta_canal (
  id              serial PRIMARY KEY,
  empresa_id      smallint NOT NULL REFERENCES core.empresa(id),
  canal           core.tipo_canal NOT NULL,
  identificador   text NOT NULL,                  -- seller_id / shop_id da conta
  apelido         text,
  ativo           boolean NOT NULL DEFAULT true,
  UNIQUE (canal, identificador)
);

-- ---------- Rastreabilidade da origem do dado ----------
CREATE TABLE core.fonte (
  id        smallserial PRIMARY KEY,
  codigo    text NOT NULL UNIQUE,   -- 'olist_api','ml_api','shopee_api','csv_reports_sales'
  descricao text
);

CREATE TABLE core.ingestao (
  id              bigserial PRIMARY KEY,
  fonte_id        smallint NOT NULL REFERENCES core.fonte(id),
  conta_canal_id  int REFERENCES core.conta_canal(id),
  iniciada_em     timestamptz NOT NULL DEFAULT now(),
  concluida_em    timestamptz,
  periodo_de      date,
  periodo_ate     date,
  registros_lidos int DEFAULT 0,
  registros_gravados int DEFAULT 0,
  status          text NOT NULL DEFAULT 'em_execucao',  -- em_execucao|ok|erro|parcial
  erro            text
);

-- ---------- Produtos ----------
-- Cada ERP (Atual e VPC) tem catalogo proprio: SKU e unico POR EMPRESA.
CREATE TABLE core.produto (
  id              bigserial PRIMARY KEY,
  empresa_id      smallint NOT NULL REFERENCES core.empresa(id),
  sku             text NOT NULL,
  id_olist        text,                      -- id do produto no ERP Olist/Tiny
  descricao       text NOT NULL,
  marca           text,                      -- 'Iza Tonelli','Yllenot','revenda'
  categoria       text,
  ncm             char(8),
  gtin            text,
  eh_kit          boolean NOT NULL DEFAULT false,
  ativo           boolean NOT NULL DEFAULT true,
  criado_em       timestamptz NOT NULL DEFAULT now(),
  UNIQUE (empresa_id, sku)
);
CREATE INDEX ON core.produto (empresa_id, marca);
CREATE INDEX ON core.produto (id_olist);

-- Composicao de kits. Permite explodir o kit em itens na analise de custo
-- e de estoque, sem desmembrar quando o relatorio nao pedir.
CREATE TABLE core.produto_componente (
  kit_id          bigint NOT NULL REFERENCES core.produto(id) ON DELETE CASCADE,
  componente_id   bigint NOT NULL REFERENCES core.produto(id),
  quantidade      numeric(12,3) NOT NULL CHECK (quantidade > 0),
  PRIMARY KEY (kit_id, componente_id),
  CHECK (kit_id <> componente_id)
);

-- Custo com vigencia: a margem de um pedido usa o custo VIGENTE NA DATA da venda.
-- Sem isso, mudar o custo hoje reescreve a margem do mes passado.
CREATE TABLE core.produto_custo (
  id              bigserial PRIMARY KEY,
  produto_id      bigint NOT NULL REFERENCES core.produto(id) ON DELETE CASCADE,
  vigencia_de     date NOT NULL,
  vigencia_ate    date,                       -- NULL = vigente
  custo_unitario  numeric(14,4) NOT NULL CHECK (custo_unitario >= 0),
  inclui_frete_compra boolean NOT NULL DEFAULT false,
  fonte_id        smallint REFERENCES core.fonte(id),
  observacao      text,
  EXCLUDE USING gist (
    produto_id WITH =,
    daterange(vigencia_de, COALESCE(vigencia_ate, 'infinity'::date), '[)') WITH &&
  )
);

-- ---------- Anuncios (ligacao SKU <-> canal) ----------
CREATE TABLE core.anuncio (
  id              bigserial PRIMARY KEY,
  conta_canal_id  int NOT NULL REFERENCES core.conta_canal(id),
  id_externo      text NOT NULL,              -- MLB..., item_id Shopee, ASIN
  produto_id      bigint REFERENCES core.produto(id),
  titulo          text,
  modalidade      core.modalidade_logistica,
  preco_atual     numeric(14,2),
  atualizado_em   timestamptz,
  UNIQUE (conta_canal_id, id_externo)
);

-- ---------- Pedidos ----------
CREATE TABLE core.pedido (
  id              bigserial PRIMARY KEY,
  empresa_id      smallint NOT NULL REFERENCES core.empresa(id),
  conta_canal_id  int NOT NULL REFERENCES core.conta_canal(id),
  id_externo      text NOT NULL,              -- numero do pedido no canal
  numero_olist    text,                       -- numero do pedido no ERP
  situacao        core.situacao_pedido NOT NULL,
  modalidade      core.modalidade_logistica,
  data_pedido     timestamptz NOT NULL,
  data_pagamento  timestamptz,
  data_entrega    timestamptz,
  uf_destino      char(2),
  -- Valores do cabecalho, como o canal informa. Os detalhes vao em pedido_taxa.
  valor_produtos  numeric(14,2) NOT NULL DEFAULT 0,
  valor_frete_cliente numeric(14,2) NOT NULL DEFAULT 0,
  valor_total     numeric(14,2) NOT NULL DEFAULT 0,
  ingestao_id     bigint REFERENCES core.ingestao(id),
  atualizado_em   timestamptz NOT NULL DEFAULT now(),
  UNIQUE (conta_canal_id, id_externo)          -- idempotencia da ingestao
);
CREATE INDEX ON core.pedido (empresa_id, data_pedido);
CREATE INDEX ON core.pedido (data_pedido);
CREATE INDEX ON core.pedido (situacao);

CREATE TABLE core.pedido_item (
  id              bigserial PRIMARY KEY,
  pedido_id       bigint NOT NULL REFERENCES core.pedido(id) ON DELETE CASCADE,
  linha           smallint NOT NULL,
  produto_id      bigint REFERENCES core.produto(id),
  anuncio_id      bigint REFERENCES core.anuncio(id),
  sku_informado   text,                        -- o que o canal mandou, antes do de-para
  descricao       text,
  quantidade      numeric(12,3) NOT NULL CHECK (quantidade > 0),
  preco_unitario  numeric(14,4) NOT NULL,
  desconto        numeric(14,2) NOT NULL DEFAULT 0,
  -- Custo CONGELADO no momento da ingestao (snapshot do produto_custo vigente).
  custo_unitario  numeric(14,4),
  custo_origem    text,                        -- 'produto_custo:123' | 'kit_explodido' | 'ausente'
  UNIQUE (pedido_id, linha)
);
CREATE INDEX ON core.pedido_item (produto_id);

-- Tarifas, impostos e descontos, um lancamento por tipo.
-- escopo item (pedido_item_id preenchido) ou pedido (NULL).
CREATE TABLE core.pedido_taxa (
  id              bigserial PRIMARY KEY,
  pedido_id       bigint NOT NULL REFERENCES core.pedido(id) ON DELETE CASCADE,
  pedido_item_id  bigint REFERENCES core.pedido_item(id) ON DELETE CASCADE,
  tipo            core.tipo_taxa NOT NULL,
  descricao       text,
  valor           numeric(14,2) NOT NULL,      -- sempre POSITIVO = quanto foi descontado
  fonte_id        smallint REFERENCES core.fonte(id),
  conferido_fatura boolean NOT NULL DEFAULT false,  -- auditoria contra a fatura do canal
  ingestao_id     bigint REFERENCES core.ingestao(id)
);
CREATE INDEX ON core.pedido_taxa (pedido_id, tipo);

-- ---------- Devolucoes ----------
CREATE TABLE core.devolucao (
  id              bigserial PRIMARY KEY,
  pedido_id       bigint NOT NULL REFERENCES core.pedido(id),
  pedido_item_id  bigint REFERENCES core.pedido_item(id),
  id_externo      text,
  motivo          text,
  quantidade      numeric(12,3) NOT NULL DEFAULT 1,
  data_abertura   timestamptz,
  data_conclusao  timestamptz,
  reentrou_estoque boolean,
  valor_reembolsado numeric(14,2) NOT NULL DEFAULT 0,
  custo_logistico numeric(14,2) NOT NULL DEFAULT 0,
  responsavel     text,                         -- 'cliente','logistica_canal','nossa','indefinido'
  UNIQUE (pedido_id, id_externo)
);

-- ---------- Ads (para TACOS/ACOS) ----------
CREATE TABLE core.ads_gasto_diario (
  id              bigserial PRIMARY KEY,
  conta_canal_id  int NOT NULL REFERENCES core.conta_canal(id),
  dia             date NOT NULL,
  anuncio_id      bigint REFERENCES core.anuncio(id),
  campanha        text,
  gasto           numeric(14,2) NOT NULL DEFAULT 0,
  receita_atribuida numeric(14,2) NOT NULL DEFAULT 0,
  impressoes      bigint,
  cliques         bigint,
  ingestao_id     bigint REFERENCES core.ingestao(id)
);
-- UNIQUE de tabela nao aceita expressao: indice unico com COALESCE resolve
-- o caso de anuncio/campanha nulos (gasto da conta inteira no dia).
CREATE UNIQUE INDEX ON core.ads_gasto_diario
  (conta_canal_id, dia, COALESCE(anuncio_id, 0), COALESCE(campanha, ''));

-- ---------- Staging bruto ----------
-- Guardar o payload cru permite reprocessar sem chamar a API de novo.
CREATE TABLE stg.payload (
  id              bigserial PRIMARY KEY,
  ingestao_id     bigint NOT NULL REFERENCES core.ingestao(id),
  entidade        text NOT NULL,               -- 'pedido','produto','tarifa','ads'
  id_externo      text,
  payload         jsonb NOT NULL,
  recebido_em     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON stg.payload (ingestao_id, entidade);
CREATE INDEX ON stg.payload USING gin (payload);
