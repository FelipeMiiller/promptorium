# Issues da spec

Cada spec pode ter uma issue no GitHub ou no GitLab, e nunca mais de uma. O app abre a issue quando a spec nasce, mantém as telas em dia e mostra o estado da issue na lista de Specs. A hospedagem é a mesma do Review: o remote `origin`, com o `gh` no GitHub e o `glab` no GitLab. Para uma instância própria do GitLab, use `hospedagem: {host, tipo}` no `config.yml`.

## Configurar

Em **Projeto › Configuração › Issues**, o selo diz a hospedagem e se o login está ok ("GitHub · gh com login"). As opções são gravadas em `issues:` no `.promptorium/config.yml`, que vai junto com o repositório:

- **Criar issue ao criar a spec:** **Automático** cria sem perguntar. **Perguntar** (o padrão) põe a caixa "Criar issue no GitHub|GitLab" na criação da spec, já marcada, e lembra a última escolha. **Desligado** deixa como antes.
- **Milestone da versão:** a issue vai para o milestone com o nome do `versao:` da spec. Se ele não existe, o app cria.
- **Labels** e **Label por tipo de spec** (ex.: `correcao` → `bug`). Uma label que falta no repositório é criada.
- **Telas na issue** e **Commitar as telas geradas.**
- **Atualizar o corpo quando a spec muda.** Vem desligado; desligado, o cabeçalho mostra **Atualizar a issue** para fazer o mesmo na hora que você quiser.

## Ao criar a spec

A spec é gravada primeiro. A issue é criada depois, em segundo plano, e só então `issue: N` entra no frontmatter e o selo `#N` aparece no cabeçalho. Enquanto isso, o cabeçalho mostra "Criando a issue no GitHub…". Se a criação falhar (sem rede, CLI fora do ar), a spec fica sem `issue:` e o aviso **Issue não criada** oferece **Tentar de novo** e **Ver o erro**. Tentar de novo procura antes a issue pelo marcador oculto e não abre uma segunda. Sem `gh` ou `glab`, ou sem login, a criação traz o motivo e **Conferir de novo**.

O corpo vem da spec, sem IA: o primeiro parágrafo do Objetivo, `Arquivo:`, os requisitos agrupados pelos `###` com a faixa de IDs, Decisões, Perguntas em aberto, Tarefas e `## Telas`. O título é `SPEC-NNN · título`.

## Telas

Vale o que está em `docs/mockups/spec-NNN/`, ou o que a seção `## Telas` da spec cita, não importa quem fez. Cada PNG entra na issue com a URL fixada no SHA. Cada HTML é renderizado a 1440×900 pelo Chrome (com o CSS e as imagens relativos) em `telas/<nome>.png`. O PNG é commitado na branch atual junto com o HTML e o que ele carrega, e entra na issue com o link **ver o HTML**.

Telas commitadas e enviadas depois que a issue já existe trocam só a seção `## Telas` da issue, com o comentário "Telas atualizadas: N novas". A conferência roda ao abrir o Quadro e a cada 10 minutos, e a troca acontece 2 minutos depois. Quando a spec chega à branch padrão, `Arquivo:` e as telas passam a apontar para ela.

## Spec atualizada

Com **Atualizar o corpo** ligado, salvar a spec no app troca o corpo da issue 2 minutos depois do último salvamento e deixa o comentário "Spec atualizada: R2 mudou, R4 entrou". Se alguém editou o corpo à mão na hospedagem, o app não sobrescreve: só comenta que a spec mudou.

## Estado da issue

O selo diz o estado em texto: `#9 · aberta`, `#11 · em PR #13` (no GitLab, `em MR !1`), `#12 · #14 mergeado`, `#8 · concluída`, `#7 · cancelada`, `#10 · duplicada de #9`. A lista de Specs tem o filtro **Issue**, com a contagem de cada estado, de "Sem issue" e de "Não criada". No GitLab, uma issue fechada sem MR conta como cancelada quando leva uma das `labels-cancelada` (padrão `wontfix`, `won't fix`, `cancelada`).

Nada se move sozinho. Quando a issue foi cancelada ou duplicada e a spec segue em andamento, a spec mostra "A issue foi cancelada. Arquivar a spec?" com **Arquivar a spec** e **Manter**.

O `Closes #N` entra no PR que o app abre no GitHub. O app ainda não abre MR no GitLab (DT-55); um MR feito à mão com `Closes #N` fecha a issue do mesmo jeito, e o selo mostra isso.
