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

Quando a pessoa cria uma spec, o Promptorium pode abrir a issue dela sozinho, no GitHub ou no GitLab, conforme o projeto configurar. A issue já sai com o milestone da versão, as labels do projeto e as telas do canvas. Se a spec mudar, o app pode atualizar o corpo da issue.

Hoje a issue é um passo manual. A SPEC-074 deu o botão "Criar issue", mas só para o GitHub, e ele cria a issue sem milestone e sem telas. Na prática, quem cuida do projeto abre a issue à mão depois de cada spec, põe o milestone, cola os PNGs do mock e volta para atualizar quando a spec muda. No GitLab, nada disso existe no app: importar issues, `Closes #N` e o estado da issue dependem do `gh`.

### Exemplo

> Num projeto do GitLab com `issues.criar-ao-criar-spec: perguntar`, a pessoa termina a Nova spec "Tecla de raiz quadrada" (`versao: 0.4.0`). No rodapé, a caixa "Criar issue no GitLab · milestone 0.4.0 · labels spec, enhancement" já vem marcada. Ela clica em Criar. A spec SPEC-003 é gravada, o app roda `glab issue create`, cria o milestone 0.4.0 que ainda não existia e grava `issue: 12` no frontmatter. O selo "#12" aparece no cabeçalho. Dias depois, ela refina os requisitos. Com `issues.atualizar-corpo: true`, o app troca o corpo da issue #12 pelo texto novo e deixa um comentário "Spec atualizada: R3 e R5 mudaram".

## Requisitos

### Hospedagem

- R1 · **Um cliente de issues por hospedagem.** As operações de issue da SPEC-074 (criar, importar, ler o estado, editar o corpo e comentar) passam a ter duas implementações: GitHub pelo `gh` e GitLab pelo `glab`. A hospedagem vem do mesmo diagnóstico do Review (`review_host.dart`), inclusive `hospedagem: {host, tipo}` no `config.yml` para instância própria.
- R2 · **Paridade no GitLab.** Tudo o que a SPEC-074 faz no GitHub passa a funcionar no GitLab:
  - "Importar issues" na Bandeja;
  - "Criar issue" no cabeçalho e no menu do card;
  - `Closes #N` no MR (o GitLab fecha a issue no merge para a branch padrão);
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

- R7 · **Corpo.** O corpo da SPEC-074 (objetivo, requisitos como checklist e o caminho da spec), mais um link para a spec no repositório quando ela já está na branch remota.
- R8 · **Milestone da versão.** Com `issues.milestone-da-versao: true` (padrão), a issue vai para o milestone com o nome do `versao:` da spec. Se ele não existir, o app o cria. Spec sem `versao:` fica sem milestone.
- R9 · **Labels.** `issues.labels` (lista) no `config.yml`, padrão vazio. Uma label que não existe no repositório é criada. A Configuração do projeto edita a lista.
- R10 · **Telas.** Com `issues.telas: true` (padrão), os PNGs de `docs/mockups/spec-NNN/` entram numa seção `## Telas` do corpo, com a URL fixada no SHA do commit (raw do GitHub ou `/-/raw/` do GitLab). Só entram imagens que já estão num commit da branch remota. Se ainda não estão, a seção não aparece, e a sincronização (R11) as acrescenta quando chegarem ao remote.

### Spec atualizada

- R11 · **Atualizar o corpo, com opt-in.** Com `issues.atualizar-corpo: true` (padrão `false`), quando o arquivo de uma spec ligada muda e é salvo pelo app ou commitado, o app refaz o corpo da issue (R7, R10) e o atualiza. Se o corpo da issue foi editado à mão depois da última atualização do app, ele não sobrescreve: comenta "A spec mudou; o corpo da issue foi editado à mão, então não foi trocado" com o resumo das mudanças.
- R12 · **Resumo das mudanças.** Cada atualização deixa um comentário curto com os requisitos novos, alterados e removidos, por ID (ex.: "Spec atualizada: R3 e R5 mudaram, R7 entrou"). Mudanças só de texto fora dos requisitos não comentam.
- R13 · **Sem excesso.** A atualização espera 2 minutos sem novas mudanças antes de rodar (salvamentos seguidos viram uma atualização só) e nunca roda mais de uma vez por minuto por spec.

## Decisões

