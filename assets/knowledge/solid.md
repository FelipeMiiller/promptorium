# SOLID e design de código

Tema da base do app do Promptorium. Resumos escritos pelo projeto, em português, para a crítica de abordagem citar por ID. Cada princípio traz o que diz, os sinais de violação, quando não se aplica e uma pergunta de checagem.

## SOLID-S · Responsabilidade única

**O que diz:** um módulo deve ter um só motivo para mudar, ou seja, responder a um só tipo de necessidade (regra, formato, armazenamento).

**Sinais de violação:** a mesma classe lê do banco, calcula e formata texto; mudanças de áreas diferentes sempre caem no mesmo arquivo; o nome precisa de "e" para descrever o que faz.

**Quando não se aplica:** funções pequenas e coesas não precisam ser picadas. Separar três linhas em três classes troca clareza por cerimônia.

**Pergunta de checagem:** quem pediria uma mudança nesse módulo, e é sempre a mesma pessoa ou área?

## SOLID-O · Aberto para extensão, fechado para modificação

**O que diz:** acrescentar um caso novo deve ser possível adicionando código, sem reabrir e arriscar o que já funciona.

**Sinais de violação:** cada tipo novo exige mais um `if` ou `case` em vários lugares; um `switch` sobre o mesmo enum repetido pelo código.

**Quando não se aplica:** quando a variação é improvável ou o conjunto é fechado (um `switch` exaustivo sobre um enum selado é claro e o compilador avisa do caso esquecido).

**Pergunta de checagem:** para acrescentar a próxima variante, quantos arquivos existentes preciso editar?

## SOLID-L · Substituição de Liskov

**O que diz:** quem usa um tipo base deve poder receber qualquer subtipo sem surpresa: mesmas promessas, nenhuma exigência a mais.

**Sinais de violação:** subclasse que lança "não suportado" num método herdado; código que testa o tipo concreto antes de chamar; sobrescrita que ignora o contrato.

**Quando não se aplica:** quando não há hierarquia, ou quando a herança é só reaproveitamento interno sem polimorfismo exposto (prefira composição nesse caso).

**Pergunta de checagem:** todo lugar que usa o tipo base funciona igual com esse subtipo?

## SOLID-I · Segregação de interfaces

**O que diz:** quem depende de uma interface só deve enxergar o que usa. Interfaces grandes forçam dependências e implementações vazias.

**Sinais de violação:** implementações com métodos vazios ou que lançam erro; um teste falso precisa implementar vinte métodos para exercitar um.

**Quando não se aplica:** interfaces pequenas e coesas já atendem; quebrar uma interface com três métodos usados juntos só espalha o conceito.

**Pergunta de checagem:** quem consome essa interface usa a maior parte dela?

## SOLID-D · Inversão de dependência

**O que diz:** módulos de política (regras) não dependem de módulos de detalhe (banco, rede); os dois dependem de abstrações, e a abstração pertence a quem tem a política.

**Sinais de violação:** a regra cria o repositório concreto com `new`; o pacote de domínio importa o de infraestrutura; impossível testar sem o recurso real.

**Quando não se aplica:** dependências estáveis e puras, ou o ponto de composição do app (o `main`, os providers raiz), que é justamente onde o concreto é escolhido.

**Pergunta de checagem:** a interface que a regra usa foi desenhada pela regra ou copiada do detalhe?

## SOLID-C · Composição antes de herança

**O que diz:** combinar objetos pequenos costuma ser mais flexível que herdar comportamento. Herança amarra o filho aos detalhes do pai.

**Sinais de violação:** hierarquias com mais de dois níveis; subclasses que sobrescrevem quase tudo; mudar a classe base quebra filhos distantes.

**Quando não se aplica:** quando o framework pede herança (widgets, testes) ou quando a relação "é um" é real e estável.

**Pergunta de checagem:** essa herança existe para reaproveitar código ou porque o filho é de fato um tipo do pai?

## SOLID-DRY · Uma fonte para cada conhecimento

**O que diz:** cada regra ou fato do sistema deve ter um lugar de verdade. Duplicar conhecimento faz as cópias divergirem.

**Sinais de violação:** a mesma validação escrita em dois lugares que já discordam; constantes mágicas repetidas; corrigir um bug exige caçar as cópias.

**Quando não se aplica:** código parecido que representa conhecimentos diferentes e vai evoluir separado. Unificar por semelhança visual cria acoplamento falso.

**Pergunta de checagem:** se essa regra mudar amanhã, em quantos lugares preciso mexer?

## SOLID-LD · Fale só com os vizinhos

**O que diz:** um objeto conversa com seus colaboradores diretos, sem navegar pela estrutura interna de outros (`a.b().c().d()`).

**Sinais de violação:** cadeias longas de acesso; mudar a estrutura interna de um objeto quebra quem está longe dele.

**Quando não se aplica:** APIs fluentes, construtores de consulta e acesso a dados simples (records, JSON) são cadeias por desenho, não acoplamento.

**Pergunta de checagem:** quem chama precisa saber como o objeto é montado por dentro?

## SOLID-N · Nomes que dizem a intenção

**O que diz:** nomes de funções, tipos e variáveis contam o porquê e o quê, na língua do domínio, para o código se explicar sem comentário.

**Sinais de violação:** `data`, `manager`, `helper`, `process` sem contexto; abreviações que só o autor entende; comentário para explicar o que o nome deveria dizer.

**Quando não se aplica:** variáveis de laço curtas e convenções consagradas da linguagem (`i`, `e`, `ctx`) são claras no seu escopo.

**Pergunta de checagem:** alguém novo entende o que isso faz só pelo nome?
