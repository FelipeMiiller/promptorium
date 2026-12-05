# Clean Architecture

Tema da base do app do Promptorium. Resumos escritos pelo projeto, em português, para a crítica de abordagem citar por ID. Cada princípio traz o que diz, os sinais de violação, quando não se aplica e uma pergunta de checagem.

## CA-01 · Regra de dependência

**O que diz:** o código depende sempre para dentro. Regras de negócio não conhecem tela, banco, rede nem framework; quem está nas bordas conhece o núcleo, nunca o contrário.

**Sinais de violação:** um widget ou controller chama o banco ou a API direto; uma entidade importa pacote de UI ou de persistência; uma regra só roda com o framework de pé.

**Quando não se aplica:** scripts descartáveis, protótipos de uma tarde e telas que só exibem dados sem regra nenhuma. Criar camadas para um CRUD trivial é custo sem retorno.

**Pergunta de checagem:** se eu trocar a tela ou o banco, a regra de negócio precisa mudar?

## CA-02 · Casos de uso explícitos

**O que diz:** cada ação que o sistema oferece (calcular frete, fechar pedido) vive num lugar com nome próprio, que orquestra entidades e portas. A intenção do sistema fica legível pela lista de casos de uso.

**Sinais de violação:** a mesma regra espalhada em vários handlers; um serviço "faz-tudo" com dezenas de métodos sem relação; não dá para dizer onde mora uma ação sem procurar.

**Quando não se aplica:** quando a ação é uma consulta direta sem regra, ou quando o projeto já organiza as ações de outro jeito igualmente claro (por exemplo, notifiers por funcionalidade).

**Pergunta de checagem:** consigo apontar um único lugar onde essa ação acontece e testá-lo sozinho?

## CA-03 · Entidades sem detalhes de infraestrutura

**O que diz:** as entidades guardam as regras mais estáveis do negócio e não sabem como são salvas, serializadas ou mostradas.

**Sinais de violação:** anotações de ORM ou de JSON decidindo a forma da entidade; campos que só existem por causa da tela; validação de negócio dentro do mapeamento do banco.

**Quando não se aplica:** modelos que são só transporte de dados (DTOs) ou apps pequenos em que o modelo do banco é o próprio domínio e não há regra relevante.

**Pergunta de checagem:** essa entidade continuaria fazendo sentido se o banco fosse outro?

## CA-04 · Portas e adaptadores

**O que diz:** o núcleo declara interfaces (portas) do que precisa do mundo de fora; as bordas implementam essas interfaces (adaptadores). Assim o núcleo é testado com implementações falsas.

**Sinais de violação:** o caso de uso instancia o cliente HTTP ou o repositório concreto; os testes precisam de banco real ou rede para exercitar uma regra.

**Quando não se aplica:** dependências estáveis e sem efeito colateral (bibliotecas de data, matemática) não precisam de porta. Uma interface com uma única implementação e sem teste que a troque é peso morto.

**Pergunta de checagem:** consigo rodar essa regra num teste trocando a dependência externa por uma falsa?

## CA-05 · Fronteiras atravessadas por dados simples

**O que diz:** o que cruza uma fronteira entre camadas são dados simples, não objetos da camada de lá. A tela não recebe a linha do banco; o banco não recebe o estado da tela.

**Sinais de violação:** objetos do ORM chegando ao widget; o estado de UI sendo passado ao repositório; mudar uma coluna quebra a tela.

**Quando não se aplica:** quando as duas pontas são a mesma camada, ou quando o tipo é um valor imutável e estável compartilhado de propósito.

**Pergunta de checagem:** uma mudança na tabela obriga a mexer na tela?

## CA-06 · Framework na borda

**O que diz:** o framework é um detalhe que a aplicação usa, não o esqueleto que a define. Regras ficam em código comum, fácil de chamar fora dele.

**Sinais de violação:** regra de negócio dentro de `build`, de um callback de rota ou de um provider que só existe com a árvore de widgets; testar uma regra exige montar a tela.

**Quando não se aplica:** comportamento que é do próprio framework (animação, foco, layout) pertence a ele. Abstrair o framework inteiro raramente compensa.

**Pergunta de checagem:** essa lógica continuaria funcionando se eu a chamasse de um teste puro, sem framework?

## CA-07 · Organizar por funcionalidade

**O que diz:** a estrutura de pastas conta o que o sistema faz (pedidos, frete, pagamentos) antes de contar a tecnologia (controllers, models, services).

**Sinais de violação:** uma mudança de uma funcionalidade toca cinco pastas técnicas distantes; não dá para apagar uma funcionalidade sem caçar arquivos.

**Quando não se aplica:** projetos minúsculos, ou código realmente transversal (tema, utilidades, cliente de banco) que serve a todas as funcionalidades.

**Pergunta de checagem:** para entender essa funcionalidade, quantas pastas preciso abrir?

## CA-08 · Decisões adiáveis

**O que diz:** uma boa arquitetura deixa decisões caras (qual banco, qual provedor, qual fila) para quando houver informação, sem travar o resto do trabalho.

**Sinais de violação:** a escolha de uma tecnologia contamina todas as camadas antes de ser necessária; trocar um fornecedor exige reescrever regras.

**Quando não se aplica:** quando a decisão já está tomada e é estável, ou quando adiar custa mais que decidir (um protótipo que precisa ir ao ar hoje).

**Pergunta de checagem:** se essa escolha se mostrar errada, quanto código muda?
