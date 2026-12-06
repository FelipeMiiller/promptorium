import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/core/git/issue_host.dart';
import 'package:promptorium/features/issues/issue_body.dart';
import 'package:promptorium/features/project/project_config.dart';

import 'fake_body_host.dart';

/// SPEC-116 R7–R9 · the body in the project's format, milestone and labels.
void main() {
  String fixture(String name) =>
      File('test/fixtures/issues/$name').readAsStringSync();
  final spec115 = fixture('SPEC-115-critica-de-abordagem.md');
  final spec116 = fixture('SPEC-116-issue-ao-criar-spec.md');
  const path116 = 'docs/specs/SPEC-116-issue-ao-criar-spec.md';

  group('R7 · body', () {
    test('SPEC-116: summary, Arquivo on the spec branch, Canvas, requirement '
        'groups with ID ranges, decisions, tasks, marker — in this order', () {
      final gh = FakeIssueHost.github(repo: 'mayroncachina/promptorium');
      final body = issueBodyFromSpec(
        spec116,
        path: path116,
        client: gh,
        ref: 'spec/116-issue-ao-criar-spec',
      );
      expect(
        body,
        startsWith(
          'Quando a pessoa cria uma spec, o Promptorium pode abrir a issue '
          'dela sozinho, no GitHub ou no GitLab, conforme o projeto '
          'configurar.',
        ),
      );
      // Only the first paragraph of the Objetivo.
      expect(body, isNot(contains('Hoje a issue é um passo manual')));
      expect(
        body,
        contains(
          'Arquivo: [`$path116`](https://github.com/mayroncachina/promptorium/'
          'blob/spec/116-issue-ao-criar-spec/$path116)  \n'
          'Canvas: [Claude Design · SPEC-116]'
          '(https://claude.ai/artifact/CWe9VULNrhk3PLsu9Mrxa1)',
        ),
      );
      expect(
        body,
        contains(
          '## Requisitos\n\n'
          '- **Hospedagem (R1–R3):** um cliente de issues por hospedagem; '
          'paridade no GitLab; sem hospedagem, nada quebra.\n'
          '- **Criar ao criar a spec (R4–R6):** modo por projeto; na Nova '
          'spec; ordem e falha.\n'
          '- **O que a issue leva (R7–R10):** corpo no formato do projeto; '
          'milestone da versão; labels; telas, de qualquer ferramenta ou '
          'agente.\n'
          '- **Spec atualizada (R11–R15):**',
        ),
      );
      expect(body, isNot(contains('- [ ]')));
      expect(
        body,
        contains(
          '## Decisões\n\n'
          '- P1 · **Disparo:** configurável por projeto, com `automatico`, '
          '`perguntar` e `desligado`; padrão `perguntar`.\n',
        ),
      );
      expect(
        body,
        contains(
          '- P8 · **Corpo editado à mão:** não sobrescrever; comentar o '
          'resumo das mudanças (R11).\n',
        ),
      );
      // "Nenhuma." is not a question.
      expect(body, isNot(contains('## Perguntas em aberto')));
      expect(
        body,
        contains(
          '## Tarefas\n\n'
          '- T1 · Cliente GitLab e interface (R1–R3)\n'
          '- T2 · Configuração e Nova spec (R4–R6, R16, R17)\n'
          '- T3 · Corpo, milestone, labels e telas (R7–R10)\n'
          '- T4 · Sincronização e estado (R11–R15, R18–R21)\n'
          '- T5 · Ponta a ponta',
        ),
      );
      final order = [
        'Arquivo:',
        '## Requisitos',
        '## Decisões',
        '## Tarefas',
        '<!-- promptorium:spec SPEC-116 sha=',
      ].map(body.indexOf).toList();
      expect(order, everyElement(greaterThanOrEqualTo(0)));
      expect([...order]..sort(), order);
      expect(body.trimRight(), endsWith('-->'));
    });

    test('SPEC-115 (the reference issue #463): groups, the Mock link and the '
        'decided P1…P11 in one line each', () {
      final body = issueBodyFromSpec(
        spec115,
        path: 'docs/specs/SPEC-115-critica-de-abordagem.md',
        client: FakeIssueHost.github(repo: 'mayroncachina/promptorium'),
        ref: 'spec/115-critica-de-abordagem',
      );
      expect(
        body,
        contains(
          'Canvas: [Claude Design · SPEC-115]'
          '(https://claude.ai/artifact/4LqW2yiNN2aj7mcwYKbfWx)',
        ),
      );
      expect(body, contains('- **Núcleo (R1–R6):** execução de crítica;'));
      expect(
        body,
        contains('- **Base de conhecimento (R7–R10):** base do app;'),
      );
      expect(body, contains('- **Gates (R11–R16):** disparo por gate;'));
      final decisions = RegExp(
        r'^- P\d+ · ',
        multiLine: true,
      ).allMatches(body).length;
      expect(decisions, 11);
      expect(
        body,
        contains(
          '- P11 · **A crítica lê o código:** sim, em somente leitura e com '
          'orçamento curto (R1).',
        ),
      );
      expect(body, contains('- T4 · Mini planejamento e plano (R14, R15)\n'));
    });

    test('GitLab: the Arquivo link uses the GitLab blob URL', () {
      final body = issueBodyFromSpec(
        spec116,
        path: path116,
        client: FakeIssueHost.gitlab(),
        ref: 'spec/116-x',
      );
      expect(
        body,
        contains(
          '(https://gitlab.example.com/grupo/calculadora/-/blob/spec/116-x/'
          '$path116)',
        ),
      );
    });

    const small =
        '---\nid: SPEC-117\nversao: 0.4.0\ntipo: correcao\n---\n'
        '# Tecla de raiz quadrada\n\n'
        '## Objetivo\n\n<!-- dica do modelo -->\n\n### Contexto\n\n'
        'A calculadora ganha a tecla √.\nEla calcula a raiz do número.\n\n'
        'Segundo parágrafo.\n\n'
        '## Requisitos\n\n'
        '- R1 · Tecla √ ao lado do %.\n'
        '- R2 · **Negativo.** Mostra "Erro".\n'
        '- R4 · CSV exportado.\n\n'
        '## Decisões\n\n'
        '- P1 · **Raiz de negativo.** **Decidido (05/12):** "Erro", sem '
        'números complexos. Mais texto.\n'
        '- P2 · **Histórico.** **Em aberto:** guardar ou não.\n\n'
        '## Perguntas em aberto\n\n'
        '- P3 · Mostrar o √ no histórico?\n  - Sugestão: sim.\n\n'
        '## Tarefas\n\n<!-- T1 · … -->\n\n'
        '## Design\n\nNada.\n';

    test('empty sections are left out; requirements without ### make one '
        'line with the ranges; open items go to Perguntas em aberto', () {
      final body = issueBodyFromSpec(
        small,
        path: 'docs/specs/SPEC-117-raiz.md',
        client: FakeIssueHost.github(),
        ref: 'spec/117-raiz',
      );
      expect(
        SpecIssueMarker.strip(body),
        'A calculadora ganha a tecla √. Ela calcula a raiz do número.\n\n'
        'Arquivo: [`docs/specs/SPEC-117-raiz.md`](https://github.com/dono/'
        'calculadora/blob/spec/117-raiz/docs/specs/SPEC-117-raiz.md)\n\n'
        '## Requisitos\n\n'
        '- **R1–R2, R4:** tecla √ ao lado do %; negativo; CSV exportado.\n\n'
        '## Decisões\n\n'
        '- P1 · **Raiz de negativo:** "Erro", sem números complexos.\n\n'
        '## Perguntas em aberto\n\n'
        '- P2 · **Histórico:** guardar ou não.\n'
        '- P3 · Mostrar o √ no histórico?',
      );
      expect(body, isNot(contains('Canvas:')));
      expect(body, isNot(contains('## Tarefas')));
      expect(body, isNot(contains('## Telas')));
    });

    test('the blank template (`- R1 ·`, empty) has no ## Requisitos in the '
        'issue', () {
      final body = issueBodyFromSpec(
        '---\nid: SPEC-001\nstatus: rascunho\n---\n\n# Divisão\n\n'
        '## Objetivo\n\nDescreva o problema e o resultado esperado.\n\n'
        '## Requisitos\n\n- R1 ·\n\n## Fora do escopo\n',
        path: 'docs/specs/SPEC-001-divisao.md',
        client: FakeIssueHost.github(),
        ref: 'main',
      );
      expect(body, isNot(contains('## Requisitos')));
      expect(body, isNot(contains('**R1')));
    });

    test('marker: the hash is that of the body without it; a hand edit '
        'breaks it; CRLF does not', () {
      final body = issueBodyFromSpec(
        small,
        path: 'docs/specs/SPEC-117-raiz.md',
      );
      final marker = SpecIssueMarker.parse(body)!;
      expect(marker.specId, 'SPEC-117');
      expect(marker.sha, issueBodyHash(SpecIssueMarker.strip(body)));
      expect(marker.sha, matches(RegExp(r'^[0-9a-f]{16}$')));
      expect(issueBodyIsAppOwned(body), isTrue);
      expect(issueBodyIsAppOwned(body.replaceAll('\n', '\r\n')), isTrue);
      expect(
        issueBodyIsAppOwned(body.replaceFirst('tecla √', 'tecla raiz')),
        isFalse,
      );
      expect(issueBodyIsAppOwned('sem marcador'), isFalse);
      // Without a client (SPEC-074 dialog) the path stays in code.
      expect(body, contains('Arquivo: `docs/specs/SPEC-117-raiz.md`'));
    });

    test('the ## Telas section goes before the marker', () {
      final body = issueBodyFromSpec(
        small,
        path: 'docs/specs/SPEC-117-raiz.md',
        screens: '## Telas\n\n**1 · Teclado**\n\n![1 · Teclado](u)',
      );
      expect(
        body,
        contains('- P3 · Mostrar o √ no histórico?\n\n## Telas\n\n'),
      );
      expect(body, matches(RegExp(r'\]\(u\)\n\n<!-- promptorium:spec')));
    });

    test('idRange', () {
      expect(idRange(['R1', 'R2', 'R3']), 'R1–R3');
      expect(idRange(['R5']), 'R5');
      expect(idRange(['R1', 'R2', 'R5', 'R7', 'R8']), 'R1–R2, R5, R7–R8');
    });

    group('draft (R8, R9)', () {
      test('title, labels by tipo, milestone from versao', () {
        final d = buildIssueDraft(
          specText: small,
          specPath: 'docs/specs/SPEC-117-raiz.md',
          client: FakeIssueHost.github(),
          ref: 'spec/117-raiz',
          screens: '## Telas\n\nx',
          config: const IssuesConfig(
            labelsByType: {
              'correcao': ['bug'],
            },
          ),
        );
        expect(d.title, 'SPEC-117 · Tecla de raiz quadrada');
        expect(d.labels, ['bug']);
        expect(d.milestone, '0.4.0');
        expect(d.body, contains('## Telas\n\nx'));
      });

      test('milestone off, no versao, telas off', () {
        final off = buildIssueDraft(
          specText: small,
          specPath: 'docs/specs/SPEC-117-raiz.md',
          client: FakeIssueHost.github(),
          ref: 'r',
          screens: '## Telas\n\nx',
          config: const IssuesConfig(
            milestoneFromVersion: false,
            screens: false,
          ),
        );
        expect(off.milestone, isNull);
        expect(off.labels, ['enhancement']);
        expect(off.body, isNot(contains('## Telas')));
        final noVersion = buildIssueDraft(
          specText: small.replaceFirst('versao: 0.4.0\n', ''),
          specPath: 'docs/specs/SPEC-117-raiz.md',
          client: FakeIssueHost.github(),
          ref: 'r',
        );
        expect(noVersion.milestone, isNull);
      });

      test('createIssueFromDraft ensures the milestone and labels, then '
          'creates', () async {
        final host = FakeIssueHost.gitlab();
        final d = buildIssueDraft(
          specText: spec116,
          specPath: path116,
          client: host,
          ref: 'spec/116-x',
          config: const IssuesConfig(labels: ['spec', 'enhancement']),
        );
        final n = await createIssueFromDraft(host, d);
        expect(n, 474);
        expect(host.calls, [
          'milestone 0.30.0',
          'labels spec,enhancement',
          'create SPEC-116 · Issue ao criar a spec, no GitHub ou no GitLab '
              '| spec,enhancement | 0.30.0',
        ]);
      });

      test('no milestone, no labels: nothing to ensure', () async {
        final host = FakeIssueHost.github();
        await ensureDraftMetadata(
          host,
          const IssueDraft(specId: 'SPEC-1', title: 't', body: 'b'),
        );
        expect(host.calls, isEmpty);
      });
    });
  });
}
