// SPEC-115 T5 · Disparo por gate (R11) e registro de riscos (R6).
import 'dart:ui' show Tristate;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/data/providers.dart';
import 'package:promptorium/features/critique/critique_contract.dart';
import 'package:promptorium/features/critique/critique_models.dart';
import 'package:promptorium/features/critique/critique_service.dart';
import 'package:promptorium/features/critique/critique_state.dart';
import 'package:promptorium/features/critique/critique_usage.dart';
import 'package:promptorium/features/critique/widgets/critique_gate_modes.dart';
import 'package:promptorium/features/critique/widgets/critique_panel.dart';
import 'package:promptorium/features/critique/widgets/critique_risk_actions.dart';
import 'package:promptorium/features/debts/debt_service.dart';
import 'package:promptorium/features/debts/debt_table.dart';
import 'package:promptorium/features/debts/widgets/debt_form_dialog.dart';
import 'package:promptorium/ui/theme/app_theme.dart';

import '../../helpers/test_db.dart';
import 'critique_test_helpers.dart';

class _Settings extends AppSettingsController {
  _Settings(this.initial);
  final Map<String, String> initial;

  @override
  Map<String, String> build() => initial;

  @override
  Future<void> set(String key, String value) async =>
      state = {...state, key: value};

  @override
  Future<void> remove(String key) async => state = {...state}..remove(key);
}

Widget _host(ProviderContainer c, Widget child) => UncontrolledProviderScope(
  container: c,
  child: MaterialApp(
    theme: AppTheme.dark(),
    home: Scaffold(
      body: SingleChildScrollView(child: SizedBox(width: 640, child: child)),
    ),
  ),
);

const _option = OptionCritique(
  key: '2',
  summary: 'Caso de uso CalcularFrete',
  severity: CritiqueSeverity.ok,
  risks: [
    CritiqueRisk(
      text: 'CalcularFrete pode ser estrutura demais.',
      principleId: 'TS-04',
    ),
  ],
  principles: [
    CritiquePrinciple(
      id: 'TS-04',
      name: 'YAGNI',
      source: CritiquePrincipleSource.app,
      reason: 'três linhas',
    ),
  ],
);

Object? _answer(CritiqueRun run) => {
  'overall': 'A regra é do domínio.',
  'filesRead': <String>[],
  'options': [
    {
      'key': '2',
      'summary': 'Caso de uso CalcularFrete',
      'pros': <String>[],
      'risks': [
        {
          'text': 'CalcularFrete pode ser estrutura demais.',
          'principle': 'TS-04',
        },
        {'text': 'Outro risco.'},
      ],
      'principles': [
        {
          'id': 'TS-04',
          'name': 'YAGNI',
          'source': 'app',
          'reason': 'três linhas',
          'applies': true,
        },
      ],
      'severity': 'atencao',
    },
  ],
};

