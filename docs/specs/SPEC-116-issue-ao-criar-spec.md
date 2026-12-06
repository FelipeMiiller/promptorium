---
id: SPEC-116
status: rascunho
versao: 0.30.0
tipo: recurso
issue: 473
depende-de: []
---

# Issue ao criar a spec, no GitHub ou no GitLab

[Issue #473](https://github.com/mayroncachina/promptorium/issues/473)

## Objetivo

Quando a pessoa cria uma spec, o Promptorium pode abrir a issue dela sozinho, no GitHub ou no GitLab, conforme o projeto configurar. A issue segue o formato que o projeto já usa à mão: resumo, link do arquivo da spec, requisitos agrupados, decisões e perguntas em aberto, tarefas e a seção `## Telas`, no milestone da versão e com as labels do projeto. Quando a spec muda, o app pode atualizar o corpo.

Hoje a issue é um passo manual. A SPEC-074 deu o botão "Criar issue", mas só para o GitHub, e ele cria a issue com o objetivo e um checklist, sem milestone e sem telas. Na prática, quem cuida do projeto abre a issue à mão depois de cada spec, põe o milestone, commita os PNGs do mock, cola as URLs fixadas no SHA e volta para trocar a seção `## Telas` quando o mock muda. No GitLab, nada disso existe no app: importar issues, `Closes #N` e o estado da issue dependem do `gh`.

As telas não podem depender de uma ferramenta nem de um agente. Hoje o desenho nasce no canvas do Claude Design (que desde o fim do site separado, em 14/12/2026, vive no Claude como artefato), mas a tela final também pode ser feita pelo Claude Code, pelo Codex, por outro agente ou por uma pessoa, e muitas vezes isso acontece depois que a issue já existe. Por isso o que vale para a issue é o que está no repositório, em `docs/mockups/spec-NNN/`: PNGs, as telas HTML do Protótipo do próprio app (SPEC-022) e HTMLs de qualquer origem. O app transforma cada HTML num PNG para a issue e acrescenta as telas quando elas chegam.

### Exemplo

> Num projeto do GitLab com `issues.criar-ao-criar-spec: perguntar`, a pessoa termina a Nova spec "Tecla de raiz quadrada" (`versao: 0.4.0`). No rodapé, a caixa "Criar issue no GitLab · milestone 0.4.0 · labels spec, enhancement" já vem marcada. Ela clica em Criar. A spec SPEC-003 é gravada, o app roda `glab issue create`, cria o milestone 0.4.0 que ainda não existia e grava `issue: 12` no frontmatter. O selo "#12" aparece no cabeçalho. Dias depois, ela refina os requisitos. Com `issues.atualizar-corpo: true`, o app troca o corpo da issue #12 pelo texto novo e deixa um comentário "Spec atualizada: R3 e R5 mudaram".

## Requisitos

### Hospedagem

- R1 · **Um cliente de issues por hospedagem.** As operações de issue da SPEC-074 (criar, importar, ler o estado, editar o corpo e comentar) passam a ter duas implementações: GitHub pelo `gh` e GitLab pelo `glab`. A hospedagem vem do mesmo diagnóstico do Review (`review_host.dart`), inclusive `hospedagem: {host, tipo}` no `config.yml` para instância própria.
- R2 · **Paridade no GitLab.** Tudo o que a SPEC-074 faz no GitHub passa a funcionar no GitLab:
  - "Importar issues" na Bandeja;
  - "Criar issue" no cabeçalho e no menu do card;
  - `Closes #N` no MR (o GitLab fecha a issue no merge para a branch padrão). Hoje o app ainda não cria MR no GitLab (DT-55): a linha do `Closes #N` já serve às duas hospedagens e entra no MR quando o DT-55 sair; até lá, um MR feito à mão com `Closes #N` fecha a issue do mesmo jeito;
  - a conferência das issues fechadas;
  - o comentário de andamento opt-in.
- R3 · **Sem hospedagem, nada quebra.** Sem remote, com o `glab` ou o `gh` ausente ou sem login, a criação automática não roda, e a spec é criada normalmente. Um aviso discreto diz o motivo e oferece "Como instalar" ou "Fazer login", com o mesmo texto do diagnóstico do Review. O `IssueProblem.gitlab` ("Issues do GitLab ainda não") deixa de existir.

### Criar ao criar a spec

- R4 · **Modo por projeto.** `issues.criar-ao-criar-spec` no `config.yml` aceita `automatico`, `perguntar` ou `desligado`. O padrão é `perguntar`. A Configuração do projeto mostra a opção na seção Issues.
- R5 · **Na Nova spec.**
  - Em `perguntar`, o rodapé da Nova spec ganha a caixa "Criar issue no GitHub|GitLab", marcada, com o resumo do que a issue vai levar (milestone e labels). A caixa lembra a última escolha do projeto.
  - Em `automatico`, não há caixa: o rodapé mostra só a linha do resumo.
  - Em `desligado`, nada muda em relação a hoje.
  - Vale para todos os caminhos que criam spec: Nova spec, spec de ideia, spec de print (SPEC-083) e spec importada não conta (já tem `issue:`).
- R6 · **Ordem e falha.** A spec é gravada primeiro. A issue é criada depois, em segundo plano, e só então `issue: N` entra no frontmatter (como na SPEC-074 R11). Se a criação falhar, a spec fica sem `issue:` e um aviso no cabeçalho oferece "Tentar de novo" e "Criar issue" com o texto do erro. A criação da spec nunca espera nem falha por causa da issue.

### O que a issue leva

- R7 · **Corpo no formato do projeto.** O corpo é montado da spec, nesta ordem:
  - o primeiro parágrafo do Objetivo;
  - `Arquivo:` com o link do arquivo da spec no repositório (na branch da spec enquanto ela não chegou à branch padrão; depois, na branch padrão, R13);
  - `Canvas:` com o link do canvas do Claude Design, quando a spec o cita (o "Mock" da seção `## Design`);
  - `## Requisitos`, com os grupos `###` da spec e a faixa de IDs de cada um (ex.: "**Gates (R11–R16):** …"), em vez de um checklist item por item;
  - `## Decisões` com as decididas em uma linha cada, e `## Perguntas em aberto` quando houver;
  - `## Tarefas` com T1…Tn em uma linha cada;
  - `## Telas` (R10).

  O texto vem do arquivo, sem IA. Uma seção vazia na spec não aparece na issue.

  > **Nota (T6, 06/12):** o link `Arquivo:` só vale se o arquivo estiver no remote. Por isso, ao criar a issue (Nova spec, "Tentar de novo" e "Criar issue" manual), com `issues.commitar-telas: true` e fora da branch padrão, o app commita só o arquivo da spec na branch atual ("docs(spec): SPEC-NNN para a issue", trailer `Promptorium-Agente: app · SPEC-NNN R7`) e faz push antes de montar o corpo. Nenhum outro arquivo entra no commit, e na `main`/`master`/branch padrão o app nunca commita. Sem o commit (opção desligada, branch padrão ou push que falhou), `Arquivo:` sai como caminho em texto, e a sincronização troca pelo link quando o arquivo chega ao remote, a menos que o corpo tenha sido editado à mão. A Nova spec ganhou o campo **Versão** (próxima minor do projeto), que vira o `versao:` e, por R8, o milestone.
- R8 · **Milestone da versão.** Com `issues.milestone-da-versao: true` (padrão), a issue vai para o milestone com o nome do `versao:` da spec. Se ele não existir, o app o cria. Spec sem `versao:` fica sem milestone.
- R9 · **Labels.** `issues.labels` (lista) no `config.yml`, padrão `[enhancement]`. O `tipo:` da spec pode trocar a label (`correcao` → `bug`, por `issues.labels-por-tipo`). Uma label que não existe no repositório é criada. A Configuração do projeto edita as listas.
- R10 · **Telas, de qualquer ferramenta ou agente.** O app não olha quem fez a tela: vale qualquer arquivo que chegou à pasta, por commit de um agente, do Protótipo ou de uma pessoa. Com `issues.telas: true` (padrão):
  - **Quais:** as imagens e links da seção `## Telas` da spec, na ordem dela. Sem essa seção, os arquivos do primeiro nível de `docs/mockups/spec-NNN/` (`.png`, `.jpg`, `.webp`, `.html`), em ordem de nome. Subpastas (`canvas/`, `app/`, `e2e/`) só entram se a seção `## Telas` as citar.
  - **PNG e JPG:** entram com a URL fixada no SHA do commit (`github.com/…/blob/<sha>/…?raw=true` ou `gitlab…/-/raw/<sha>/…`), com o título da tela em negrito acima.
  - **HTML:** o app o renderiza com o Chrome headless do Protótipo (SPEC-022 R4), a 1440×900, carregando CSS e imagens relativos da mesma pasta. O PNG vai para `docs/mockups/spec-NNN/telas/<nome>.png` e entra na issue como imagem, com o link "ver o HTML" para o arquivo-fonte no mesmo SHA. Telas do Protótipo usam o rótulo dele ("R1 · Lista de prompts · B").
  - **Commit:** os PNGs gerados são commitados na branch da spec ("docs(spec): SPEC-NNN telas para a issue") e enviados ao remote antes de entrar na issue, porque a URL precisa do SHA. Com `issues.commitar-telas: false`, o app não commita: só entram as imagens que já estão no remote, e o aviso diz quantas ficaram de fora.
  - **Sem navegador:** os HTMLs entram só como link, com o aviso "Instale o Chrome ou o Chromium para as telas virarem imagem" (o mesmo da SPEC-022 R5).
  - Ao trocar as telas, a seção `## Telas` da issue é substituída, nunca duplicada.

### Spec atualizada

- R11 · **Atualizar o corpo, com opt-in.** Com `issues.atualizar-corpo: true` (padrão `false`), quando o arquivo de uma spec ligada ou a pasta `docs/mockups/spec-NNN/` muda e é salvo pelo app ou commitado, o app refaz o corpo (R7, R10) e o atualiza. Se o corpo da issue foi editado à mão depois da última atualização do app, ele não sobrescreve: comenta "A spec mudou; o corpo da issue foi editado à mão, então não foi trocado" com o resumo das mudanças. Sem o opt-in, o cabeçalho da spec ligada ganha "Atualizar a issue", que faz o mesmo sob demanda.
- R12 · **Telas que chegam depois.** A issue pode nascer sem telas. Quando arquivos novos ou trocados aparecem em `docs/mockups/spec-NNN/` (ou nos caminhos citados em `## Telas`) num commit que chegou ao remote, o app troca só a seção `## Telas` da issue e comenta "Telas atualizadas: 3 novas". Isso roda mesmo sem `atualizar-corpo`, porque não mexe no resto do corpo, e mesmo que o corpo tenha sido editado à mão.
- R13 · **Link depois do merge.** Quando a spec chega à branch padrão (o PR com `Closes #N` foi mergeado), o link `Arquivo:` e as URLs de telas passam a apontar para a branch padrão e o SHA do merge, porque a branch da spec costuma ser apagada. Isso roda mesmo sem `atualizar-corpo`, já que só troca links.
- R14 · **Resumo das mudanças.** Cada atualização deixa um comentário curto com os requisitos novos, alterados e removidos, por ID, e as telas novas ou trocadas (ex.: "Spec atualizada: R3 e R5 mudaram, R7 entrou; 2 telas novas"). Mudanças só de texto fora dos requisitos não comentam.
- R15 · **Sem excesso.** A atualização espera 2 minutos sem novas mudanças antes de rodar (salvamentos seguidos viram uma atualização só) e nunca roda mais de uma vez por minuto por spec.

### Uma spec, uma issue

- R16 · **A issue sempre nasce de uma spec.** O app só cria issue a partir de uma spec, e cada spec tem no máximo uma issue. Não há "Criar issue" solto, nem issue por tarefa (T1…Tn), nem por etapa: as filhas de uma spec pai usam a issue da pai, e os PRs filhos não levam `Closes` (já é assim no projeto). Uma issue que existe sem spec só entra no app por "Importar issues" (SPEC-074), que cria a spec dela; a ligação continua 1-1.
- R17 · **A ligação não quebra.**
  - "Criar issue" e a criação automática conferem de novo, logo antes de criar, se a spec ainda não tem `issue:`; duas criações ao mesmo tempo para a mesma spec não abrem duas issues (exclusivo, como a SPEC-074 R4).
  - Se a criação deu certo na hospedagem mas o `issue: N` não pôde ser gravado (arquivo sumiu, conflito), o app não cria outra na próxima tentativa: procura a issue pelo marcador oculto `promptorium:spec SPEC-NNN` no corpo e liga a que já existe.
  - Duas specs com o mesmo `issue: N` (ex.: uma spec copiada) viram aviso de estrutura nas duas, com "Desligar desta spec"; a sincronização (R11–R15) não roda para nenhuma das duas até resolver.
  - O app nunca troca o `issue:` de uma spec sozinho.

### Estado da issue

- R18 · **Estado detalhado.** A conferência de estado da SPEC-074 R9 (uma consulta só por workspace, ao abrir o Quadro e a cada 10 minutos) passa a trazer, além de aberta ou fechada, o motivo e quem fechou. Cada issue ligada fica num destes estados:
  - **Aberta** (inclui a reaberta, com "reaberta em 12/12" na dica).
  - **Em PR:** aberta, com um PR ou MR aberto que leva `Closes #N` ("em PR #480").
  - **Concluída por merge:** fechada por um PR ou MR mergeado ("#480 mergeado").
  - **Concluída:** fechada como concluída, sem PR (à mão ou por commit).
  - **Cancelada:** fechada como "não planejada".
  - **Duplicada:** fechada como duplicada ("duplicada de #452").
  - Mais os dois estados do app: **Criando** e **Não criada** (R6).
- R19 · **De onde vem cada estado.**
  - **GitHub:** pelo GraphQL que já existe, com `stateReason` (`COMPLETED`, `NOT_PLANNED`, `DUPLICATE`, `REOPENED`), o `closer` do último evento de fechamento (PR mergeado ou commit) e os PRs abertos que referenciam a issue para fechar.
  - **GitLab:** pelo `glab api`, com `state`, `closed_by` (os MRs que fecharam) e os MRs abertos ligados. O GitLab não guarda o motivo do fechamento: uma issue fechada sem MR é **Concluída**, a não ser que tenha uma das labels de `issues.labels-cancelada` (padrão `[wontfix, "won't fix", cancelada]`), que a marca como **Cancelada**. Duplicada vem do `/duplicate` (a nota de sistema "marked as duplicate of #N").
  - Uma consulta que falha mantém o último estado conhecido, com "conferido há 2 h" na dica.
- R20 · **Onde aparece.**
  - O selo `#N` (Bandeja, Quadro, lista e cabeçalho da Specs) ganha o ícone e o texto do estado, não só a cor: "#474 · aberta", "#474 · em PR #480", "#474 · #480 mergeado", "#474 · cancelada". A dica diz a data e quem fechou.
  - A lista da tela Specs ganha o filtro **Issue**: aberta, em PR, concluída, cancelada ou duplicada, sem issue, e não criada. A contagem de cada uma aparece no filtro.
- R21 · **Spec e issue que não combinam.** Como na SPEC-074 R9, nada se move sozinho. O app só mostra um aviso na spec quando o estado dela e o da issue não combinam:
  - issue **cancelada** ou **duplicada** com a spec ainda em andamento: "A issue foi cancelada. Arquivar a spec?";
  - spec **concluída** e issue **aberta** há mais de um dia depois do merge: "O PR não fechou a issue. Fechar #474?", que fecha como concluída;
  - issue **concluída** sem PR com a spec sem PR: "A issue foi fechada fora do app."

## Decisões

- P1 · **Disparo.** **Decidido (05/12):** configurável por projeto, com `automatico`, `perguntar` e `desligado`; padrão `perguntar`.
- P2 · **GitLab.** **Decidido (05/12):** paridade com tudo o que a SPEC-074 faz no GitHub, pelo `glab`.
- P3 · **Conteúdo.** **Decidido (05/12):** milestone da versão, labels configuráveis, telas e atualização do corpo quando a spec muda.
- P4 · **Formato do corpo.** **Decidido (05/12):** o formato das issues que o projeto já escreve à mão (R7), não o checklist da SPEC-074.
- P5 · **Telas sem depender de ferramenta ou agente.** **Decidido (05/12):** a fonte é o repositório (`docs/mockups/spec-NNN/`), com PNG ou HTML feitos pelo Claude Code, pelo Codex, por outro agente ou à mão, inclusive depois da issue criada (R10, R12). O app renderiza o HTML para PNG. O canvas do Claude Design continua sendo onde o desenho é feito e validado; a issue usa o que foi exportado para o repositório e o link do canvas.
- P6 · **Uma spec, uma issue.** **Decidido (05/12):** a issue sempre depende de uma spec, para não quebrar o 1-1 (R16, R17).
- P7 · **Milestone que não existe.** **Decidido (05/12):** o app cria o milestone (R8).
- P8 · **Corpo editado à mão.** **Decidido (05/12):** não sobrescrever; comentar o resumo das mudanças (R11). A seção `## Telas` e os links continuam sendo trocados (R12, R13).
- P9 · **Onde mora a configuração.** **Decidido (05/12):** no `config.yml`, versionado com o repositório, como o resto de `issues:`.
- P10 · **Commitar os PNGs gerados.** **Decidido (05/12):** sim, na branch da spec, para a URL fixada no SHA funcionar igual no GitHub e no GitLab (R10).
- P11 · **Estado da issue no app.** **Decidido (05/12):** sem aba nova de issues; o estado detalhado (aberta, em PR, concluída por merge, concluída, cancelada, duplicada) aparece no selo e num filtro da lista de Specs (R18–R21).

## Perguntas em aberto

Nenhuma.

## Fora do escopo

- Outras hospedagens (Bitbucket, Gitea, Azure DevOps).
- Sincronizar no sentido contrário (issue editada → spec).
- Fechar ou reabrir a issue a partir do status da spec (o fechamento continua pelo `Closes #N`).
- Projects do GitHub e boards do GitLab.
- Issues que agrupam várias specs (épicos, issues-mãe e sub-issues): continuam manuais, fora do 1-1 que o app mantém.
- Rodar o Protótipo (SPEC-022) no Codex: hoje o fluxo `prototype` só roda no Claude Code. A issue já aceita telas feitas pelo Codex em outra sessão; liberar o Protótipo no Codex fica para uma spec própria.

## Design

- **Cliente:** `lib/core/git/issue_host.dart` com a interface `IssueHostClient` (criar, listar, ler estado em lote, editar corpo, comentar, garantir milestone e labels); `gh_issues.dart` vira `GithubIssues` e entra `glab_issues.dart` com `GitlabIssues`. `issue_availability.dart` passa a escolher o cliente pela hospedagem.
- **Criação:** `issue_create.dart` ganha `createIssueForNewSpec` (modo, milestone, labels, telas) e é chamado depois do `_create()` de `lib/features/specs/new_spec_view.dart` e dos outros caminhos que criam spec.
- **Corpo:** `issueBodyFromSpec` passa a montar o formato de R7 a partir do `SpecDocument` (grupos `###`, faixas de IDs, decisões, tarefas); um marcador oculto `<!-- promptorium:spec SPEC-NNN sha=... -->` guarda o hash do último corpo gravado pelo app, para detectar edição manual (R11).
- **Telas:** `lib/features/issues/issue_screens.dart` lista as telas (seção `## Telas` ou a pasta), renderiza os HTMLs com o `PrototypeThumbnails` (SPEC-022) a 1440×900 em `docs/mockups/spec-NNN/telas/` e monta as URLs fixadas no SHA para cada hospedagem.
- **Editar o corpo:** no GitHub pelo `gh api -X PATCH repos/…/issues/N -F body=@arquivo`, porque o `gh issue edit` falha em repositórios com Projects classic; no GitLab pelo `glab issue update`.
- **Sincronização:** `lib/features/issues/issue_sync.dart`, disparado pelo salvamento da spec e pelo watcher de arquivos, com debounce (R13).
- **Configuração:** `IssuesConfig` em `lib/features/project/project_config.dart` ganha `criar-ao-criar-spec`, `milestone-da-versao`, `labels`, `labels-por-tipo`, `telas`, `commitar-telas`, `atualizar-corpo` e `labels-cancelada`; a seção Issues da Configuração do projeto mostra os campos.
- **Mock:** [canvas no Claude Design](https://claude.ai/artifact/CWe9VULNrhk3PLsu9Mrxa1) (artefato do tipo Design, no Claude) com as telas: Nova spec com a caixa (perguntar e automático), cabeçalho com a issue criando / criada / falhou, Configuração › Issues com os campos novos, a issue no GitHub e no GitLab com milestone, labels e `## Telas`, os comentários "Spec atualizada" e "Telas atualizadas", e a lista de Specs com o filtro Issue e os estados no selo. Depois de validado, os PNGs e o HTML exportado ficam em `docs/mockups/spec-116/`, e são o primeiro uso de R10.

## Telas

Do [canvas no Claude Design](https://claude.ai/artifact/CWe9VULNrhk3PLsu9Mrxa1), validado em 05/12. Cópia dos arquivos em `docs/mockups/spec-116/canvas/`.

**1 · Nova spec · caixa da issue (perguntar e automático)** (R4, R5)

![1 · Nova spec · caixa da issue (perguntar e automático)](../mockups/spec-116/1-nova-spec.png)

**2 · Cabeçalho da spec · criando, criada, falhou** (R6, R11, R17)

![2 · Cabeçalho da spec · criando, criada, falhou](../mockups/spec-116/2-cabecalho-da-spec.png)

**3 · Configuração › Issues** (R4, R8, R9, R10, R11)

![3 · Configuração › Issues](../mockups/spec-116/3-configuracao-issues.png)

**4 · A issue no GitHub** (R7–R10, R17)

![4 · A issue no GitHub](../mockups/spec-116/4-issue-no-github.png)

**5 · A issue no GitLab** (R1, R2, R7–R10)

![5 · A issue no GitLab](../mockups/spec-116/5-issue-no-gitlab.png)

**6 · Spec atualizada e telas que chegam depois** (R11–R15)

![6 · Spec atualizada e telas que chegam depois](../mockups/spec-116/6-spec-e-telas-atualizadas.png)

**7 · Lista de Specs · filtro e estado da issue** (R18–R21)

![7 · Lista de Specs · filtro e estado da issue](../mockups/spec-116/7-lista-estado-da-issue.png)

## Tarefas

- T1 · **Cliente GitLab e interface** (R1–R3): `IssueHostClient`, `GitlabIssues` pelo `glab`, diagnóstico sem o caso "GitLab ainda não", import, estado, `Closes #N` no MR e comentário. Verificar: testes dos dois clientes com `run` falso e da disponibilidade.
- T2 · **Configuração e Nova spec** (R4–R6, R16, R17): chaves novas no `config.yml`, seção Issues, caixa e resumo no rodapé, criação em segundo plano e aviso de falha. Verificar: testes do config, de widget da Nova spec nos três modos e da falha.
- T3 · **Corpo, milestone, labels e telas** (R7–R10). Verificar: testes de montagem do corpo no formato do projeto (com a SPEC-115 como fixture), da escolha das telas (seção `## Telas` e pasta), da renderização de HTML com CSS relativo, das URLs fixadas no SHA (GitHub e GitLab) e da criação de milestone e label.
- T4 · **Sincronização e estado** (R11–R15, R18–R21): os estados detalhados no GitHub e no GitLab, o selo, o filtro da lista e os avisos de divergência. Verificar: testes da leitura dos estados (GraphQL e `glab`, inclusive a label de cancelada), do filtro, das telas que chegam depois, do debounce, da detecção de edição manual, da troca de links depois do merge e do resumo por ID.
- T5 · **Ponta a ponta** no app compilado, com um repositório de teste no GitHub e outro no GitLab, e o guia de uso. Verificar: prints e relatório.

## Critérios de aceite

- [x] Em `perguntar`, a Nova spec mostra a caixa marcada; criar a spec cria a issue e grava `issue: N`.
- [x] Em `automatico`, a issue é criada sem pergunta; em `desligado`, nada muda.
- [x] Num repositório GitLab, criar, importar e o estado (inclusive fechada por MR) funcionam como no GitHub; o `Closes #N` no MR criado pelo app espera o DT-55.
- [x] A issue sai no formato do projeto (resumo, Arquivo, Requisitos por grupo, Decisões, Tarefas, Telas), no milestone da versão (criado se faltava) e com as labels do projeto.
- [x] Telas em PNG e em HTML (do Protótipo e de outra ferramenta, com CSS relativo) aparecem como imagens fixadas no SHA; o HTML tem o link "ver o HTML".
- [x] Telas commitadas depois da issue criada, por qualquer agente, entram na seção `## Telas` sem tocar no resto do corpo.
- [x] Nenhuma issue é criada sem spec; uma spec nunca ganha duas issues, nem com duas criações ao mesmo tempo ou depois de uma falha ao gravar o `issue:`.
- [x] Depois do merge, o `Arquivo:` e as telas apontam para a branch padrão.
- [x] Sem `gh`/`glab`, sem login ou sem rede, a spec é criada e o aviso oferece "Tentar de novo".
- [x] O selo e o filtro da lista distinguem aberta, em PR, concluída por merge, concluída, cancelada e duplicada, no GitHub e no GitLab; uma issue cancelada mostra o aviso na spec, sem mover nada.
- [x] Com `atualizar-corpo: true`, mudar a spec atualiza o corpo e comenta o resumo; um corpo editado à mão não é sobrescrito.

## Ponta a ponta

Teste do T5 em 05/12 com o app compilado (release, cópia do bundle, `XDG_DATA_HOME` isolado), pilotado com xdotool. Os repositórios foram `mayroncachina/promptorium-e2e` no GitHub (`gh`) e no GitLab (`glab` 1.36). Para simular falha, um `gh`/`glab` falso no `PATH` falhava enquanto existisse um arquivo de controle.

| Cenário | GitHub | GitLab |
|---|---|---|
| 1 · Configuração › Issues: selo da hospedagem, modos, milestone, labels por tipo | passou | passou depois do fix do `glab auth status` |
| 2 · Nova spec em `perguntar`: caixa marcada, "Criando a issue…", `issue: N`, título, labels, milestone criado, corpo R7 | passou | passou |
| 3 · `automatico` (resumo no rodapé, sem caixa) e `desligado` (nada) | passou | não repetido (mesma tela) |
| 4 · Falha e "Tentar de novo": aviso com o erro da CLI, retry cria uma issue só | passou depois do fix | passou |
| 5 · Telas: PNG e HTML com CSS relativo renderizado a 1440×900, URLs fixadas no SHA, "ver o HTML", telas que chegam depois | passou depois dos fixes | passou (`-/raw/<sha>/`) |
| 6 · Estados no selo, filtro "Issue" e aviso de cancelada | aberta, em PR, mergeado, concluída, cancelada, duplicada: passou | cancelada por `wontfix`, `!2 mergeado` (MR com `Closes #2`), concluída, duplicada (`/duplicate #2`), `em MR !1`: passou |
| 7 · Importar issues para a Bandeja | não repetido (SPEC-074) | passou; a issue já ligada aparece como "já importada" |
| 8 · `atualizar-corpo`: debounce de 2 min, comentário "Spec atualizada: R2 mudou, R4 entrou", corpo editado à mão não trocado ("…editado à mão, então não foi trocado") | passou (#9) | não repetido (mesmo código) |

### Bugs achados e corrigidos

- `8fe9b948`: o aviso de falha mostrava só "gh issue create falhou". Agora mostra também o que a CLI disse (ex.: `error connecting to api.github.com`).
- `64f4fbf0`: uma tela HTML commitada depois da issue entrava só como link. Agora a sincronização renderiza, commita o PNG e troca a seção `## Telas` (R12).
- `74544e58`: um HTML que já estava como link não virava imagem depois de renderizado. Agora entra como "1 trocada".
- `50faf111`: logo depois de criar a issue, o cabeçalho oferecia "Atualizar a issue" e agendava uma atualização sem motivo. O salvamento que grava `issue: N` passou a ser a base.
- `1c3cec6a` e `b28ecacf`: o selo dividia a linha com o código e cortava o estado ("#4 · duplicada d…"). Ganhou linha própria na lista de Specs e na Bandeja.
- `e8862e81`: o requisito vazio do modelo em branco saía como "- **R1:** ." na issue. Agora não entra.
- `398be6b6`: com OAuth, o `glab` 1.36 responde "Invalid token" no `auth status` mesmo logado, e o app dizia "glab não está logado". Agora o app confere com `glab api user`.
- `fe4be672`: o commit das telas levava o HTML e o PNG, mas não o CSS que o HTML carrega. O "ver o HTML" abria sem estilo. CSS, scripts e imagens relativos agora vão junto.
- `cb861339`: no GitLab, o grupo de importadas na Bandeja dizia "Das issues do GitHub". A correção foi verificada por teste, não no app.

### Telas

- GitHub:
  - [Configuração › Issues](../mockups/spec-116/e2e/e01-config-issues-github.png)
  - [caixa marcada](../mockups/spec-116/e2e/e02-criar-em-branco-caixa-marcada.png)
  - [criando](../mockups/spec-116/e2e/e03-cabecalho-criando-a-issue.png)
  - [criada](../mockups/spec-116/e2e/e04-issue-criada-selo-e-filtro.png)
  - [falhou](../mockups/spec-116/e2e/e05-falhou-tentar-de-novo.png)
  - [tentar de novo](../mockups/spec-116/e2e/e06-tentar-de-novo-cria-uma-issue.png)
  - [selo cortado (antes)](../mockups/spec-116/e2e/e08-antes-selo-cortado-na-lista.png)
  - [estados e aviso](../mockups/spec-116/e2e/e09-selos-dos-estados-e-aviso-cancelada.png)
  - [filtro](../mockups/spec-116/e2e/e10-filtro-concluida.png)
  - [HTML com CSS](../mockups/spec-116/e2e/e11-html-com-css-renderizado.png)
  - [automático](../mockups/spec-116/e2e/e12-nova-spec-automatico-resumo.png)
  - [desligado](../mockups/spec-116/e2e/e13-desligado-sem-caixa.png)
  - [sem gh](../mockups/spec-116/e2e/e14-sem-gh-aviso.png)
- GitLab:
  - [Configuração](../mockups/spec-116/e2e/e15-config-issues-gitlab.png)
  - [criada](../mockups/spec-116/e2e/e16-gitlab-issue-criada.png)
  - [falhou](../mockups/spec-116/e2e/e17-gitlab-falhou.png)
  - [estados](../mockups/spec-116/e2e/e18-gitlab-estados-no-selo.png)
  - [importar](../mockups/spec-116/e2e/e19-gitlab-importar-issues.png)
  - [HTML e CSS no commit](../mockups/spec-116/e2e/e20-gitlab-html-com-css-no-commit.png)
  - [Bandeja](../mockups/spec-116/e2e/e21-bandeja-selos-inteiros.png)

### T6 · Lacunas

Em 06/12 o T6 fechou o que o T5 deixou em aberto. Cada correção tem um commit e testes, e foi conferida no app compilado. O app rodou num Xephyr (`:99`), porque a sessão gráfica estava bloqueada, com `XDG_DATA_HOME` isolado, nos mesmos repositórios de teste.

| Lacuna | Correção | No app |
|---|---|---|
| "Criar issue" manual sem milestone nem labels | O diálogo segue o caminho da Nova spec: corpo no formato do projeto com marcador, milestone do `versao:`, labels de `labelsFor(tipo)` (todos editáveis), `ensureMilestone`/`ensureLabels` e o mesmo `createIssueForNewSpec`. Depois, a base da sincronização | passou: #20 com milestone 0.5.0 e labels `spec`, `enhancement` |
| Sem `gh` (código 127) dizia "não deu para falar com o GitHub" | `ProcessException` e saída 127 viram `cliMissing`. O diagnóstico vira `ghMissing` ("Como instalar"), e o aviso diz "O GitHub CLI (gh) não está instalado" (ou glab) | coberto por testes; não repetido no app |
| Diálogo em branco dizia `specs/SPEC-NNN` | Mostra a pasta do `config.yml` (`docs/specs/`) | passou |
| `Closes #N` dizia "PR" no GitLab | `IssueHostKind.changeRequest`: "Closes #N no MR da spec" | passou |
| `labels-cancelada` só no `config.yml` | Campo "Labels de cancelada" na Configuração › Issues. No GitLab: chips e "+ Label", salvos no `config.yml`. No GitHub: só a dica | passou (`adiada` salva) |
| `Arquivo:` com 404 | R7, nota acima. Só o arquivo da spec é commitado e enviado antes da issue. Na branch padrão, o caminho fica em texto até chegar ao remote | passou: commit `docs(spec): SPEC-010 para a issue` com um arquivo só (um `README.md` sujo ficou fora); na `main`, #20 nasceu com o caminho em texto e virou link depois do push, sem comentário |
| Rascunho do planner sem `versao:` | Campo **Versão** na Nova spec (em branco e rascunho), com a próxima minor do projeto: `version:` do `pubspec.yaml`, ou o maior `versao:` das specs. Vazio: sem `versao:` e sem milestone | passou: em branco 0.5.0 (#18), rascunho 0.6.0 (#19) |
| Duas criações ao mesmo tempo | O `start()` marca a spec antes de qualquer `await`. Teste com host lento: três chamadas, uma issue | coberto por teste |
| Links depois do merge | Já tinham teste no T4 ("after the merge the links go to the default branch") | coberto por teste |

Telas do T6:

- [Criar em branco: pasta e Versão](../mockups/spec-116/e2e/e22-criar-em-branco-pasta-e-versao.png)
- [spec com `versao:` e issue](../mockups/spec-116/e2e/e23-spec-com-versao-e-issue.png)
- [rascunho do planner com Versão](../mockups/spec-116/e2e/e24-rascunho-do-planner-com-versao.png)
- ["Criar issue" com milestone e labels](../mockups/spec-116/e2e/e25-criar-issue-manual-milestone-e-labels.png)
- [GitLab: labels de cancelada e "no MR"](../mockups/spec-116/e2e/e26-gitlab-labels-de-cancelada-e-closes-mr.png)
- [GitHub: só a dica](../mockups/spec-116/e2e/e27-github-labels-de-cancelada-so-dica.png)

- T7: depois de gravar `issue: N`, o app commita e envia de novo só o arquivo da spec ("docs(spec): SPEC-NNN liga a issue #N"), nas mesmas condições do primeiro commit. A branch não fica com a spec modificada.

### Fica em aberto

- Não testados no app:
  - O aviso "Fechar #N" (R21) pede um dia de espera.
  - O `Closes #N` no MR criado pelo app espera o DT-55.
  - A mensagem de `gh` ausente foi conferida por testes, não no app.
