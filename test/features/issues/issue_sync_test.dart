import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/core/git/issue_host.dart';
import 'package:promptorium/data/providers.dart';
import 'package:promptorium/features/issues/issue_availability.dart';
import 'package:promptorium/features/issues/issue_sync.dart';
import 'package:promptorium/features/issues/issue_body.dart' show issueBodyHash;
import 'package:promptorium/features/issues/issue_sync_body.dart';

import '../../helpers/test_db.dart';
import 'fake_issue_client.dart';

/// SPEC-116 R11–R15: the issue follows the spec.
void main() {
  String specText({
    String r2 = 'Raiz de negativo mostra erro.',
    bool r4 = false,
    String objective = 'A calculadora ganha a tecla de raiz quadrada.',
    String telas = '',
  }) =>
      '---\nid: SPEC-117\nstatus: rascunho\nissue: 474\n---\n'
      '# Tecla de raiz quadrada\n\n## Objetivo\n\n$objective\n\n'
      '## Requisitos\n\n### Tecla\n\n'
      '- R1 · A tecla √ calcula a raiz.\n'
      '- R2 · $r2\n'
      '  - continua na linha de baixo.\n'
      '- R3 · Mostra até 8 casas.\n'
      '${r4 ? '- R4 · Atalho de teclado Shift+R.\n' : ''}'
      '\n## Decisões\n\nNenhuma.\n$telas';

  group('requirements and the summary (R14)', () {
    test('blocks by ID include the lines under each requirement', () {
      final b = requirementBlocks(specText());
      expect(b.keys, ['R1', 'R2', 'R3']);
      expect(
        b['R2'],
        'Raiz de negativo mostra erro. - continua na linha de baixo.',
      );
    });

    test('new, changed and removed by ID; screens in the headline', () {
      final s = requirementChanges(
        {'R1': 'a', 'R2': 'b', 'R3': 'c', 'R5': 'e', 'R6': 'f'},
        {'R1': 'a', 'R3': 'C', 'R5': 'E', 'R7': 'g'},
        newScreens: [
          'docs/mockups/spec-117/3.png',
          'docs/mockups/spec-117/4.png',
        ],
      );
      expect(s.changed, ['R3', 'R5']);
      expect(s.added, ['R7']);
      expect(s.removed, ['R2', 'R6']);
      expect(
        s.headline,
        'R3 e R5 mudaram, R7 entrou, R2 e R6 saíram; 2 telas novas',
      );
      expect(
        requirementChanges({'R2': 'x'}, {'R2': 'y', 'R4': 'z'}).headline,
        'R2 mudou, R4 entrou',
      );
      expect(requirementChanges({'R1': 'a'}, {'R1': 'a'}).isEmpty, isTrue);
    });
  });

  group('body helpers', () {
    test('the marker carries the hash; an edit by hand breaks it', () {
      final body = markIssueBody('Resumo\n\n## Requisitos\n\nR1', 'SPEC-117');
      expect(SpecIssueMarker.parse(body)!.sha, issueBodyHash(body));
      expect(issueBodyEditedByHand(body), isFalse);
      final edited = body.replaceFirst('Resumo', 'Resumo mexido');
      expect(issueBodyEditedByHand(edited), isTrue);
      // Without marker (SPEC-074 issue) or without hash: not the app's.
      expect(issueBodyEditedByHand('Corpo antigo'), isTrue);
      expect(
        issueBodyEditedByHand(
          'X\n\n${const SpecIssueMarker('SPEC-117').render()}',
        ),
        isTrue,
      );
    });

    test('replaceScreens swaps only ## Telas, never duplicates it, keeps '
        'the marker last', () {
      const c = DefaultIssueBodyComposer();
      const body =
          'Resumo\n\n## Telas\n\n**1**\n\n![1](u1)\n\n## Tarefas\n\nT1\n\n'
          '<!-- promptorium:spec SPEC-117 sha=abc -->';
      final out = c.replaceScreens(body, '## Telas\n\n**2**');
      expect(RegExp('## Telas').allMatches(out), hasLength(1));
      expect(out, contains('**2**'));
      expect(out, isNot(contains('**1**')));
      expect(out, contains('## Tarefas\n\nT1'));
      expect(out.trim(), endsWith('-->'));
      final added = c.replaceScreens(
        'Resumo\n\n<!-- promptorium:spec SPEC-117 sha=abc -->',
        '## Telas\n\n**1**',
      );
      expect(
        added,
        'Resumo\n\n## Telas\n\n**1**\n\n<!-- promptorium:spec SPEC-117 sha=abc -->',
      );
    });

    test('switchLinks: the file to the default branch, images to the merge '
        'commit (R13)', () {
      final client = FakeIssueClient();
      const c = DefaultIssueBodyComposer();
      final out = c.switchLinks(
        'Arquivo: https://github.com/ana/calc/blob/spec/117-raiz/docs/specs/SPEC-117.md\n'
        '![1](https://github.com/ana/calc/blob/abc123/docs/mockups/spec-117/1.png?raw=true)',
        client: client,
        defaultBranch: 'main',
        mergeSha: 'fff999',
        fromRef: 'spec/117-raiz',
      );
      expect(
        out,
        contains(
          'https://github.com/ana/calc/blob/main/docs/specs/SPEC-117.md',
        ),
      );
      expect(
        out,
        contains(
          'https://github.com/ana/calc/blob/fff999/docs/mockups/spec-117/1.png?raw=true',
        ),
      );
      final gl = FakeIssueClient(kind: IssueHostKind.gitlab);
      expect(
        c.switchLinks(
          'https://gitlab.com/ana/calc/-/raw/abc/docs/mockups/spec-117/1.png',
          client: gl,
          defaultBranch: 'main',
          mergeSha: 'fff',
        ),
        'https://gitlab.com/ana/calc/-/raw/fff/docs/mockups/spec-117/1.png',
      );
    });

    test('screens: the ones cited in ## Telas in order, else the first '
        'level of the folder by name', () {
      final files = {
        'docs/mockups/spec-117/2-b.png': 'b2',
        'docs/mockups/spec-117/1-a.png': 'a1',
        'docs/mockups/spec-117/canvas/x.html': 'x',
        'docs/mockups/spec-117/notas.txt': 'n',
      };
      const path = 'docs/specs/SPEC-117-raiz.md';
      // A fake spec row is enough: only code and path matter.
      expect(
        screensCitedBy(
          '## Telas\n\n![b](../mockups/spec-117/2-b.png)\n'
          '![x](../mockups/spec-117/canvas/x.html)\n[c](https://x.y/a.png)\n',
          path,
        ),
        [
          'docs/mockups/spec-117/2-b.png',
          'docs/mockups/spec-117/canvas/x.html',
        ],
      );
      final spec = testSpec();
      expect(issueScreens(spec, '# x\n', files), [
        'docs/mockups/spec-117/1-a.png',
        'docs/mockups/spec-117/2-b.png',
      ]);
      expect(
        issueScreens(
          spec,
          '## Telas\n\n![x](../mockups/spec-117/canvas/x.html)\n'
          '![b](../mockups/spec-117/2-b.png)\n',
          files,
        ),
        [
          'docs/mockups/spec-117/canvas/x.html',
          'docs/mockups/spec-117/2-b.png',
        ],
      );
    });
  });

  group('the sync', () {
    late Directory root;
    late ProviderContainer c;
    late FakeIssueClient client;
    late FakeProbe probe;
    late Spec spec;
    final now = DateTime(2026, 12, 8, 10);
    // The HTML screens the sync asked to render (R10).
    late List<List<String>> renderCalls;
    late Future<bool> Function(List<String> html) render;

    Future<void> setUpWith({required bool updateBody}) async {
      root = Directory.systemTemp.createTempSync('issue-sync-');
      Directory('${root.path}/.promptorium').createSync();
      File('${root.path}/.promptorium/config.yml')
          .writeAsStringSync('issues:\n  atualizar-corpo: $updateBody\n');
      Directory('${root.path}/docs/specs').createSync(recursive: true);
      File('${root.path}/docs/specs/SPEC-117-raiz.md')
          .writeAsStringSync(specText());
      final db = memoryDatabase();
      client = FakeIssueClient();
      probe = FakeProbe();
      renderCalls = [];
      render = (_) async => false;
      c = ProviderContainer(
        overrides: [
          databaseOverride(db),
          issueClientResolverProvider.overrideWithValue(
            (ref, ws) async => (
              client as IssueHostClient?,
              const IssueAvailability.ok(
                repo: 'ana/calc',
                remote: 'origin',
                defaultBranch: 'main',
              ),
            ),
          ),
          issueRepoProbeFactoryProvider.overrideWithValue((_, _) => probe),
          issueSyncClockProvider.overrideWithValue(() => now),
          issueScreenRendererProvider.overrideWithValue((ws, spec, html) {
            renderCalls.add(html);
            return render(html);
          }),
        ],
      );
      final ws = await c
          .read(workspacesRepoProvider)
          .add(path: root.path, name: 'calc');
      spec = await c
          .read(specsRepoProvider)
          .insert(
            workspaceId: ws.id,
            code: 'SPEC-117',
            title: 'Tecla de raiz quadrada',
            path: 'docs/specs/SPEC-117-raiz.md',
            issueNumber: 474,
          );
    }

    tearDown(() {
      c.dispose();
      root.deleteSync(recursive: true);
    });

    void write(String text) =>
        File('${root.path}/docs/specs/SPEC-117-raiz.md')
            .writeAsStringSync(text);

    test('atualizar-corpo: the body is rebuilt and a comment says what '
        'changed by ID (R11, R14)', () async {
      await setUpWith(updateBody: true);
      client.bodies[474] = markIssueBody('Corpo da criação', 'SPEC-117');
      final sync = c.read(issueSyncProvider);
      await sync.seed(spec, specText());
      write(
        specText(r2: 'Negativo agora mostra "Entrada inválida".', r4: true),
      );
      final r = await sync.run(spec.id, {IssueSyncTrigger.save});
      expect(r.bodyEdited, isTrue);
      final body = client.bodies[474]!;
      expect(body, contains('A calculadora ganha a tecla de raiz quadrada.'));
      expect(issueBodyEditedByHand(body), isFalse);
      expect(client.comments, hasLength(1));
      expect(
        client.comments.single.$2,
        startsWith('**Spec atualizada: R2 mudou, R4 entrou.**'),
      );
      expect(client.comments.single.$2, contains('- R4 · Atalho de teclado'));

      // Text-only change outside the requirements: body, no comment.
      write(
        specText(
          r2: 'Negativo agora mostra "Entrada inválida".',
          r4: true,
          objective: 'A calculadora científica ganha a raiz.',
        ),
      );
      final r2 = await sync.run(spec.id, {IssueSyncTrigger.save});
      expect(r2.bodyEdited, isTrue);
      expect(r2.comments, isEmpty);
      expect(client.comments, hasLength(1));

      // Nothing changed: nothing sent.
      final r3 = await sync.run(spec.id, {IssueSyncTrigger.save});
      expect(r3.bodyEdited, isFalse);
      expect(client.edits, hasLength(2));
    });

    test('a body edited by hand is not replaced: a comment with the '
        'summary (R11, P8)', () async {
      await setUpWith(updateBody: true);
      final mine = markIssueBody('Corpo da criação', 'SPEC-117');
      client.bodies[474] = mine.replaceFirst('criação', 'criação, mexido');
      final sync = c.read(issueSyncProvider);
      await sync.seed(spec, specText());
      write(specText(r2: 'Outra coisa.', r4: true));
      final r = await sync.run(spec.id, {IssueSyncTrigger.save});
      expect(r.bodyEdited, isFalse);
      expect(client.edits, isEmpty);
      expect(
        client.comments.single.$2,
        startsWith(
          '**A spec mudou; o corpo da issue foi editado à mão, então não foi '
          'trocado.**',
        ),
      );
      expect(
        client.comments.single.$2,
        contains('Mudanças: R2 mudou, R4 entrou.'),
      );
    });

    test('the save that writes issue: N does not offer "Atualizar a issue" '
        'nor wait for an update (R11)', () async {
      await setUpWith(updateBody: false);
      final sync = c.read(issueSyncProvider);
      final ws = (await c
          .read(workspacesRepoProvider)
          .getById(spec.workspaceId))!;
      await sync.specSaved(ws, spec);
      expect(c.read(issueSyncRecordProvider(spec.id)).pending, isTrue);
      await sync.seed(spec, specText());
      expect(c.read(issueSyncRecordProvider(spec.id)).pending, isFalse);

      File('${root.path}/.promptorium/config.yml')
          .writeAsStringSync('issues:\n  atualizar-corpo: true\n');
      await sync.specSaved(ws, spec);
      expect(sync.scheduled(spec.id), isTrue);
      await sync.seed(spec, specText());
      expect(sync.scheduled(spec.id), isFalse);
    });

    test('without the opt-in a save only offers "Atualizar a issue"; the '
        'button does the same on demand', () async {
      await setUpWith(updateBody: false);
      client.bodies[474] = markIssueBody('Corpo', 'SPEC-117');
      final sync = c.read(issueSyncProvider);
      await sync.seed(spec, specText());
      final ws = (await c
          .read(workspacesRepoProvider)
          .getById(spec.workspaceId))!;
      write(specText(r4: true));
      await sync.specSaved(ws, spec);
      expect(sync.scheduled(spec.id), isFalse);
      expect(c.read(issueSyncRecordProvider(spec.id)).pending, isTrue);
      expect(client.edits, isEmpty);
      final r = await sync.updateNow(spec.id);
      expect(r.bodyEdited, isTrue);
      expect(
        client.comments.single.$2,
        startsWith('**Spec atualizada: R4 entrou.**'),
      );
      expect(client.comments.single.$2, contains('"Atualizar a issue"'));
      expect(c.read(issueSyncRecordProvider(spec.id)).pending, isFalse);
    });

    test('screens that arrive later replace only ## Telas, even without the '
        'opt-in and with a body edited by hand (R12)', () async {
      await setUpWith(updateBody: false);
      const handBody =
          'Resumo escrito à mão\n\n## Tarefas\n\nT1 · algo\n\n'
          '<!-- promptorium:spec SPEC-117 sha=000000000000 -->';
      client.bodies[474] = handBody;
      probe
        ..head = 'abc1234def'
        ..tree = {
          'docs/mockups/spec-117/3-historico.png': 'b3',
          'docs/mockups/spec-117/4-tema-claro.png': 'b4',
        };
      final sync = c.read(issueSyncProvider);
      final r = await sync.run(spec.id, {IssueSyncTrigger.remote});
      expect(r.bodyEdited, isTrue);
      final body = client.bodies[474]!;
      expect(
        body,
        startsWith('Resumo escrito à mão\n\n## Tarefas\n\nT1 · algo'),
      );
      expect(body, contains('## Telas'));
      expect(
        body,
        contains(
          'https://github.com/ana/calc/blob/abc1234def/docs/mockups/spec-117/3-historico.png?raw=true',
        ),
      );
      // Still "edited by hand": the old marker stays.
      expect(body, contains('sha=000000000000'));
      expect(
        client.comments.single.$2,
        startsWith('**Telas atualizadas: 2 novas.**'),
      );
      expect(client.comments.single.$2, contains('Commit `abc1234`'));

      // The same commit again: nothing.
      await sync.run(spec.id, {IssueSyncTrigger.remote});
      expect(client.comments, hasLength(1));

      // One screen changed: "1 trocada", the section is not duplicated.
      probe
        ..head = 'bbb2222'
        ..tree = {
          ...probe.tree,
          'docs/mockups/spec-117/4-tema-claro.png': 'b4v2',
        };
      await sync.run(spec.id, {IssueSyncTrigger.remote});
      expect(
        client.comments.last.$2,
        startsWith('**Telas atualizadas: 1 trocada.**'),
      );
      expect(RegExp('## Telas').allMatches(client.bodies[474]!), hasLength(1));
    });

    test('an HTML screen committed later is rendered, pushed and shown as '
        'an image with "ver o HTML" (R10, R12)', () async {
      await setUpWith(updateBody: false);
      client.bodies[474] = markIssueBody(
        'Resumo\n\n## Tarefas\n\nT1',
        'SPEC-117',
      );
      const html = 'docs/mockups/spec-117/2-calculadora.html';
      const png = 'docs/mockups/spec-117/telas/2-calculadora.png';
      probe
        ..head = 'aaa1111'
        ..tree = {html: 'h1', 'docs/mockups/spec-117/estilo.css': 'c1'};
      render = (paths) async {
        probe
          ..head = 'bbb2222'
          ..tree = {...probe.tree, png: 'p1'};
        return true;
      };
      final sync = c.read(issueSyncProvider);
      await sync.run(spec.id, {IssueSyncTrigger.remote});
      expect(renderCalls, [
        [html],
      ]);
      final body = client.bodies[474]!;
      expect(
        body,
        contains(
          '[ver o HTML](https://github.com/ana/calc/blob/bbb2222/$html)',
        ),
      );
      expect(
        body,
        contains('https://github.com/ana/calc/blob/bbb2222/$png?raw=true'),
      );
      expect(body, startsWith('Resumo\n\n## Tarefas\n\nT1'));

      // Already rendered: not again.
      await sync.run(spec.id, {IssueSyncTrigger.remote});
      expect(renderCalls, hasLength(1));
    });

    test('an HTML already in the issue as a link becomes an image once '
        'rendered (R10, R12)', () async {
      await setUpWith(updateBody: false);
      const html = 'docs/mockups/spec-117/2-calculadora.html';
      const png = 'docs/mockups/spec-117/telas/2-calculadora.png';
      client.bodies[474] = markIssueBody(
        'Resumo\n\n## Telas\n\n**2 · Calculadora** · '
            '[ver o HTML](https://github.com/ana/calc/blob/aaa1111/$html)',
        'SPEC-117',
      );
      probe
        ..head = 'ccc3333'
        ..tree = {html: 'h1', 'docs/mockups/spec-117/estilo.css': 'c2'};
      render = (paths) async {
        probe
          ..head = 'ddd4444'
          ..tree = {...probe.tree, png: 'p1'};
        return true;
      };
      await c.read(issueSyncProvider).run(spec.id, {IssueSyncTrigger.remote});
      final body = client.bodies[474]!;
      expect(
        body,
        contains('https://github.com/ana/calc/blob/ddd4444/$png?raw=true'),
      );
      expect(RegExp('## Telas').allMatches(body), hasLength(1));
      expect(
        client.comments.single.$2,
        startsWith('**Telas atualizadas: 1 trocada.**'),
      );
    });

    test('without a browser the HTML stays a link (R10)', () async {
      await setUpWith(updateBody: false);
      client.bodies[474] = markIssueBody('Resumo', 'SPEC-117');
      const html = 'docs/mockups/spec-117/2-calculadora.html';
      probe
        ..head = 'aaa1111'
        ..tree = {html: 'h1'};
      await c.read(issueSyncProvider).run(spec.id, {IssueSyncTrigger.remote});
      expect(renderCalls, hasLength(1));
      final body = client.bodies[474]!;
      expect(body, contains('[ver o HTML]'));
      expect(body, isNot(contains('/telas/')));
    });

    test('after the merge the links go to the default branch, without the '
        'opt-in (R13)', () async {
      await setUpWith(updateBody: false);
      client.bodies[474] = markIssueBody(
        'Arquivo: https://github.com/ana/calc/blob/spec/117-raiz/docs/specs/SPEC-117-raiz.md',
        'SPEC-117',
      );
      probe.mergeSha = 'merge777';
      final r = await c.read(issueSyncProvider).run(spec.id, {
        IssueSyncTrigger.remote,
      });
      expect(r.bodyEdited, isTrue);
      expect(r.comments, isEmpty);
      final body = client.bodies[474]!;
      expect(
        body,
        contains(
          'https://github.com/ana/calc/blob/main/docs/specs/SPEC-117-raiz.md',
        ),
      );
      expect(issueBodyEditedByHand(body), isFalse);
      expect(c.read(issueSyncRecordProvider(spec.id)).linkRef, 'main');
    });

    group('the spec file reaches the remote later (R7, T6)', () {
      const path = 'docs/specs/SPEC-117-raiz.md';
      const link =
          'Arquivo: [`$path`](https://github.com/ana/calc/blob/spec/117-raiz/$path)';

      test('the plain path becomes the link, without the opt-in', () async {
        await setUpWith(updateBody: false);
        client.bodies[474] = markIssueBody(
          'Resumo.\n\nArquivo: `$path`  \nCanvas: x\n\n## Requisitos',
          'SPEC-117',
        );
        probe.heads[path] = 'abc1234';
        final r = await c.read(issueSyncProvider).run(spec.id, {
          IssueSyncTrigger.remote,
        });
        expect(r.bodyEdited, isTrue);
        expect(r.comments, isEmpty);
        final body = client.bodies[474]!;
        expect(body, contains('$link  \nCanvas: x'));
        expect(issueBodyEditedByHand(body), isFalse);
      });

      test('not on the remote yet: the path stays plain', () async {
        await setUpWith(updateBody: false);
        final before = markIssueBody('Arquivo: `$path`', 'SPEC-117');
        client.bodies[474] = before;
        probe.heads[path] = null;
        final r = await c.read(issueSyncProvider).run(spec.id, {
          IssueSyncTrigger.remote,
        });
        expect(r.bodyEdited, isFalse);
        expect(client.bodies[474], before);
      });

      test('a body edited by hand is not touched', () async {
        await setUpWith(updateBody: false);
        final edited =
            '${markIssueBody('Arquivo: `$path`', 'SPEC-117')}\nNota à mão.';
        client.bodies[474] = edited;
        probe.heads[path] = 'abc1234';
        final r = await c.read(issueSyncProvider).run(spec.id, {
          IssueSyncTrigger.remote,
        });
        expect(r.bodyEdited, isFalse);
        expect(client.bodies[474], edited);
      });

      test('a rebuilt body keeps the path plain until the file is on the '
          'remote', () async {
        await setUpWith(updateBody: true);
        client.bodies[474] = markIssueBody('Arquivo: `$path`', 'SPEC-117');
        probe.heads[path] = null;
        await c.read(issueSyncProvider).run(spec.id, {IssueSyncTrigger.manual});
        expect(client.bodies[474], contains('Arquivo: `$path`'));
        expect(client.bodies[474], isNot(contains('/blob/')));
      });
    });

    test('two specs with the same issue do not sync (R17)', () async {
      await setUpWith(updateBody: true);
      await c
          .read(specsRepoProvider)
          .insert(
            workspaceId: spec.workspaceId,
            code: 'SPEC-118',
            title: 'Cópia',
            path: 'docs/specs/SPEC-118.md',
            issueNumber: 474,
          );
      final r = await c.read(issueSyncProvider).run(spec.id, {
        IssueSyncTrigger.manual,
      });
      expect(r.skipped, 'issue em duas specs');
      expect(client.edits, isEmpty);
    });
  });

  test('debounce: saves in a row become one run 2 min after the last; '
      'never more than once a minute (R15)', () {
    fakeAsync((async) {
      final start = DateTime(2026, 12, 8, 10);
      final runs = <(Duration, Set<IssueSyncTrigger>)>[];
      late IssueSync sync;
      final c = ProviderContainer(
        overrides: [
          issueSyncClockProvider.overrideWithValue(
            () => start.add(async.elapsed),
          ),
          issueSyncProvider.overrideWith((ref) {
            sync = IssueSync(
              ref,
              runner: (id, t) async {
                runs.add((async.elapsed, t));
                return const IssueSyncResult();
              },
            );
            return sync;
          }),
        ],
      );
      c.read(issueSyncProvider);
      sync.schedule(1, IssueSyncTrigger.save);
      async.elapse(const Duration(seconds: 30));
      sync.schedule(1, IssueSyncTrigger.save);
      async.elapse(const Duration(seconds: 60));
      sync.schedule(1, IssueSyncTrigger.remote);
      async.elapse(const Duration(seconds: 119));
      expect(runs, isEmpty);
      async.elapse(const Duration(seconds: 1));
      expect(runs, hasLength(1));
      expect(runs.single.$1, const Duration(minutes: 3, seconds: 30));
      expect(runs.single.$2, {IssueSyncTrigger.save, IssueSyncTrigger.remote});

      // "Atualizar a issue" 10 s after a run waits for the minute.
      async.elapse(const Duration(seconds: 10));
      sync.updateNow(1);
      async.elapse(const Duration(seconds: 49));
      expect(runs, hasLength(1));
      async.elapse(const Duration(seconds: 1));
      expect(runs, hasLength(2));
      expect(runs.last.$1, const Duration(minutes: 4, seconds: 30));

      // Another spec runs on its own clock.
      sync.schedule(2, IssueSyncTrigger.save);
      async.elapse(const Duration(minutes: 2));
      expect(runs, hasLength(3));
      c.dispose();
    });
  });
}
