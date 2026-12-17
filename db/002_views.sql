-- =============================================================
-- Visoes de margem de contribuicao (MVP)
-- Regra: taxas de escopo PEDIDO sao rateadas entre os itens
-- pela participacao de cada item na receita do pedido.
-- Nunca misturar empresas: toda visao carrega empresa_id.
-- =============================================================
SET search_path = core, public;

-- Receita de cada item, ja liquida de desconto do item.
CREATE OR REPLACE VIEW core.v_item_receita AS
SELECT
  i.id               AS pedido_item_id,
  i.pedido_id,
  p.empresa_id,
  p.conta_canal_id,
  cc.canal,
  p.data_pedido,
  p.situacao,
  p.modalidade,
  i.produto_id,
  pr.sku,
  pr.descricao       AS produto_descricao,
  pr.marca,
  i.quantidade,
  i.preco_unitario,
  (i.quantidade * i.preco_unitario - i.desconto)::numeric(14,2) AS receita_item,
  (i.quantidade * COALESCE(i.custo_unitario, 0))::numeric(14,2) AS custo_item,
  (i.custo_unitario IS NULL)                                    AS custo_ausente
FROM core.pedido_item i
JOIN core.pedido       p  ON p.id = i.pedido_id
JOIN core.conta_canal  cc ON cc.id = p.conta_canal_id
LEFT JOIN core.produto pr ON pr.id = i.produto_id;

-- Taxas ja atribuidas diretamente ao item.
CREATE OR REPLACE VIEW core.v_item_taxa_direta AS
SELECT pedido_item_id, SUM(valor)::numeric(14,2) AS taxa_direta
FROM core.pedido_taxa
WHERE pedido_item_id IS NOT NULL
GROUP BY pedido_item_id;

-- Taxas de escopo pedido, a ratear.
CREATE OR REPLACE VIEW core.v_pedido_taxa_rateavel AS
SELECT pedido_id, SUM(valor)::numeric(14,2) AS taxa_pedido
FROM core.pedido_taxa
WHERE pedido_item_id IS NULL
GROUP BY pedido_id;

-- Margem de contribuicao por item.
CREATE OR REPLACE VIEW core.v_margem_item AS
WITH base AS (
  SELECT r.*,
         SUM(r.receita_item) OVER (PARTITION BY r.pedido_id) AS receita_pedido
  FROM core.v_item_receita r
)
SELECT
  b.pedido_item_id,
  b.pedido_id,
  b.empresa_id,
  b.canal,
  b.data_pedido,
  b.situacao,
  b.modalidade,
  b.produto_id,
  b.sku,
  b.produto_descricao,
  b.marca,
  b.quantidade,
  b.receita_item,
  b.custo_item,
  b.custo_ausente,
  COALESCE(td.taxa_direta, 0)                                   AS taxa_direta,
  -- rateio proporcional; pedido com receita zero nao rateia
  CASE WHEN b.receita_pedido > 0
       THEN ROUND(COALESCE(pt.taxa_pedido, 0) * b.receita_item / b.receita_pedido, 2)
       ELSE 0 END                                               AS taxa_rateada,
  (b.receita_item
     - COALESCE(td.taxa_direta, 0)
     - CASE WHEN b.receita_pedido > 0
            THEN ROUND(COALESCE(pt.taxa_pedido, 0) * b.receita_item / b.receita_pedido, 2)
            ELSE 0 END
     - b.custo_item)::numeric(14,2)                             AS mc_valor
FROM base b
LEFT JOIN core.v_item_taxa_direta     td ON td.pedido_item_id = b.pedido_item_id
LEFT JOIN core.v_pedido_taxa_rateavel pt ON pt.pedido_id      = b.pedido_id;

-- Resumo diario por empresa e canal: a tela principal do MVP.
-- confiabilidade = % da receita cujo custo esta cadastrado.
CREATE OR REPLACE VIEW core.v_margem_diaria AS
SELECT
  m.empresa_id,
  e.apelido                                        AS empresa,
  m.canal,
  (m.data_pedido AT TIME ZONE 'America/Sao_Paulo')::date AS dia,
  COUNT(DISTINCT m.pedido_id)                      AS pedidos,
  SUM(m.quantidade)                                AS unidades,
  SUM(m.receita_item)::numeric(14,2)               AS receita,
  SUM(m.taxa_direta + m.taxa_rateada)::numeric(14,2) AS tarifas,
  SUM(m.custo_item)::numeric(14,2)                 AS custo,
  SUM(m.mc_valor)::numeric(14,2)                   AS mc_valor,
  CASE WHEN SUM(m.receita_item) > 0
       THEN ROUND(100 * SUM(m.mc_valor) / SUM(m.receita_item), 2)
       ELSE NULL END                               AS mc_percentual,
  CASE WHEN SUM(m.receita_item) > 0
       THEN ROUND(100 * SUM(m.receita_item) FILTER (WHERE NOT m.custo_ausente)
                      / SUM(m.receita_item), 2)
       ELSE NULL END                               AS confiabilidade_custo
FROM core.v_margem_item m
JOIN core.empresa e ON e.id = m.empresa_id
WHERE m.situacao NOT IN ('cancelado')
GROUP BY m.empresa_id, e.apelido, m.canal,
         (m.data_pedido AT TIME ZONE 'America/Sao_Paulo')::date;

-- Curva ABC / rentabilidade por SKU no periodo (usar com filtro de data).
CREATE OR REPLACE VIEW core.v_margem_sku AS
SELECT
  m.empresa_id,
  e.apelido                                        AS empresa,
  m.canal,
  m.produto_id,
  m.sku,
  m.produto_descricao,
  m.marca,
  (m.data_pedido AT TIME ZONE 'America/Sao_Paulo')::date AS dia,
  SUM(m.quantidade)                                AS unidades,
  SUM(m.receita_item)::numeric(14,2)               AS receita,
  SUM(m.taxa_direta + m.taxa_rateada)::numeric(14,2) AS tarifas,
  SUM(m.custo_item)::numeric(14,2)                 AS custo,
  SUM(m.mc_valor)::numeric(14,2)                   AS mc_valor,
  CASE WHEN SUM(m.receita_item) > 0
       THEN ROUND(100 * SUM(m.mc_valor) / SUM(m.receita_item), 2)
       ELSE NULL END                               AS mc_percentual
FROM core.v_margem_item m
JOIN core.empresa e ON e.id = m.empresa_id
WHERE m.situacao NOT IN ('cancelado')
GROUP BY m.empresa_id, e.apelido, m.canal, m.produto_id, m.sku,
         m.produto_descricao, m.marca,
         (m.data_pedido AT TIME ZONE 'America/Sao_Paulo')::date;

-- TACOS por empresa/canal/dia: gasto de Ads sobre o faturamento total.
CREATE OR REPLACE VIEW core.v_tacos_diario AS
SELECT
  cc.empresa_id,
  cc.canal,
  a.dia,
  SUM(a.gasto)::numeric(14,2)             AS ads_gasto,
  SUM(a.receita_atribuida)::numeric(14,2) AS ads_receita_atribuida
FROM core.ads_gasto_diario a
JOIN core.conta_canal cc ON cc.id = a.conta_canal_id
GROUP BY cc.empresa_id, cc.canal, a.dia;
