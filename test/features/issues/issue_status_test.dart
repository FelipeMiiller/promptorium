import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/core/git/issue_host.dart';
import 'package:promptorium/data/providers.dart';
import 'package:promptorium/features/issues/issue_availability.dart';
import 'package:promptorium/features/issues/issue_creation_state.dart';
import 'package:promptorium/features/issues/issue_divergence.dart';
import 'package:promptorium/features/issues/issue_filter.dart';
import 'package:promptorium/features/issues/issue_state_watcher.dart';
import 'package:promptorium/features/issues/issue_status_cache.dart';
import 'package:promptorium/features/issues/issue_sync.dart';
import 'package:promptorium/features/issues/widgets/issue_badge.dart';
import 'package:promptorium/features/issues/widgets/spec_issue_strip.dart';
import 'package:promptorium/features/specs/widgets/spec_list.dart';
import 'package:promptorium/ui/theme/app_theme.dart';

import '../../helpers/test_db.dart';
import 'fake_issue_client.dart';

/// SPEC-116 R18–R21: the detailed state of the issue, the badge, the
/// filter of the list and the warnings.
void main() {
  final now = DateTime(2026, 12, 8, 12);
  CachedIssueStatus st(
    IssueLifecycle l, {
    int n = 474,
    int? cr,
    int? dup,
    bool reopened = false,
    DateTime? closedAt,
    String? by,
    DateTime? checkedAt,
    IssueHostKind kind = IssueHostKind.github,
  }) => (
    status: IssueStatus(
      number: n,
      lifecycle: l,
      changeRequest: cr,
      duplicateOf: dup,
      reopened: reopened,
      closedAt: closedAt,
      closedBy: by,
      checkedAt: checkedAt,
    ),
    kind: kind,
  );

  group('the badge text (R20)', () {
    test('icon and text for each state, not only the color', () {
      String text(CachedIssueStatus c) =>
          issueStatusBadgeText(c, now: now).text;
      expect(text(st(IssueLifecycle.open)), '#474 · aberta');
      expect(
        text(st(IssueLifecycle.inReview, n: 473, cr: 481)),
        '#473 · em PR #481',
      );
      expect(
        text(st(IssueLifecycle.merged, n: 463, cr: 471)),
        '#463 · #471 mergeado',
      );
      expect(text(st(IssueLifecycle.completed, n: 401)), '#401 · concluída');
      expect(text(st(IssueLifecycle.cancelled, n: 388)), '#388 · cancelada');
      expect(
        text(st(IssueLifecycle.duplicate, n: 371, dup: 352)),
        '#371 · duplicada de #352',
      );
      // GitLab: MR and `!`.
      expect(
        text(st(IssueLifecycle.inReview, cr: 12, kind: IssueHostKind.gitlab)),
        '#474 · em MR !12',
      );
      expect(
        text(st(IssueLifecycle.merged, cr: 12, kind: IssueHostKind.gitlab)),
        '#474 · !12 mergeado',
      );
      final icons = {
        for (final l in IssueLifecycle.values) issueLifecycleIcon(l),
      };
      expect(icons, hasLength(IssueLifecycle.values.length));
      expect(issueLifecycleStyle(IssueLifecycle.cancelled).strike, isTrue);
      expect(issueLifecycleStyle(IssueLifecycle.duplicate).dashed, isTrue);
    });

    test('the tooltip says the date, who closed or reopened it and when it '
        'was checked', () {
      final t = issueStatusBadgeText(
        st(
          IssueLifecycle.cancelled,
          closedAt: DateTime(2026, 12, 2, 10),
          by: 'ana',
          checkedAt: now.subtract(const Duration(hours: 2)),
        ),
        now: now,
      );
      expect(
        t.tooltip,
        'Fechada como não planejada em 02/12 por ana.\nConferido há 2 h.',
      );
      expect(t.semantics, 'Issue 474, cancelada');
      final reopened = issueStatusBadgeText(
        st(
          IssueLifecycle.open,
          reopened: true,
          closedAt: DateTime(2026, 12, 12),
          by: 'bia',
        ),
        now: now,
      );
      expect(
        reopened.tooltip,
        startsWith('Reaberta no GitHub em 12/12 por bia.'),
      );
      final merged = issueStatusBadgeText(
        st(IssueLifecycle.merged, cr: 480, closedAt: DateTime(2026, 12, 3)),
        now: now,
      );
      expect(merged.tooltip, 'Fechada pelo merge do PR #480 em 03/12.');
    });
  });

  group('the filter of the list (R20)', () {
    test('each spec falls in one state; counts per filter', () {
      final cases = <(Spec, CachedIssueStatus?, IssueCreation, IssueFilter?)>[
        (
          testSpec(id: 1),
          st(IssueLifecycle.open),
          IssueCreation.idle,
          IssueFilter.open,
        ),
        (
          testSpec(id: 2),
          st(IssueLifecycle.inReview),
          IssueCreation.idle,
          IssueFilter.inReview,
        ),
        (
          testSpec(id: 3),
          st(IssueLifecycle.merged),
          IssueCreation.idle,
          IssueFilter.done,
        ),
        (
          testSpec(id: 4),
          st(IssueLifecycle.completed),
          IssueCreation.idle,
          IssueFilter.done,
        ),
        (
          testSpec(id: 5),
          st(IssueLifecycle.cancelled),
          IssueCreation.idle,
          IssueFilter.cancelled,
        ),
        (
          testSpec(id: 6),
          st(IssueLifecycle.duplicate),
          IssueCreation.idle,
          IssueFilter.duplicate,
        ),
        (
          testSpec(id: 7, issue: null),
          null,
          IssueCreation.idle,
          IssueFilter.none,
        ),
        (
          testSpec(id: 8, issue: null),
          null,
          const IssueCreation(failed: true, error: 'HTTP 502'),
          IssueFilter.notCreated,
        ),
        // Before the first detailed check: the SPEC-074 state.
        (
          testSpec(id: 9, issueState: IssueState.closed),
          null,
          IssueCreation.idle,
          IssueFilter.done,
        ),
      ];
      for (final (spec, c, creation, want) in cases) {
        expect(
          issueFilterOf(spec, c, creation),
          want,
          reason: 'spec ${spec.id}',
        );
      }
      final counts = issueFilterCounts([for (final c in cases) c.$4]);
      expect(counts[IssueFilter.all], 9);
      expect(counts[IssueFilter.done], 3);
      expect(counts[IssueFilter.notCreated], 1);
      expect(counts[IssueFilter.none], 1);
    });

    testWidgets('the list shows the chips with counts and filters', (
      tester,
    ) async {
      final db = memoryDatabase();
      final c = ProviderContainer(overrides: [databaseOverride(db)]);
      addTearDown(c.dispose);
      final specs = [
        testSpec(id: 1, code: 'SPEC-117'),
        testSpec(id: 2, code: 'SPEC-108', issue: 388),
        testSpec(id: 3, code: 'SPEC-102', issue: null),
      ];
      await storeIssueStatusIn(c, 1, st(IssueLifecycle.open));
      await storeIssueStatusIn(c, 2, st(IssueLifecycle.cancelled, n: 388));
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: SizedBox(
                width: 320,
                child: SpecList(
                  specs: specs,
                  selectedId: null,
                  stepRows: const [],
                  onSelect: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('#474 · aberta'), findsOneWidget);
      expect(find.text('#388 · cancelada'), findsOneWidget);
      expect(find.bySemanticsLabel('Cancelada, 1'), findsOneWidget);
      expect(find.bySemanticsLabel('Todas, 3'), findsOneWidget);
      expect(find.bySemanticsLabel('Sem issue, 1'), findsOneWidget);
      expect(find.bySemanticsLabel('Não criada, 0'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('issue-filter-cancelled')));
      await tester.pump();
      expect(find.byKey(const ValueKey('spec-item-SPEC-108')), findsOneWidget);
      expect(find.byKey(const ValueKey('spec-item-SPEC-117')), findsNothing);
      // The struck-through text of "cancelada".
      final text = tester.widget<Text>(find.text('#388 · cancelada'));
      expect(text.style?.decoration, TextDecoration.lineThrough);
      await tester.tap(find.byKey(const ValueKey('issue-filter-none')));
      await tester.pump();
      expect(find.byKey(const ValueKey('spec-item-SPEC-102')), findsOneWidget);
      expect(find.byKey(const ValueKey('spec-item-SPEC-108')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });
  });

  testWidgets('in the narrow list of the Specs screen the badge text is '
      'read whole, not cut (R20)', (tester) async {
    final db = memoryDatabase();
    final c = ProviderContainer(overrides: [databaseOverride(db)]);
    addTearDown(c.dispose);
    final specs = [
      testSpec(id: 1, code: 'SPEC-006', issue: 12),
      testSpec(id: 2, code: 'SPEC-004', issue: 10),
    ];
    await storeIssueStatusIn(c, 1, st(IssueLifecycle.merged, n: 12, cr: 14));
    await storeIssueStatusIn(c, 2, st(IssueLifecycle.duplicate, n: 10, dup: 9));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            // The test font is wider than the app's: 340 here is the
            // ~250 px of the list in the app.
            body: SizedBox(
              width: 340,
              child: SpecList(
                specs: specs,
                selectedId: null,
                stepRows: const [],
                onSelect: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    for (final t in ['#12 · #14 mergeado', '#10 · duplicada de #9']) {
      final p = tester.renderObject<RenderParagraph>(find.text(t));
      expect(p.didExceedMaxLines, isFalse, reason: t);
    }
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  group('divergence warnings (R21)', () {
    test('cancelled or duplicate with the spec in progress', () {
      final d = issueDivergenceOf(
        testSpec(),
        st(
          IssueLifecycle.cancelled,
          closedAt: DateTime(2026, 12, 2),
          by: 'você',
        ),
        now: now,
      )!;
      expect(d.kind, IssueDivergenceKind.cancelled);
      expect(d.title, 'A issue foi cancelada. Arquivar a spec?');
      expect(d.detail, contains('não planejada por você em 02/12'));
      expect(d.detail, contains('A spec continua em rascunho.'));
      expect(
        issueDivergenceOf(
          testSpec(),
          st(IssueLifecycle.duplicate, dup: 352),
          now: now,
        )!.kind,
        IssueDivergenceKind.duplicate,
      );
      // Concluded or archived: nothing to say.
      expect(
        issueDivergenceOf(
          testSpec(status: SpecStatus.done, stage: SpecStage.done),
          st(IssueLifecycle.cancelled),
          now: now,
        ),
        isNull,
      );
    });

    test('concluded spec with the issue open more than a day later', () {
      final done = testSpec(status: SpecStatus.done, stage: SpecStage.done);
      expect(
        issueDivergenceOf(
          done,
          st(IssueLifecycle.open),
          now: now,
          openSinceDone: now.subtract(const Duration(hours: 20)),
        ),
        isNull,
      );
      final d = issueDivergenceOf(
        done,
        st(IssueLifecycle.open),
        now: now,
        openSinceDone: now.subtract(const Duration(days: 2)),
      )!;
      expect(d.kind, IssueDivergenceKind.notClosedByPr);
      expect(d.title, 'O PR não fechou a issue. Fechar #474?');
    });

    test('completed without PR while the spec has none', () {
      final d = issueDivergenceOf(
        testSpec(),
        st(IssueLifecycle.completed),
        now: now,
      )!;
      expect(d.title, 'A issue foi fechada fora do app.');
      expect(
        issueDivergenceOf(
          testSpec(stage: SpecStage.review),
          st(IssueLifecycle.completed),
          now: now,
        ),
        isNull,
      );
      expect(
        issueDivergenceOf(testSpec(), st(IssueLifecycle.merged), now: now),
        isNull,
      );
    });

    testWidgets('the warning on the spec: "Manter" hides it for good; '
        '"Fechar #N" closes as completed', (tester) async {
      final db = memoryDatabase();
      final client = FakeIssueClient();
      final c = ProviderContainer(
        overrides: [
          databaseOverride(db),
          issueSyncClockProvider.overrideWithValue(() => now),
          issueClientResolverProvider.overrideWithValue(
            (ref, ws) async => (
              client as IssueHostClient?,
              const IssueAvailability.ok(repo: 'ana/calc'),
            ),
          ),
        ],
      );
      addTearDown(c.dispose);
      final ws = await c
          .read(workspacesRepoProvider)
          .add(path: '/tmp/nao-existe-116', name: 'calc');
      final cancelled = testSpec(id: 1);
      final done = testSpec(
        id: 2,
        code: 'SPEC-111',
        status: SpecStatus.done,
        stage: SpecStage.done,
      );
      await storeIssueStatusIn(c, 1, st(IssueLifecycle.cancelled));
      await storeIssueStatusIn(c, 2, st(IssueLifecycle.open));
      await c
          .read(appSettingsProvider.notifier)
          .set(
            AppSettingKeys.specIssueSync(2),
            IssueSyncRecord(
              openSinceDone: now.subtract(const Duration(days: 3)),
            ).encode(),
          );
      Spec withWs(Spec s) => s.copyWith(workspaceId: ws.id);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: Column(
                children: [
                  SpecIssueNotice(spec: withWs(cancelled)),
                  SpecIssueNotice(spec: withWs(done)),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('spec-issue-notice-SPEC-117')),
        findsOneWidget,
      );
      expect(find.text('Arquivar a spec'), findsOneWidget);
      expect(find.text('Fechar #474'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('spec-issue-notice-SPEC-117')),
          matching: find.byKey(const ValueKey('spec-issue-keep')),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('spec-issue-notice-SPEC-117')),
        findsNothing,
      );
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('spec-issue-close')));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      expect(client.closed, [474]);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      await db.close();
    });
  });

  group('the watcher (R18, R19)', () {
    test('one query for the workspace keeps the detailed state; a failed '
        'one keeps the last, with "conferido há"', () async {
      final db = memoryDatabase();
      final client = FakeIssueClient();
      var clock = now;
      final c = ProviderContainer(
        overrides: [
          databaseOverride(db),
          issueSyncClockProvider.overrideWithValue(() => clock),
          issueClientResolverProvider.overrideWithValue(
            (ref, ws) async => (
              client as IssueHostClient?,
              const IssueAvailability.ok(repo: 'ana/calc'),
            ),
          ),
          issueRepoProbeFactoryProvider.overrideWithValue(
            (_, _) => FakeProbe(),
          ),
        ],
      );
      addTearDown(() async {
        c.dispose();
        await db.close();
      });
      final ws = await c
          .read(workspacesRepoProvider)
          .add(path: '/tmp/nao-existe-116', name: 'calc');
      final repo = c.read(specsRepoProvider);
      final a = await repo.insert(
        workspaceId: ws.id,
        code: 'SPEC-115',
        title: 'Crítica',
        path: 'docs/specs/SPEC-115.md',
        issueNumber: 463,
      );
      final b = await repo.insert(
        workspaceId: ws.id,
        code: 'SPEC-108',
        title: 'Notion',
        path: 'docs/specs/SPEC-108.md',
        issueNumber: 388,
      );
      client.nextStatuses = [
        IssueStatus(
          number: 463,
          lifecycle: IssueLifecycle.merged,
          changeRequest: 471,
          closedAt: DateTime.utc(2026, 12, 5),
        ),
        const IssueStatus(number: 388, lifecycle: IssueLifecycle.cancelled),
      ];
      final watcher = c.read(issueStateWatcherProvider);
      expect(await watcher.check(ws.id), 2);
      expect(client.statusCalls, 1);
      expect(client.lastCancelledLabels, contains('wontfix'));
      final sa = c.read(issueStatusProvider(a.id))!;
      expect(sa.status.lifecycle, IssueLifecycle.merged);
      expect(sa.status.checkedAt!.isAtSameMomentAs(now), isTrue);
      // The SPEC-074 columns follow (the Quadro reads them).
      final rowA = (await repo.getById(a.id))!;
      expect(rowA.issueState, IssueState.closed);
      expect(rowA.issueClosedBy, 'PR #471');
      expect(
        c.read(issueStatusProvider(b.id))!.status.lifecycle,
        IssueLifecycle.cancelled,
      );

      // Two hours later the host fails: the last state stays.
      clock = now.add(const Duration(hours: 2));
      client.statusesError = Exception('HTTP 502');
      expect(await watcher.check(ws.id), 0);
      final kept = c.read(issueStatusProvider(a.id))!;
      expect(kept.status.lifecycle, IssueLifecycle.merged);
      expect(kept.status.checkedAt!.isAtSameMomentAs(now), isTrue);
      expect(
        issueStatusBadgeText(kept, now: clock).tooltip,
        endsWith('Conferido há 2 h.'),
      );
    });
  });
}

Future<void> storeIssueStatusIn(
  ProviderContainer c,
  int specId,
  CachedIssueStatus s,
) => c
    .read(appSettingsProvider.notifier)
    .set(
      AppSettingKeys.specIssueStatus(specId),
      encodeIssueStatus(s.status, s.kind),
    );
