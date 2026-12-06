import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/core/git/issue_host.dart';
import 'package:promptorium/data/providers.dart';
import 'package:promptorium/features/issues/issue_availability.dart';
import 'package:promptorium/features/issues/issue_new_spec.dart';
import 'package:promptorium/features/issues/widgets/issue_creation_status.dart';
import 'package:promptorium/features/issues/widgets/new_spec_issue_option.dart';
import 'package:promptorium/features/issues/widgets/issues_config_section.dart';
import 'package:promptorium/features/project/project_config.dart';
import 'package:promptorium/features/specs/new_spec_dialog.dart';
import 'package:promptorium/features/specs/spec_version.dart';
import 'package:promptorium/ui/theme/app_theme.dart';

import '../../helpers/test_db.dart';

Finder key(String k) => find.byKey(ValueKey(k));

/// Records the starts instead of talking to a host.
class RecordingCreation extends IssueCreationController {
  RecordingCreation(this.initial);

  final Map<int, IssueCreationState> initial;
  final starts = <(String, bool)>[];

  @override
  Map<int, IssueCreationState> build() => initial;

  @override
  Future<int?> start(Workspace ws, Spec spec, {bool retry = false}) async {
    starts.add((spec.code, retry));
    return null;
  }
}

void main() {
  final ws = Workspace(
    id: 1,
    path: '/tmp/calculadora',
    name: 'calculadora',
    createdAt: DateTime(2026, 12, 5),
  );
  const okGithub = IssueAvailability.ok(repo: 'ana-souza/calculadora');
  const okGitlab = IssueAvailability.ok(
    repo: 'ana/calculadora',
    host: IssueHostKind.gitlab,
  );
  const loggedOut = IssueAvailability.unavailable(
    IssueProblem.ghLoggedOut,
    'O gh não está logado em github.com. Rode gh auth login no terminal.',
    host: IssueHostKind.github,
  );

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget child, {
    IssuesConfig issues = const IssuesConfig(labels: ['enhancement', 'spec']),
    IssueAvailability availability = okGithub,
    List<Override> extra = const [],
  }) async {
    final c = ProviderContainer(
      overrides: [
        databaseOverride(memoryDatabase()),
        projectConfigProvider.overrideWith(
          (ref, path) async => ProjectConfig(issues: issues),
        ),
        issueAvailabilityProvider.overrideWith(
          (ref, path) async => availability,
        ),
        ...extra,
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(body: Center(child: child)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return c;
  }

  group('Nova spec footer (R5)', () {
    testWidgets('perguntar: the box comes checked with milestone and labels; '
        'unchecking is remembered per project', (tester) async {
      final c = await pump(
        tester,
        NewSpecIssueOption(workspace: ws, version: '0.4.0'),
      );
      expect(key('new-spec-issue-ask'), findsOneWidget);
      expect(find.text('Criar issue no GitHub'), findsOneWidget);
      expect(tester.widget<Checkbox>(key('new-spec-issue-check')).value, true);
      expect(find.textContaining('0.4.0', findRichText: true), findsOneWidget);
      expect(find.text('enhancement'), findsOneWidget);
      expect(find.text('spec'), findsOneWidget);

      await tester.tap(key('new-spec-issue-check'));
      await tester.pump();
      expect(tester.widget<Checkbox>(key('new-spec-issue-check')).value, false);
      expect(newSpecIssueChoice(c.read(appSettingsProvider), ws.id), isFalse);
      expect(c.read(appSettingsProvider)[newSpecIssueChoiceKey(ws.id)], '0');
      // Another project keeps its own choice.
      expect(newSpecIssueChoice(c.read(appSettingsProvider), 2), isTrue);
    });

    testWidgets('perguntar on GitLab, with the labels of the tipo', (
      tester,
    ) async {
      await pump(
        tester,
        NewSpecIssueOption(workspace: ws, type: 'bug'),
        availability: okGitlab,
        issues: const IssuesConfig(
          labelsByType: {
            'bug': ['bug'],
          },
        ),
      );
      expect(find.text('Criar issue no GitLab'), findsOneWidget);
      expect(find.text('bug'), findsOneWidget);
      expect(find.textContaining('milestone'), findsNothing);
    });

    testWidgets('automatico: no box, only the summary line', (tester) async {
      await pump(
        tester,
        NewSpecIssueOption(workspace: ws, version: '0.4.0'),
        issues: const IssuesConfig(createOnNewSpec: IssueCreateMode.automatic),
      );
      expect(key('new-spec-issue-auto'), findsOneWidget);
      expect(key('new-spec-issue-check'), findsNothing);
      expect(find.text('A issue será criada no GitHub'), findsOneWidget);
      expect(find.text('enhancement'), findsOneWidget);
    });

    testWidgets('desligado: nothing changes', (tester) async {
      await pump(
        tester,
        NewSpecIssueOption(workspace: ws),
        issues: const IssuesConfig(createOnNewSpec: IssueCreateMode.off),
      );
      expect(key('new-spec-issue-ask'), findsNothing);
      expect(key('new-spec-issue-auto'), findsNothing);
      expect(key('new-spec-issue-off'), findsNothing);
    });

    testWidgets('without login: no box, the reason and "Fazer login" (R3)', (
      tester,
    ) async {
      await pump(
        tester,
        NewSpecIssueOption(workspace: ws),
        availability: loggedOut,
      );
      expect(key('new-spec-issue-check'), findsNothing);
      expect(
        find.text('Issue não será criada: o gh não está logado em github.com.'),
        findsOneWidget,
      );
      expect(key('new-spec-issue-login'), findsOneWidget);
      expect(key('new-spec-issue-install'), findsNothing);
    });
  });

  group('T6 · texts that follow the project', () {
    Widget section(IssuesConfig value, void Function(IssuesConfig) on) =>
        SizedBox(
          width: 760,
          child: SingleChildScrollView(
            child: IssuesConfigSection(
              workspace: ws,
              value: value,
              onChanged: on,
            ),
          ),
        );

    testWidgets('GitLab: "Closes #N no MR" and the cancelled labels can be '
        'edited (R2, R19)', (tester) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      IssuesConfig? saved;
      await pump(
        tester,
        section(const IssuesConfig(), (v) => saved = v),
        availability: okGitlab,
      );
      expect(find.text('Closes #N no MR da spec'), findsOneWidget);
      expect(find.textContaining('no PR'), findsNothing);
      expect(key('config-issues-cancelled-wontfix'), findsOneWidget);
      await tester.tap(key('config-issues-cancelled-add'));
      await tester.pump();
      await tester.enterText(key('config-issues-cancelled-input'), 'adiada');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(saved!.cancelledLabels, [
        ...IssuesConfig.defaultCancelledLabels,
        'adiada',
      ]);
    });

    testWidgets('GitHub: "Closes #N no PR"; the cancelled labels only as a '
        'hint (R19)', (tester) async {
      tester.view.physicalSize = const Size(1000, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(tester, section(const IssuesConfig(), (_) {}));
      expect(find.text('Closes #N no PR da spec'), findsOneWidget);
      expect(key('config-issues-cancelled-add'), findsNothing);
      expect(
        find.textContaining('Só vale no GitLab', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('Criar em branco: the configured folder and the Versão, '
        'which goes to the summary of the issue', (tester) async {
      final db = memoryDatabase();
      final c = ProviderContainer(
        overrides: [
          databaseOverride(db),
          activeWorkspaceProvider.overrideWithValue(ws),
          projectConfigProvider.overrideWith(
            (ref, path) async => const ProjectConfig(
              specsDir: 'docs/specs',
              issues: IssuesConfig(labels: ['enhancement']),
            ),
          ),
          issueAvailabilityProvider.overrideWith((ref, path) async => okGithub),
          suggestedSpecVersionProvider.overrideWith(
            (ref, path) async => '0.31.0',
          ),
        ],
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const Scaffold(body: NewSpecDialog()),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(
        tester.widget<Text>(key('new-spec-blank-path')).data,
        'Cria docs/specs/SPEC-NNN-<titulo>.md com status rascunho.',
      );
      expect(
        tester.widget<TextField>(key('new-spec-version')).controller!.text,
        '0.31.0',
      );
      expect(
        find.descendant(
          of: key('new-spec-issue-summary'),
          matching: find.textContaining('0.31.0', findRichText: true),
        ),
        findsOneWidget,
      );
      // Empty: no milestone.
      await tester.enterText(key('new-spec-version'), '');
      await tester.pump();
      expect(
        find.descendant(
          of: key('new-spec-issue-summary'),
          matching: find.textContaining('milestone', findRichText: true),
        ),
        findsNothing,
      );
    });
  });

  group('spec header (R6, R17)', () {
    final spec = Spec(
      id: 7,
      workspaceId: 1,
      code: 'SPEC-117',
      title: 'Tecla de raiz quadrada',
      path: 'specs/SPEC-117-raiz.md',
      status: SpecStatus.draft,
      stage: SpecStage.backlog,
      requirements: const [],
      dependsOn: const [],
      hasPlan: false,
      autoAdvance: false,
      reviewRounds: 0,
      gateResends: 0,
      rejectedHunks: 0,
      inTray: true,
      kind: SpecKind.spec,
      issueCommentPending: false,
    );

    testWidgets('creating: "Criando a issue no GitHub…"', (tester) async {
      await pump(
        tester,
        IssueCreationStatus(spec: spec),
        extra: [
          issueCreationProvider.overrideWith(
            () => RecordingCreation({
              7: const IssueCreationState.creating('GitHub'),
            }),
          ),
        ],
      );
      expect(find.text('Criando a issue no GitHub…'), findsOneWidget);
    });

    testWidgets('failed: the error, "Tentar de novo" and "Ver o erro"', (
      tester,
    ) async {
      final rec = RecordingCreation({
        7: const IssueCreationState.failed(
          'GitHub',
          'gh: HTTP 502 · could not create issue',
        ),
      });
      final c = await pump(
        tester,
        IssueCreationStatus(spec: spec),
        extra: [issueCreationProvider.overrideWith(() => rec)],
      );
      final db = c.read(appDatabaseProvider);
      await tester.runAsync(
        () => db
            .into(db.workspaces)
            .insert(WorkspacesCompanion.insert(path: ws.path, name: ws.name)),
      );
      expect(key('issue-create-failed'), findsOneWidget);
      expect(
        find.textContaining('gh: HTTP 502 · could not create issue'),
        findsOneWidget,
      );

      await tester.tap(key('issue-create-error'));
      await tester.pumpAndSettle();
      expect(key('issue-create-error-dialog'), findsOneWidget);
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();

      await tester.tap(key('issue-create-retry'));
      for (var i = 0; i < 20 && rec.starts.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(rec.starts, [('SPEC-117', true)]);
    });

    testWidgets('two specs with the same issue: N: the warning with '
        '"Desligar desta spec"', (tester) async {
      final a = spec.copyWith(issueNumber: const Value(474));
      final b = spec.copyWith(
        id: 8,
        code: 'SPEC-118',
        issueNumber: const Value(474),
      );
      await pump(
        tester,
        IssueCreationStatus(spec: a),
        extra: [
          specsProvider.overrideWith((ref, id) => Stream.value([a, b])),
        ],
      );
      await tester.pump();
      expect(key('issue-duplicate'), findsOneWidget);
      expect(
        find.textContaining('SPEC-117 e SPEC-118 apontam para a issue #474'),
        findsOneWidget,
      );
      expect(key('issue-duplicate-unlink'), findsOneWidget);
    });

    testWidgets('a linked spec alone shows nothing', (tester) async {
      final a = spec.copyWith(issueNumber: const Value(474));
      await pump(
        tester,
        IssueCreationStatus(spec: a),
        extra: [
          specsProvider.overrideWith((ref, id) => Stream.value([a])),
        ],
      );
      await tester.pump();
      expect(key('issue-duplicate'), findsNothing);
      expect(key('issue-create-failed'), findsNothing);
    });
  });
}
