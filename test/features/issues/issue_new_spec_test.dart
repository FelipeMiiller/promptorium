import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/core/git/gh_cli.dart' show GhException;
import 'package:promptorium/core/git/glab_cli.dart' show GlabException;
import 'package:promptorium/core/git/issue_host.dart';
import 'package:promptorium/data/providers.dart';
import 'package:promptorium/data/repos/specs_repo.dart';
import 'package:promptorium/features/issues/issue_availability.dart';
import 'package:promptorium/features/issues/issue_body.dart';
import 'package:promptorium/features/issues/issue_new_spec.dart';
import 'package:promptorium/features/issues/issue_screens.dart'
    show IssueScreensGit;
import 'package:promptorium/features/project/project_config.dart';
import 'package:promptorium/features/specs/spec_service.dart';

import '../../helpers/test_db.dart';
import 'fake_issue_host.dart';

/// SPEC-116 T2 · the issue of a new spec: saved first, the issue after,
/// one issue per spec (R6, R16, R17).
void main() {
  const text =
      '---\nid: SPEC-117\nstatus: rascunho\nversao: 0.4.0\ntipo: recurso\n'
      '---\n# Tecla de raiz quadrada\n\n## Objetivo\n\nA calculadora ganha a '
      'tecla √.\n\n## Requisitos\n\n- R1 · Tecla √ no teclado\n';

  late Directory root;
  late AppDatabase db;
  late Workspace ws;
  late SpecsRepo repo;
  late SpecService service;
  late Spec spec;
  late File file;
  late FakeIssueHost host;

  setUp(() async {
    resetIssueCreationMemory();
    root = Directory.systemTemp.createTempSync('issue-new-spec-');
    file = File('${root.path}/specs/SPEC-117-raiz.md')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    db = memoryDatabase();
    ws = await db
        .into(db.workspaces)
        .insertReturning(
          WorkspacesCompanion.insert(path: root.path, name: 'ws'),
        );
    repo = SpecsRepo(db);
    service = SpecService(repo);
    await service.sync(ws);
    spec = (await repo.getByCode(ws.id, 'SPEC-117'))!;
    host = FakeIssueHost();
  });
  tearDown(() async {
    await db.close();
    root.deleteSync(recursive: true);
  });

  const config = IssuesConfig(
    labels: ['enhancement', 'spec'],
    labelsByType: {
      'correcao': ['bug'],
    },
  );

  Future<int> create({bool lookup = false, IssuesConfig c = config}) =>
      createIssueForNewSpec(
        client: host,
        service: service,
        repo: repo,
        ws: ws,
        spec: spec,
        config: c,
        lookup: lookup,
      );

  int? issueInFile() => SpecDocument.parse(file.readAsStringSync()).issue;

  test('creates the issue with the milestone of versao:, the labels and the '
      'marker, then writes issue: N (R6, R8, R9, R17)', () async {
    expect(await create(), 474);
    final issue = host.created[474]!;
    expect(issue.title, 'SPEC-117 · Tecla de raiz quadrada');
    expect(issue.milestone, '0.4.0');
    expect(issue.labels, ['enhancement', 'spec']);
    expect(issue.body, contains('<!-- promptorium:spec SPEC-117 sha='));
    expect(host.ensuredMilestones, ['0.4.0']);
    expect(host.ensuredLabels, ['enhancement', 'spec']);
    expect(issueInFile(), 474);
    final row = (await repo.getById(spec.id))!;
    expect(row.issueNumber, 474);
    expect(row.issueState, IssueState.open);
  });

  test('labels by tipo and no milestone when it is off', () async {
    file.writeAsStringSync(text.replaceFirst('recurso', 'correcao'));
    await create(c: config.copyWith(milestoneFromVersion: false));
    expect(host.created[474]!.labels, ['bug']);
    expect(host.created[474]!.milestone, isNull);
    expect(host.ensuredMilestones, isEmpty);
  });

  test('a spec that already has issue: is not touched (R17)', () async {
    file.writeAsStringSync(text.replaceFirst('tipo:', 'issue: 12\ntipo:'));
    expect(await create(), 12);
    expect(host.created, isEmpty);
  });

  test('a failure of the host leaves the spec without issue: (R6)', () async {
    host.createError = 'gh: HTTP 502 · could not create issue';
    await expectLater(create(), throwsA(isA<IssueHostException>()));
    expect(file.readAsStringSync(), text);
    expect((await repo.getById(spec.id))!.issueNumber, isNull);
  });

  test('two creations at the same time open one issue (R17)', () async {
    host.gate = Completer<void>();
    final a = create();
    final b = create();
    host.gate!.complete();
    expect(await Future.wait([a, b]), [474, 474]);
    expect(host.created.keys, [474]);
    expect(issueInFile(), 474);
  });

  test('created on the host but issue: N not written: the next try links '
      'the same issue (R17)', () async {
    host.gate = Completer<void>();
    final first = create();
    // The file goes away while the host creates.
    while (host.createCalls == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    final saved = file.readAsStringSync();
    file.deleteSync();
    host.gate!.complete();
    await expectLater(first, throwsA(isA<SpecException>()));
    expect(host.created.keys, [474]);
    file.writeAsStringSync(saved);
    expect(await create(), 474);
    expect(host.created.keys, [474]);
    expect(issueInFile(), 474);
  });

  test('a retry looks for the marker first and links the issue that is '
      'there (R17)', () async {
    host.created[470] = (
      title: 'Tecla de raiz quadrada',
      body: 'corpo\n\n${const SpecIssueMarker('SPEC-117').render()}',
      labels: const [],
      milestone: null,
    );
    expect(await create(lookup: true), 470);
    expect(host.markerSearches, [const SpecIssueMarker('SPEC-117').searchKey]);
    expect(host.created.keys, [470]);
    expect(issueInFile(), 470);
  });

  group('the spec file and Arquivo: (R7, T6)', () {
    test('not on the remote: Arquivo: is the plain path', () async {
      await createIssueForNewSpec(
        client: host,
        service: service,
        repo: repo,
        ws: ws,
        spec: spec,
        config: config,
        ref: 'spec/117-raiz',
        fileLinked: false,
      );
      final body = host.created[474]!.body;
      expect(body, contains('Arquivo: `specs/SPEC-117-raiz.md`'));
      expect(body, isNot(contains('/blob/')));
    });

    test('on the remote: Arquivo: links the file on the branch', () async {
      await createIssueForNewSpec(
        client: host,
        service: service,
        repo: repo,
        ws: ws,
        spec: spec,
        config: config,
        ref: 'spec/117-raiz',
      );
      expect(
        host.created[474]!.body,
        contains(
          'Arquivo: [`specs/SPEC-117-raiz.md`]'
          '(https://github.com/ana-souza/calculadora/blob/spec/117-raiz/'
          'specs/SPEC-117-raiz.md)',
        ),
      );
    });

    test('commitar-telas on, off the default branch: only the spec file is '
        'committed and pushed', () async {
      final git = _FakeScreensGit();
      final ok = await publishSpecFileForIssue(
        git: git,
        specPath: 'specs/SPEC-117-raiz.md',
        specId: 'SPEC-117',
        config: config,
        branch: 'spec/117-raiz',
        defaultBranch: 'main',
      );
      expect(ok, isTrue);
      expect(git.commits.single.$1, ['specs/SPEC-117-raiz.md']);
      expect(git.commits.single.$2, 'docs(spec): SPEC-117 para a issue');
    });

    test('on the default branch nothing is committed: linked only when the '
        'remote already has the file', () async {
      for (final branch in ['main', 'master', 'trunk']) {
        final git = _FakeScreensGit()..remoteFiles = {};
        final ok = await publishSpecFileForIssue(
          git: git,
          specPath: 'specs/SPEC-117-raiz.md',
          specId: 'SPEC-117',
          config: config,
          branch: branch,
          defaultBranch: 'trunk',
        );
        expect(ok, isFalse, reason: branch);
        expect(git.commits, isEmpty, reason: branch);
      }
      final pushed = _FakeScreensGit()
        ..remoteFiles = {'specs/SPEC-117-raiz.md'};
      expect(
        await publishSpecFileForIssue(
          git: pushed,
          specPath: 'specs/SPEC-117-raiz.md',
          specId: 'SPEC-117',
          config: config,
          branch: 'main',
          defaultBranch: 'main',
        ),
        isTrue,
      );
      expect(pushed.commits, isEmpty);
    });

    test('commitar-telas off, or a push that fails: no link until the remote '
        'has it', () async {
      final off = _FakeScreensGit()..remoteFiles = {};
      expect(
        await publishSpecFileForIssue(
          git: off,
          specPath: 'specs/SPEC-117-raiz.md',
          specId: 'SPEC-117',
          config: config.copyWith(commitScreens: false),
          branch: 'spec/117-raiz',
          defaultBranch: 'main',
        ),
        isFalse,
      );
      expect(off.commits, isEmpty);
      final failing = _FakeScreensGit()
        ..remoteFiles = {}
        ..pushError = true;
      expect(
        await publishSpecFileForIssue(
          git: failing,
          specPath: 'specs/SPEC-117-raiz.md',
          specId: 'SPEC-117',
          config: config,
          branch: 'spec/117-raiz',
          defaultBranch: 'main',
        ),
        isFalse,
      );
      expect(
        await publishSpecFileForIssue(
          git: null,
          specPath: 'specs/SPEC-117-raiz.md',
          specId: 'SPEC-117',
          config: config,
        ),
        isFalse,
      );
    });

    test('the issue: N line is committed after the issue, only when the '
        'spec file was', () async {
      final git = _FakeScreensGit();
      await commitSpecIssueLine(
        git: git,
        specPath: 'specs/SPEC-117-raiz.md',
        specId: 'SPEC-117',
        number: 42,
        config: config,
        branch: 'spec/117-raiz',
        defaultBranch: 'main',
      );
      expect(git.commits.single.$1, ['specs/SPEC-117-raiz.md']);
      expect(git.commits.single.$2, 'docs(spec): SPEC-117 liga a issue #42');
      for (final (c, branch) in [
        (config, 'main'),
        (config.copyWith(commitScreens: false), 'spec/117-raiz'),
      ]) {
        final none = _FakeScreensGit();
        await commitSpecIssueLine(
          git: none,
          specPath: 'specs/SPEC-117-raiz.md',
          specId: 'SPEC-117',
          number: 42,
          config: c,
          branch: branch,
          defaultBranch: 'main',
        );
        expect(none.commits, isEmpty, reason: branch);
      }
      final failing = _FakeScreensGit()..pushError = true;
      await commitSpecIssueLine(
        git: failing,
        specPath: 'specs/SPEC-117-raiz.md',
        specId: 'SPEC-117',
        number: 42,
        config: config,
        branch: 'spec/117-raiz',
        defaultBranch: 'main',
      );
    });

    test('linkIssueSpecFile swaps only the plain line of that path', () {
      const plain = 'Resumo.\n\nArquivo: `specs/SPEC-117-raiz.md`  \nCanvas: x';
      final linked = linkIssueSpecFile(
        plain,
        path: 'specs/SPEC-117-raiz.md',
        client: host,
        ref: 'spec/117-raiz',
      );
      expect(
        linked,
        'Resumo.\n\nArquivo: [`specs/SPEC-117-raiz.md`](https://github.com/'
        'ana-souza/calculadora/blob/spec/117-raiz/specs/SPEC-117-raiz.md)  \n'
        'Canvas: x',
      );
      expect(
        linkIssueSpecFile(
          linked,
          path: 'specs/SPEC-117-raiz.md',
          client: host,
          ref: 'outra',
        ),
        linked,
      );
      expect(
        linkIssueSpecFile(
          plain,
          path: 'specs/SPEC-118.md',
          client: host,
          ref: 'x',
        ),
        plain,
      );
    });
  });

  test('"Criar issue" (SPEC-074) goes the Nova spec way: the dialog draft, '
      'its milestone and labels ensured, issue: N written (T6)', () async {
    final draft = IssueDraft(
      specId: 'SPEC-117',
      title: 'SPEC-117 · Tecla √',
      body: withIssueMarker('Corpo editado no diálogo.', 'SPEC-117'),
      labels: const ['enhancement', 'spec'],
      milestone: '0.4.0',
    );
    final n = await createIssueForNewSpec(
      client: host,
      service: service,
      repo: repo,
      ws: ws,
      spec: spec,
      config: config,
      draft: draft,
      assignee: '@me',
    );
    expect(n, 474);
    final issue = host.created[474]!;
    expect(issue.title, 'SPEC-117 · Tecla √');
    expect(issue.body, draft.body);
    expect(issue.milestone, '0.4.0');
    expect(issue.labels, ['enhancement', 'spec']);
    expect(host.ensuredMilestones, ['0.4.0']);
    expect(host.ensuredLabels, ['enhancement', 'spec']);
    expect(issueInFile(), 474);
    // R17: a second "Criar issue" finds issue: N and creates nothing.
    expect(
      await createIssueForNewSpec(
        client: host,
        service: service,
        repo: repo,
        ws: ws,
        spec: spec,
        config: config,
        draft: draft,
      ),
      474,
    );
    expect(host.created.keys, [474]);
  });

  test('a missing CLI says "não está instalado" (R3, T6)', () {
    expect(
      issueErrorMessage(
        const GhException(
          'gh não encontrado',
          stderr: 'No such file or directory',
          cliMissing: true,
        ),
      ),
      'O GitHub CLI (gh) não está instalado. Instale o gh e tente de novo.',
    );
    expect(
      issueErrorMessage(
        const GlabException('glab não encontrado', cliMissing: true),
      ),
      startsWith('O GitLab CLI (glab) não está instalado.'),
    );
    expect(
      issueErrorMessage(
        const GhException('gh issue create falhou', stderr: 'HTTP 502'),
      ),
      'gh issue create falhou\nHTTP 502',
    );
  });

  group('IssueCreationController', () {
    late ProviderContainer c;
    late IssueHostClient? client;

    setUp(() {
      client = host;
      c = ProviderContainer(
        overrides: [
          databaseOverride(db),
          issueClientResolverProvider.overrideWithValue(
            (ref, ws) async => (
              client,
              client == null
                  ? const IssueAvailability.unavailable(
                      IssueProblem.ghLoggedOut,
                      'O gh não está logado em github.com.',
                      host: IssueHostKind.github,
                    )
                  : const IssueAvailability.ok(repo: 'ana-souza/calculadora'),
            ),
          ),
        ],
      );
    });
    tearDown(() => c.dispose());

    test('success clears the state; a failure keeps the error; "Tentar de '
        'novo" links by the marker', () async {
      host.createError = 'gh: HTTP 502 · could not create issue';
      final ctl = c.read(issueCreationProvider.notifier);
      final run = ctl.start(ws, spec);
      await Future<void>.delayed(Duration.zero);
      await run;
      final failed = c.read(issueCreationProvider)[spec.id]!;
      expect(failed.creating, isFalse);
      expect(failed.error, 'gh: HTTP 502 · could not create issue');
      expect(issueInFile(), isNull);

      // Meanwhile the issue got there after all (the 502 lied).
      host
        ..createError = null
        ..created[480] = (
          title: 't',
          body: const SpecIssueMarker('SPEC-117').render(),
          labels: const [],
          milestone: null,
        );
      expect(await ctl.start(ws, spec, retry: true), 480);
      expect(c.read(issueCreationProvider)[spec.id], isNull);
      expect(host.created.keys, [480]);
      expect(issueInFile(), 480);
    });

    test('the error keeps what the CLI said, below the message (R6)', () async {
      client = _StderrHost();
      final ctl = c.read(issueCreationProvider.notifier);
      await ctl.start(ws, spec);
      expect(
        c.read(issueCreationProvider)[spec.id]!.error,
        'gh issue create falhou\nerror connecting to api.github.com',
      );
    });

    test('two starts at once for the same spec, with a slow host, create '
        'one issue (R17)', () async {
      // The resolver answers late, so both calls are past their first
      // await before either creates.
      c.dispose();
      c = ProviderContainer(
        overrides: [
          databaseOverride(db),
          issueClientResolverProvider.overrideWithValue((ref, ws) async {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            return (
              host as IssueHostClient?,
              const IssueAvailability.ok(repo: 'ana-souza/calculadora'),
            );
          }),
        ],
      );
      host.gate = Completer<void>();
      final ctl = c.read(issueCreationProvider.notifier);
      final a = ctl.start(ws, spec);
      final b = ctl.start(ws, spec, retry: true);
      final d = ctl.start(ws, spec);
      while (host.createCalls == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      host.gate!.complete();
      final results = await Future.wait([a, b, d]);
      expect(results.whereType<int>().toList(), [474]);
      expect(host.createCalls, 1);
      expect(host.created.keys, [474]);
      expect(issueInFile(), 474);
      // After a failure to write issue: N, a retry still creates no second
      // issue (covered above); a later start finds issue: N.
      expect(await ctl.start(ws, spec, retry: true), 474);
      expect(host.created.keys, [474]);
    });

    test('a CLI that went missing: the warning says it is not installed '
        '(R3, T6)', () async {
      host.createError = null;
      client = _MissingHost();
      final ctl = c.read(issueCreationProvider.notifier);
      await ctl.start(ws, spec);
      expect(
        c.read(issueCreationProvider)[spec.id]!.error,
        startsWith('O GitHub CLI (gh) não está instalado.'),
      );
    });

    test('without host: nothing for a new spec, the reason on a retry '
        '(R3)', () async {
      client = null;
      final ctl = c.read(issueCreationProvider.notifier);
      await ctl.start(ws, spec);
      expect(c.read(issueCreationProvider), isEmpty);
      await ctl.start(ws, spec, retry: true);
      expect(
        c.read(issueCreationProvider)[spec.id]!.error,
        'O gh não está logado em github.com.',
      );
    });
  });

  test('wantsIssueForNewSpec: by mode and box; never with issue: (R5, '
      'R16)', () {
    expect(
      wantsIssueForNewSpec(
        IssueCreateMode.automatic,
        checked: false,
        spec: spec,
      ),
      isTrue,
    );
    expect(
      wantsIssueForNewSpec(IssueCreateMode.ask, checked: true, spec: spec),
      isTrue,
    );
    expect(
      wantsIssueForNewSpec(IssueCreateMode.ask, checked: false, spec: spec),
      isFalse,
    );
    expect(
      wantsIssueForNewSpec(IssueCreateMode.off, checked: true, spec: spec),
      isFalse,
    );
    expect(
      wantsIssueForNewSpec(
        IssueCreateMode.automatic,
        checked: true,
        spec: spec.copyWith(issueNumber: const Value(9)),
      ),
      isFalse,
    );
  });

  test('duplicateIssueSpecs: two specs with the same issue: N (R17)', () {
    final a = spec.copyWith(
      id: 1,
      code: 'SPEC-117',
      issueNumber: const Value(474),
    );
    final b = spec.copyWith(
      id: 2,
      code: 'SPEC-118',
      issueNumber: const Value(474),
    );
    final other = spec.copyWith(
      id: 3,
      code: 'SPEC-119',
      issueNumber: const Value(5),
    );
    expect(duplicateIssueSpecs([a, b, other]).keys, [474]);
    expect(duplicateIssueSpecs([a, other]), isEmpty);
  });
}

/// A host whose `gh` is gone (exit 127 / not found).
class _MissingHost extends FakeIssueHost {
  @override
  Future<int> create({
    required String title,
    required String body,
    List<String> labels = const [],
    String? milestone,
    String? assignee,
  }) async => throw const GhException(
    'gh não encontrado',
    stderr: 'gh: command not found',
    cliMissing: true,
  );
}

/// [IssueScreensGit] in memory: the commits asked for and the files of the
/// remote branch.
class _FakeScreensGit implements IssueScreensGit {
  final commits = <(List<String>, String)>[];
  Set<String> remoteFiles = {};
  bool pushError = false;

  @override
  Future<String> commitAndPush(List<String> paths, String message) async {
    if (pushError) throw Exception('push recusado');
    commits.add((paths, message));
    remoteFiles.addAll(paths);
    return 'sha1';
  }

  @override
  Future<String?> remoteSha() async => 'sha1';

  @override
  Future<bool> existsAt(String sha, String path) async =>
      remoteFiles.contains(path);
}

/// A host whose creation fails like `gh`: message plus stderr.
class _StderrHost extends FakeIssueHost {
  @override
  Future<int> create({
    required String title,
    required String body,
    List<String> labels = const [],
    String? milestone,
    String? assignee,
  }) async => throw const GhException(
    'gh issue create falhou',
    stderr: 'error connecting to api.github.com\n',
  );
}