- P1 · **Disparo.** **Decidido (05/12):** configurável por projeto, com `automatico`, `perguntar` e `desligado`; padrão `perguntar`.
- P2 · **GitLab.** **Decidido (05/12):** paridade com tudo o que a SPEC-074 faz no GitHub, pelo `glab`.
- P3 · **Conteúdo.** **Decidido (05/12):** milestone da versão, labels configuráveis, telas do canvas e atualização do corpo quando a spec muda.
- P4 · **Milestone que não existe.** Recomendação: criar. Alternativa: deixar sem milestone e avisar.
- P5 · **Corpo editado à mão.** Recomendação: não sobrescrever e comentar (R11). Alternativa: sobrescrever sempre.
- P6 · **Onde mora a configuração.** Recomendação: no `config.yml` (versionado, vale para o time), como o resto de `issues:`. Alternativa: preferência local do app.

## Perguntas em aberto

- P4, P5 e P6 aguardam confirmação.

## Fora do escopo

- Outras hospedagens (Bitbucket, Gitea, Azure DevOps).
- Sincronizar no sentido contrário (issue editada → spec).
- Fechar ou reabrir a issue a partir do status da spec (o fechamento continua pelo `Closes #N`).
- Projects do GitHub e boards do GitLab.

## Design

- **Cliente:** `lib/core/git/issue_host.dart` com a interface `IssueHostClient` (criar, listar, ler estado em lote, editar corpo, comentar, garantir milestone e labels); `gh_issues.dart` vira `GithubIssues` e entra `glab_issues.dart` com `GitlabIssues`. `issue_availability.dart` passa a escolher o cliente pela hospedagem.
- **Criação:** `issue_create.dart` ganha `createIssueForNewSpec` (modo, milestone, labels, telas) e é chamado depois do `_create()` de `lib/features/specs/new_spec_view.dart` e dos outros caminhos que criam spec.
- **Corpo:** `issueBodyFromSpec` ganha as telas e o link; um marcador oculto `<!-- promptorium:spec SPEC-NNN sha=... -->` guarda o hash do último corpo gravado pelo app, para detectar edição manual (R11).
- **Sincronização:** `lib/features/issues/issue_sync.dart`, disparado pelo salvamento da spec e pelo watcher de arquivos, com debounce (R13).
- **Configuração:** `IssuesConfig` em `lib/features/project/project_config.dart` ganha `criar-ao-criar-spec`, `milestone-da-versao`, `labels`, `telas` e `atualizar-corpo`; a seção Issues da Configuração do projeto mostra os campos.
- **Mock:** canvas no Claude Design com as telas: Nova spec com a caixa (perguntar e automático), cabeçalho com a issue criando / criada / falhou, Configuração › Issues com os campos novos, a issue no GitHub e no GitLab com milestone, labels e `## Telas`, e o comentário de atualização. Fica em `docs/mockups/spec-116/` depois de validado.

## Tarefas

- T1 · **Cliente GitLab e interface** (R1–R3): `IssueHostClient`, `GitlabIssues` pelo `glab`, diagnóstico sem o caso "GitLab ainda não", import, estado, `Closes #N` no MR e comentário. Verificar: testes dos dois clientes com `run` falso e da disponibilidade.
- T2 · **Configuração e Nova spec** (R4–R6): chaves novas no `config.yml`, seção Issues, caixa e resumo no rodapé, criação em segundo plano e aviso de falha. Verificar: testes do config, de widget da Nova spec nos três modos e da falha.
- T3 · **Milestone, labels e telas** (R7–R10). Verificar: testes de montagem do corpo, das URLs fixadas no SHA (GitHub e GitLab) e da criação de milestone e label.
- T4 · **Sincronização** (R11–R13). Verificar: testes do debounce, da detecção de edição manual e do resumo por ID.
- T5 · **Ponta a ponta** no app compilado, com um repositório de teste no GitHub e outro no GitLab, e o guia de uso. Verificar: prints e relatório.

## Critérios de aceite

- [ ] Em `perguntar`, a Nova spec mostra a caixa marcada; criar a spec cria a issue e grava `issue: N`.
- [ ] Em `automatico`, a issue é criada sem pergunta; em `desligado`, nada muda.
- [ ] Num repositório GitLab, criar, importar, `Closes #N` no MR e estado fechado funcionam como no GitHub.
- [ ] A issue sai no milestone da versão (criado se faltava), com as labels do projeto e as telas fixadas no SHA.
- [ ] Sem `gh`/`glab`, sem login ou sem rede, a spec é criada e o aviso oferece "Tentar de novo".
- [ ] Com `atualizar-corpo: true`, mudar a spec atualiza o corpo e comenta o resumo; um corpo editado à mão não é sobrescrito.
