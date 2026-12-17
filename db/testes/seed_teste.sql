-- Dados 100% ficticios, apenas para validar as contas das visoes.
SET search_path = core, public;

INSERT INTO core.empresa (apelido, razao_social, cnpj, regime_tributario) VALUES
  ('ATUAL','ATUAL COMERCIO VAREJISTA E ARTIGOS DO VESTUARIO LTDA','00000000000191','simples_nacional'),
  ('VPC','V P C COMERCIO VAREJISTA DE PRODUTOS ALIMENTICIOS LTDA','00000000000272','simples_nacional');

INSERT INTO core.fonte (codigo, descricao) VALUES
  ('csv_reports_sales','Exportacao reports_sales do marketplace'),
  ('olist_api','API do ERP Olist/Tiny'),
  ('ml_api','API do Mercado Livre');

INSERT INTO core.conta_canal (empresa_id, canal, identificador, apelido) VALUES
  (1,'mercado_livre','SELLER_ATUAL_1','ATUAL - ML'),
  (2,'mercado_livre','SELLER_VPC_1','VPC - ML');

INSERT INTO core.produto (empresa_id, sku, descricao, marca) VALUES
  (1,'IZA-BS-250','Body Splash Iza Tonelli 250ml','Iza Tonelli'),
  (1,'IZA-HID-200','Hidratante Iza Tonelli 200ml','Iza Tonelli');

INSERT INTO core.produto_custo (produto_id, vigencia_de, custo_unitario) VALUES
  (1,'2026-01-01',22.00),
  (2,'2026-01-01',15.00);

INSERT INTO core.ingestao (fonte_id, conta_canal_id, status) VALUES (1,1,'ok');

INSERT INTO core.pedido
  (empresa_id, conta_canal_id, id_externo, situacao, modalidade, data_pedido,
   valor_produtos, valor_frete_cliente, valor_total, ingestao_id)
VALUES (1,1,'2000000000000001','pago','full','2026-12-15 10:00-03',159.70,0,159.70,1);

INSERT INTO core.pedido_item
  (pedido_id, linha, produto_id, sku_informado, descricao, quantidade,
   preco_unitario, desconto, custo_unitario, custo_origem)
VALUES
  (1,1,1,'IZA-BS-250','Body Splash 250ml',2,59.90,0,22.00,'produto_custo:1'),
  (1,2,2,'IZA-HID-200','Hidratante 200ml',1,39.90,0,15.00,'produto_custo:2');

-- Comissao por item (12% Classico)
INSERT INTO core.pedido_taxa (pedido_id, pedido_item_id, tipo, descricao, valor, fonte_id) VALUES
  (1,1,'comissao','Comissao ML 12%',14.38,3),
  (1,2,'comissao','Comissao ML 12%',4.79,3);

-- Taxas do pedido, a ratear entre os itens
INSERT INTO core.pedido_taxa (pedido_id, pedido_item_id, tipo, descricao, valor, fonte_id) VALUES
  (1,NULL,'frete_vendedor','Frete Full faixa 2kg',15.05,3),
  (1,NULL,'imposto','Simples Nacional 6%',9.58,1);

-- ATENCAO: dados ficticios. Este arquivo fica FORA de db/ raiz de proposito:
-- o docker-compose executa tudo que estiver em db/ na primeira subida, e isso
-- carregaria pedidos falsos no banco de producao. Rode a mao, num banco de teste:
--   docker exec -i portal-db psql -U portal -d teste < db/testes/seed_teste.sql
