# Testabilidade e simplicidade

Tema da base do app do Promptorium. Resumos escritos pelo projeto, em português, para a crítica de abordagem citar por ID. Cada princípio traz o que diz, os sinais de violação, quando não se aplica e uma pergunta de checagem.

## TS-01 · YAGNI: não construa o que ninguém pediu

**O que diz:** só se constrói o que a necessidade atual exige. Generalizações, configurações e extensões "para o futuro" esperam o futuro chegar.

**Sinais de violação:** parâmetros e opções que nenhum chamador usa; uma abstração com uma única implementação "para quando vier a segunda"; código morto de recurso cancelado.

**Quando não se aplica:** decisões caras de reverter (formato de dados persistido, API pública, migração de banco) merecem algum cuidado antecipado.

**Pergunta de checagem:** existe hoje um caso real que precisa disso?

## TS-02 · Teste como sinal de design

**O que diz:** quando algo é difícil de testar, o problema costuma ser o desenho: dependências escondidas, responsabilidades misturadas ou efeitos colaterais no meio da regra.

**Sinais de violação:** para testar uma regra é preciso montar a tela, o banco ou a rede; muitos mocks para um único caso; testes que quebram a cada refatoração interna.

**Quando não se aplica:** código de cola fino entre bibliotecas, ou comportamento visual que se verifica melhor olhando ou por um teste ponta a ponta.

**Pergunta de checagem:** consigo testar essa regra com uma chamada de função e dados simples?

## TS-03 · KISS: a solução mais simples que resolve

**O que diz:** entre duas soluções que atendem, fica a mais simples de ler e mudar. Esperteza é custo para quem vem depois.

**Sinais de violação:** padrões de projeto empilhados para um problema pequeno; metaprogramação onde um `if` resolveria; ninguém além do autor entende o fluxo.

**Quando não se aplica:** quando a solução simples não atende a um requisito real de desempenho, segurança ou concorrência.

**Pergunta de checagem:** uma pessoa nova entenderia isso em cinco minutos?

## TS-04 · Efeitos nas bordas, lógica pura no meio

**O que diz:** cálculo e decisão ficam em funções puras; leitura de disco, rede, relógio e aleatoriedade ficam nas bordas e são injetados.

**Sinais de violação:** `DateTime.now()` ou leitura de arquivo no meio de uma regra; o mesmo teste passa ou falha conforme o horário.

**Quando não se aplica:** scripts curtos e pontos de integração cujo único papel é o efeito.

**Pergunta de checagem:** essa função devolve sempre o mesmo resultado para a mesma entrada?

## TS-05 · Testar comportamento, não implementação

**O que diz:** testes verificam o que o código promete (entradas e saídas, estados visíveis), não como ele faz por dentro.

**Sinais de violação:** testes que verificam a ordem de chamadas privadas; refatorar sem mudar comportamento quebra dezenas de testes.

**Quando não se aplica:** quando a interação é o próprio comportamento (enviar exatamente um e-mail, não chamar a API duas vezes).

**Pergunta de checagem:** se eu reescrever o interior sem mudar o resultado, os testes continuam verdes?

## TS-06 · Passos pequenos e reversíveis

**O que diz:** mudanças entram em incrementos pequenos, cada um funcionando e fácil de desfazer, em vez de um grande salto.

**Sinais de violação:** uma etapa que mexe em dezenas de arquivos de áreas diferentes; migração sem caminho de volta; recurso que só funciona quando tudo estiver pronto.

**Quando não se aplica:** mudanças atômicas por natureza (renomear um símbolo em todo o código com ferramenta) ou correções urgentes de uma linha.

**Pergunta de checagem:** se essa etapa der errado, consigo voltar sem perder o resto?

## TS-07 · Falhar cedo e de forma visível

**O que diz:** dados inválidos são rejeitados na entrada, com mensagem clara, em vez de se propagarem até causar um erro distante e confuso.

**Sinais de violação:** `catch` vazio; valores nulos ou padrão engolindo erros; um problema só aparece três telas depois.

**Quando não se aplica:** caminhos em que degradar com elegância é o requisito (um recurso opcional indisponível não deve derrubar o app), desde que a falha fique registrada.

**Pergunta de checagem:** se isso falhar, a pessoa ou o log vai saber onde e por quê?
