# DDD

Tema da base do app do Promptorium. Resumos escritos pelo projeto, em português, para a crítica de abordagem citar por ID. Cada princípio traz o que diz, os sinais de violação, quando não se aplica e uma pergunta de checagem.

## DDD-01 · Linguagem ubíqua

**O que diz:** o código usa as mesmas palavras que as pessoas do negócio usam, com o mesmo sentido. Uma palavra nova no domínio vira um nome no código, e vice-versa.

**Sinais de violação:** a equipe fala "pedido" e o código diz `Order`, `Purchase` e `Cart` para a mesma coisa; tradução mental a cada conversa.

**Quando não se aplica:** partes puramente técnicas (cache, fila, cliente HTTP) não têm vocabulário de negócio e podem usar o técnico.

**Pergunta de checagem:** uma pessoa do negócio reconheceria esses nomes?

## DDD-02 · Contextos delimitados

**O que diz:** um mesmo termo pode ter sentidos diferentes em partes diferentes do sistema. Cada contexto tem seu modelo e suas regras, com fronteiras explícitas.

**Sinais de violação:** um modelo gigante de "Cliente" que serve a cobrança, entrega e marketing com campos que só uma área usa; mudanças de uma área quebram outra.

**Quando não se aplica:** sistemas pequenos com um só contexto. Dividir cedo demais cria tradução e duplicação sem ganho.

**Pergunta de checagem:** esse termo significa a mesma coisa para todas as partes que o usam?

## DDD-03 · Agregados protegem invariantes

**O que diz:** um agregado é um grupo de objetos alterado junto, por uma raiz, que garante as regras que sempre precisam valer (o total do pedido bate com os itens).

**Sinais de violação:** código externo altera itens internos direto; invariantes checadas em vários lugares diferentes; estados inválidos chegam ao banco.

**Quando não se aplica:** dados sem regra entre si, ou leituras e relatórios, que podem consultar o que precisarem sem passar pela raiz.

**Pergunta de checagem:** existe um único ponto que garante que esse conjunto nunca fica inválido?

## DDD-04 · Objetos de valor

**O que diz:** conceitos definidos pelo que valem, não por identidade (dinheiro, CEP, intervalo de datas), viram tipos imutáveis com suas próprias validações e operações.

**Sinais de violação:** `String` para CEP e `double` para dinheiro espalhados; a mesma validação de formato repetida; somar valores de moedas diferentes sem aviso.

**Quando não se aplica:** quando o valor não tem regra nem operação própria; envolver todo texto num tipo vira burocracia.

**Pergunta de checagem:** esse dado tem regras de formato ou operações que se repetem pelo código?

## DDD-05 · Entidades têm identidade e ciclo de vida

**O que diz:** uma entidade continua a mesma ao longo do tempo mesmo mudando de atributos; o que a define é o identificador e as transições válidas de estado.

**Sinais de violação:** comparar entidades por todos os campos; status alterado de qualquer lugar sem regra de transição; estados impossíveis representáveis.

**Quando não se aplica:** registros imutáveis de evento ou de log, que não mudam depois de criados.

**Pergunta de checagem:** quais transições de estado são válidas e onde elas são garantidas?

## DDD-06 · Serviços de domínio para regras sem dono

**O que diz:** uma regra que envolve várias entidades e não pertence naturalmente a nenhuma vive num serviço de domínio sem estado, com nome do negócio.

**Sinais de violação:** regra de negócio parada num controller ou repositório; entidade inchada com lógica que trata de outras entidades.

**Quando não se aplica:** quando a regra cabe numa entidade ou num objeto de valor; serviço demais deixa o modelo anêmico.

**Pergunta de checagem:** essa regra tem um dono natural entre as entidades?

## DDD-07 · Eventos de domínio

**O que diz:** fatos relevantes do negócio ("pedido pago") viram eventos com nome no passado, que outras partes escutam sem que a origem precise conhecê-las.

**Sinais de violação:** um método de domínio chama diretamente e-mail, estoque e relatório; acrescentar uma reação exige mexer na origem.

**Quando não se aplica:** fluxos simples e síncronos em que só há uma reação e ela é parte da mesma transação; eventos aí só escondem o fluxo.

**Pergunta de checagem:** quem reage a esse fato precisa estar acoplado a quem o produz?

## DDD-08 · Camada anticorrupção

**O que diz:** ao integrar com um sistema externo ou legado, um tradutor converte o modelo de lá para o de cá, para o vocabulário alheio não vazar para o domínio.

**Sinais de violação:** campos e códigos da API de terceiros espalhados pelo domínio; uma mudança no fornecedor obriga a mexer em regras.

**Quando não se aplica:** quando o modelo externo é estável, simples e coincide com o seu, ou quando a integração é pontual e isolada num só lugar.

**Pergunta de checagem:** se esse fornecedor mudar o formato, quanto do meu domínio muda?
