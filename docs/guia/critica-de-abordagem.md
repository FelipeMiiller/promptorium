# Crítica de abordagem

Nos momentos em que você escolhe um caminho, uma IA lê as opções, o código do projeto e uma base de princípios, e diz o que cada opção custa: **OK**, **ATENÇÃO** ou **GRAVE**, com prós, riscos e os princípios citados. Ela só aconselha: nunca escolhe por você, nunca bloqueia uma tecla e nunca grava arquivos (lê o repositório em somente leitura, com orçamento curto).

## Onde aparece

- **Modal de decisão da etapa**: um selo em cada opção e a aba **Crítica** ao lado de "Como a etapa fica". As teclas 1–4 continuam valendo enquanto a crítica é gerada. Em Compilar, **Enviar a crítica ao agente** vem desligado: a crítica fica só no resumo.
- **Decisões da spec**: a **Leitura geral da abordagem** no topo, selos na sugestão da spec e nas alternativas de cada pergunta em aberto. Uma decisão já tomada é criticada só a pedido.
- **Mini planejamento** da nova spec: selos dentro do bloco de cada pergunta.
- **Plano antes de executar**: no diálogo **Executar spec**, uma leitura do plano e um selo por etapa. Uma etapa grave não desabilita **Executar**.

Clique num selo para abrir o painel da opção. **Criticar de novo** roda outra vez; enquanto gera, **Parar** cancela. Se falhar, aparece o motivo e **Tentar de novo**, e o gate segue como antes.

## Modos por gate

Em **Projeto › Configuração › Crítica de abordagem**, cada gate tem um modo:

- **Automático**: roda ao abrir o gate.
- **Botão**: mostra **Criticar abordagem** com a estimativa de tokens.
- **Desligado**: o gate fica como era antes da crítica.

A mesma entrada (opções, plano, texto da spec e base) não roda duas vezes: a crítica guardada volta na hora, inclusive depois de reiniciar o app. **Consumo neste projeto · 7 dias** mostra quantas críticas rodaram e os tokens.

## Base de princípios

- **Base do app**: resumos próprios, em português, de Clean Architecture (CA-), SOLID (SOLID-), DDD (DDD-) e Testabilidade e simplicidade (TS-). Cada tema liga e desliga; **Ver** abre o texto.
- **Base do projeto**: os `.md` de `docs/arquitetura/` e o `AGENTS.md`. **Criar docs/arquitetura/** cria a pasta com um modelo. Princípios com ID (`PRJ-01`) aparecem citados com a etiqueta *projeto*.
- **O projeto manda**: quando um princípio do projeto discorda da base do app, a crítica segue o projeto e marca o princípio do app como "não se aplica".
- Sem base do projeto, o painel avisa **Só a base do app** com o link **Configurar a base**.

## Riscos viram registros

Cada risco tem **Registrar como débito** e **Registrar como decisão pendente**. O diálogo já vem preenchido com o texto do risco, a opção e o princípio; ao salvar, o risco mostra o ID (`→ DT-03`, `→ DP-02`).

## Provedor e modelo

Por padrão a crítica usa o Claude Code com sonnet e esforço low. Para trocar, use **Configurações › Modelo e consumo**: o modelo na linha **Crítica de abordagem** e o provedor em **Provedor por tipo › Crítica de abordagem**.