void main() {
  group('Quando criticar (R11)', () {
    testWidgets('mostra o padrão de fábrica e grava o modo por projeto', (
      tester,
    ) async {
      final c = ProviderContainer(
        overrides: [
          appSettingsProvider.overrideWith(() => _Settings(const {})),
          critiqueUsageProvider.overrideWith(
            (ref, ws) => Stream.value(CritiqueUsage.empty),
          ),
        ],
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        _host(c, const CritiqueTriggerSettings(workspaceId: 7)),
      );
      await tester.pump();
      final handle = tester.ensureSemantics();

      for (final g in CritiqueGate.values) {
        expect(find.text(g.label), findsOneWidget);
      }
      bool selected(CritiqueGate g, CritiqueGateMode m) =>
          tester
              .getSemantics(
                find.byKey(ValueKey('critique-gate-${g.key}-${m.key}')),
              )
              .flagsCollection
              .isSelected ==
          Tristate.isTrue;
      expect(
        selected(CritiqueGate.stepDecision, CritiqueGateMode.automatic),
        isTrue,
      );
      expect(
        selected(CritiqueGate.specDecisions, CritiqueGateMode.automatic),
        isTrue,
      );
      expect(
        selected(CritiqueGate.miniPlanning, CritiqueGateMode.button),
        isTrue,
      );
      expect(selected(CritiqueGate.plan, CritiqueGateMode.button), isTrue);
      expect(selected(CritiqueGate.plan, CritiqueGateMode.off), isFalse);

      await tester.tap(find.byKey(const ValueKey('critique-gate-plan-off')));
      await tester.pump();
      expect(
        c.read(appSettingsProvider)[AppSettingKeys.critiqueGateMode(7, 'plan')],
        'off',
      );
      expect(
        c.read(
          critiqueGateModeProvider((workspaceId: 7, gate: CritiqueGate.plan)),
        ),
        CritiqueGateMode.off,
      );
      expect(selected(CritiqueGate.plan, CritiqueGateMode.off), isTrue);
      // Outro projeto segue o padrão.
      expect(
        c.read(
          critiqueGateModeProvider((workspaceId: 8, gate: CritiqueGate.plan)),
        ),
        CritiqueGateMode.button,
      );

      // Voltar ao modo de fábrica apaga a chave.
      await tester.tap(find.byKey(const ValueKey('critique-gate-plan-button')));
      await tester.pump();
      expect(
        c
            .read(appSettingsProvider)
            .containsKey(AppSettingKeys.critiqueGateMode(7, 'plan')),
        isFalse,
      );

      // Teclado: o segmento recebe foco e Enter escolhe.
      final seg = find.byKey(
        const ValueKey('critique-gate-stepDecision-button'),
      );
      Focus.of(
        tester.element(
          find
              .descendant(of: seg, matching: find.byType(GestureDetector))
              .first,
        ),
      ).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(
        c.read(
          critiqueGateModeProvider((
            workspaceId: 7,
            gate: CritiqueGate.stepDecision,
          )),
        ),
        CritiqueGateMode.button,
      );

      expect(
        find.byKey(const ValueKey('critique-usage-empty')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('critique-reads-code')), findsOneWidget);
      expect(find.textContaining('somente leitura'), findsOneWidget);
      handle.dispose();
    });
  });

  group('Consumo neste projeto', () {
    test('soma só as críticas do workspace nos últimos 7 dias', () async {
      final db = memoryDatabase();
      final c = ProviderContainer(overrides: [databaseOverride(db)]);
      addTearDown(c.dispose);
      final ws = await db
          .into(db.workspaces)
          .insert(WorkspacesCompanion.insert(path: '/a', name: 'a'));
      final other = await db
          .into(db.workspaces)
          .insert(WorkspacesCompanion.insert(path: '/b', name: 'b'));
      final now = DateTime.now();
      UsageEntriesCompanion entry(
        int w,
        String? step,
        DateTime at, {
        double? five,
      }) => UsageEntriesCompanion.insert(
        workspaceId: Value(w),
        source: UsageSource.outros,
        step: Value(step),
        at: at,
        tokensIn: const Value(1000),
        tokensCacheWrite: const Value(200),
        tokensCacheRead: const Value(5000),
        tokensOut: const Value(300),
        fiveHourPct: Value(five),
      );
      await c.read(usageEntriesRepoProvider).addAll([
        entry(ws, 'critica', now, five: 0.02),
        entry(ws, 'critica', now.subtract(const Duration(days: 2)), five: 0.5),
        entry(ws, 'critica', now.subtract(const Duration(days: 9))),
        entry(ws, 'rodada 1', now),
        entry(other, 'critica', now),
      ]);
      final sub = c.listen(critiqueUsageProvider(ws), (_, _) {});
      addTearDown(sub.close);
      final u = await c.read(critiqueUsageProvider(ws).future);
      expect(u.runs, 2);
      expect(u.tokens, 2 * 1500);
      expect(u.fiveHourToday, closeTo(0.02, 1e-9));
    });

    testWidgets('mostra execuções, tokens e o peso de hoje', (tester) async {
      final c = ProviderContainer(
        overrides: [
          critiqueUsageProvider.overrideWith(
            (ref, ws) => Stream.value(
              const CritiqueUsage(runs: 14, tokens: 38200, fiveHourToday: .22),
            ),
          ),
        ],
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        _host(c, const CritiqueUsageCard(workspaceId: 1)),
      );
      await tester.pump();
      expect(find.text('14 críticas'), findsOneWidget);
      expect(find.textContaining('tokens'), findsOneWidget);
      expect(
        find.text('≈ 22% da janela de 5 h nas críticas de hoje'),
        findsOneWidget,
      );
    });
  });

  group('Registrar risco (R6)', () {
    test('rascunho: texto, princípio e origem', () {
      final req = critiqueRequest();
      final risk = _option.risks.first;
      final debt = critiqueRiskDraft(DebtKind.debt, req, _option, risk);
      expect(debt.kind, DebtKind.debt);
      expect(debt.title, 'CalcularFrete pode ser estrutura demais.');
      expect(debt.origin, 'crítica · R3 da SPEC-031 · TS-04 YAGNI');
      expect(debt.reason, contains('opção 2'));

      // Chave interna (Decisões da spec, plano): só o resumo da opção.
      final rec = critiqueRiskDraft(
        DebtKind.debt,
        req,
        const OptionCritique(
          key: 'rec',
          summary: 'Caso de uso',
          severity: CritiqueSeverity.ok,
        ),
        risk,
      );
      expect(rec.reason, endsWith('na opção: Caso de uso'));
      expect(rec.reason, isNot(contains('rec')));

      final dp = critiqueRiskDraft(DebtKind.decision, req, _option, risk);
      expect(dp.kind, DebtKind.decision);
      expect(dp.title, risk.text);
      expect(dp.origin, debt.origin);

      // Sem princípio: só a origem. Sem spec: o gate.
      const plain = CritiqueRisk(text: 'x');
      expect(
        critiqueRiskOrigin(req, plain, _option),
        'crítica · R3 da SPEC-031',
      );
      const noSpec = CritiqueRequest(
        workspace: (id: 1, path: '/ws'),
        gate: CritiqueGate.miniPlanning,
        itemKey: 'P2',
        title: 't',
      );
      expect(
        critiqueRiskOrigin(noSpec, plain, _option),
        'crítica · P2 (mini planejamento)',
      );
      // Princípio sem nome citado: só o ID.
      expect(
        critiqueRiskPrinciple(
          const CritiqueRisk(text: 'x', principleId: 'CA-02'),
          _option,
        ),
        'CA-02',
      );
    });

    testWidgets(
      'o painel abre o diálogo preenchido, grava o ID e o mostra no risco',
      (tester) async {
        final db = memoryDatabase();
        final fake = FakeCritiqueRunner()..answer = _answer;
        final registrations = <CritiqueRiskRegistration>[];
        late ProviderContainer c;
        await tester.runAsync(() async {
          await db
              .into(db.workspaces)
              .insert(WorkspacesCompanion.insert(path: '/ws', name: 'ws'));
          c = ProviderContainer(
            overrides: [
              databaseOverride(db),
              critiqueRunnerProvider.overrideWithValue(fake.call),
              critiqueKnowledgeProvider.overrideWith(
                (ref, ws) async => KnowledgeContext.empty,
              ),
              critiqueRiskWriterProvider.overrideWithValue((
                context,
                ref,
                r,
              ) async {
                registrations.add(r);
                final d = await showDialog<DebtDraft>(
                  context: context,
                  builder: (_) =>
                      DebtFormDialog(initial: r.draft, nextCode: 'DT-012'),
                );
                return d == null ? null : 'DT-012';
              }),
            ],
          );
          await c.read(appSettingsProvider.notifier).load();
        });
        addTearDown(c.dispose);
        final req = critiqueRequest();
        final target = critiqueTargetOf(req);
        final sub = c.listen(critiqueControllerProvider(target), (_, _) {});
        addTearDown(sub.close);
        await tester.runAsync(
          () => c.read(critiqueControllerProvider(target).notifier).load(req),
        );
        final ready = c.read(critiqueControllerProvider(target));
        expect(ready.isReady, isTrue);
        expect(ready.rowId, isNotNull);
        expect(ready.request, same(req));

        await tester.pumpWidget(
          _host(
            c,
            Consumer(
              builder: (context, ref, _) => CritiquePanel(
                state: ref.watch(critiqueControllerProvider(target)),
              ),
            ),
          ),
        );
        await tester.pump();

        const debtKey = ValueKey('critique-risk-2-0-debt');
        expect(find.byKey(debtKey), findsOneWidget);
        expect(
          find.byKey(const ValueKey('critique-risk-2-1-decision')),
          findsOneWidget,
        );
        expect(find.text('Registrar como decisão pendente'), findsNWidgets(2));

        // Cancelar não grava nada.
        await tester.ensureVisible(find.byKey(debtKey));
        await tester.tap(find.byKey(debtKey));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('debt-form')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('debt-form-cancel')));
        await tester.pumpAndSettle();
        expect(find.byKey(debtKey), findsOneWidget);

        await tester.tap(find.byKey(debtKey));
        await tester.pumpAndSettle();
        String field(String key) => tester
            .widget<TextField>(find.byKey(ValueKey(key)))
            .controller!
            .text;
        expect(
          field('debt-form-title'),
          'CalcularFrete pode ser estrutura demais.',
        );
        expect(
          field('debt-form-origin'),
          'crítica · R3 da SPEC-031 · TS-04 YAGNI',
        );
        expect(find.text('DT-012'), findsOneWidget);
        expect(registrations.last.draft.kind, DebtKind.debt);
        expect(registrations.last.request, same(req));

        await tester.tap(find.byKey(const ValueKey('debt-form-save')));
        await tester.pumpAndSettle();
        for (var i = 0; i < 50; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
          if (find
              .byKey(const ValueKey('critique-risk-registered-DT-012'))
              .evaluate()
              .isNotEmpty) {
            break;
          }
        }
        expect(
          find.byKey(const ValueKey('critique-risk-registered-DT-012')),
          findsOneWidget,
        );
        expect(find.text('→ DT-012'), findsOneWidget);
        // As ações do risco registrado somem; as do outro ficam.
        expect(find.byKey(debtKey), findsNothing);
        expect(
          find.byKey(const ValueKey('critique-risk-2-1-debt')),
          findsOneWidget,
        );

        // O ID ficou na crítica guardada.
        final stored = await tester.runAsync(
          () => c.read(critiqueServiceProvider).stored(req),
        );
        expect(
          stored!.critique.option('2')!.risks.first.registeredId,
          'DT-012',
        );
      },
    );

    testWidgets('estado montado à mão (sem pedido) não ganha as ações', (
      tester,
    ) async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        _host(
          c,
          const CritiquePanel(
            state: CritiqueState(
              status: CritiqueStatus.ready,
              critique: ApproachCritique(overall: '', options: [_option]),
              rowId: 1,
            ),
          ),
        ),
      );
      expect(find.text('Registrar como débito'), findsNothing);
    });
  });
}
