# Mapa dos módulos recebidos do colaborador

Dez especificações, ~555 KB, com código TypeScript, migrações SQL e testes
(vitest). Escritas para **Lovable + Supabase**; vamos rodar na VPS.

## Quanto cada um custa para portar

O acoplamento com Supabase é raso na maioria. O SQL é Postgres comum ("adapte
ao seu") e a lógica de negócio é TypeScript puro, que roda em qualquer lugar.
O que não vem de graça: Supabase Auth, as políticas de RLS e as Edge Functions
em Deno — que na VPS viram serviço Node e `systemd timer` (mais barato e mais
previsível, porém é trabalho nosso).

| Módulo | Conteúdo | Porte | Ordem sugerida |
|---|---|---|---|
| `PRECIFICADOR-COMPLETO` | Tabelas de tarifa ML/Shopee/TikTok, cálculo por regime tributário, testes | Baixo — TypeScript puro | **Reaproveitar já** no módulo de margem |
| `erp-estoque-multiempresa-wms` | Os 3 números do estoque, livro-razão, rateio entre CNPJs, WMS com bipagem | Baixo — só regras, sem código | **2º módulo** |
| `PLANILHA-GERENTE-KAM-SHOPEE` | Motor de margem Shopee, leitura/escrita de .xlsx | Baixo | Depois do estoque |
| `SHOPEE-FULL-ABASTECIMENTO` | ABC, cobertura, recomendação de envio | Médio — 4 Edge Functions | Junto com cobertura de estoque |
| `PAINEL-DIFAL` | Devido × cobrado pelo canal × em aberto, leitura de guia e ZIP do ML | Médio | Após conciliação |
| `07-ofertas-relampago` | Motor de escolha de flash sale com trava de margem | Médio | Após precificação |
| `03-devolucoes-e-quebras` | Agregação, ranking, fotos do ML por proxy | Médio | Após conciliação |
| `simulador-custo-importacao` | Três visões de custo, cubagem, contêiner | Baixo — sem código | Quando a importação sair do papel |
| `ZE-DO-ADS` | Especialista em ML Ads: framework de decisão e motor de regras | Nenhum — é prompt, não código | Pode usar hoje, fora do sistema |
| `CENTRAL-DO-ESCRITORIO-COMPLETO` | IA de atendimento, Central de Ações, agentes autônomos | **Alto** — 33 Edge Functions, Deno, RLS | **Por último** |

## Por que a Central do Escritório fica por último

É o módulo que você mais quer (agentes que respondem perguntas e fazem
promoções) e o único que **escreve** nos canais. A arquitetura da base de
conhecimento é explícita: começar por leitura, reconciliação e dados
confiáveis antes de qualquer ação de escrita. Um agente que responde cliente
com dado errado custa reputação em marketplace, que é caro de recuperar.

Ele também é o mais caro de portar — é onde está quase todo o acoplamento com
Supabase do pacote inteiro.

## O que NÃO veio nos módulos

Nenhum dos dez é "vendas e margem por CNPJ", o módulo que abre o projeto. O
`PRECIFICADOR` calcula margem **para a frente** (que preço cobrar); o que falta
é margem **para trás** (o que a venda realmente deu). É o que o `db/` deste
repositório implementa, reaproveitando as tabelas de tarifa dele.
