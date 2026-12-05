// SPEC-115 R12, R16 · A crítica de abordagem no modal de decisão da etapa:
// gerando, pronta, com falha, desligada e no modo Botão; e no Compilar.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/features/board/step_decision_critique.dart';
import 'package:promptorium/features/board/step_decision_choices.dart';
import 'package:promptorium/features/critique/critique_contract.dart';
import 'package:promptorium/features/critique/critique_models.dart';
import 'package:promptorium/features/critique/critique_service.dart';
import 'package:promptorium/features/critique/critique_state.dart';

import '../critique/critique_test_helpers.dart' show FakeCritiqueRunner;
import 'step_decision_dialog_test.dart'
    show
        answer,
        byKey,
        compileOption,
        drain,
        first,
        openModal,
        press,
        submit,
        two;

const _withBase = KnowledgeContext(
  appBase: '# CA-01',
  projectIndex: 'docs/arquitetura/camadas.md: PRJ-02',
  hasProjectBase: true,
);

List<Override> _critique(
  FakeCritiqueRunner fake, {
  CritiqueGateMode? mode,
  KnowledgeContext knowledge = _withBase,
}) => [
  critiqueRunnerProvider.overrideWithValue(fake.call),
  critiqueKnowledgeProvider.overrideWith((ref, ws) async => knowledge),
  if (mode != null) critiqueGateModeProvider.overrideWith((ref, g) => mode),
];

Finder get _skeletons => byKey('critique-badge-skeleton');

void main() {
  group('R12 · a crítica no modal de decisão', () {
    testWidgets('gerando: esqueleto nos selos, e as teclas já escolhem (R3)', (
      tester,
    ) async {
      final fake = FakeCritiqueRunner()..gate = Completer<void>();
      final h = await openModal(tester, overrides: _critique(fake));
      await drain(tester);
      expect(fake.runs, hasLength(1));
      expect(fake.runs.single.request.gate, CritiqueGate.stepDecision);
      expect(fake.runs.single.request.itemKey, 'R3');
      expect(fake.runs.single.request.options.map((o) => o.key), [
        '1',
        '2',
        '3',
        '4',
      ]);
      expect(_skeletons, findsNWidgets(4));
      expect(byKey('step-decision-critique-generating'), findsOneWidget);

      await press(tester, LogicalKeyboardKey.digit2);
      expect(h.choices().single.option, answer);

      fake.gate!.complete();
      await drain(tester);
      expect(_skeletons, findsNothing);
      expect(byKey('critique-badge-grave'), findsOneWidget);
      expect(byKey('critique-badge-ok'), findsNWidgets(3));
    });

    testWidgets('pronta: selo por opção, leitura geral e a aba Crítica ao '
        'lado de "Como a etapa fica"', (tester) async {
      final fake = FakeCritiqueRunner();
      await openModal(tester, overrides: _critique(fake));
      await drain(tester);
      expect(byKey('step-decision-critique-badge-1'), findsOneWidget);
      expect(
        find.descendant(
          of: byKey('step-decision-critique-badge-1'),
          matching: byKey('critique-badge-grave'),
        ),
        findsOneWidget,
      );
      expect(byKey('step-decision-critique-overall'), findsOneWidget);
      expect(find.text('A opção 2 segue a regra do projeto.'), findsOneWidget);
      // The order and the suggested option do not change (R3).
      expect(find.text('Sugerida'), findsOneWidget);

      expect(byKey('step-decision-tab-step'), findsOneWidget);
      await tester.tap(byKey('step-decision-tab-critique'));
      await tester.pump();
      expect(byKey('step-decision-critique'), findsOneWidget);
      expect(byKey('critique-option-1'), findsOneWidget);
      expect(find.text('risco 1'), findsOneWidget);
      expect(byKey('critique-footer'), findsOneWidget);

      // A badge opens the critique of its own option.
      await tester.tap(byKey('step-decision-critique-badge-3'));
      await tester.pump();
      expect(byKey('critique-option-3'), findsOneWidget);
      expect(find.text('da opção 3'), findsOneWidget);

      // "Criticar de novo" runs again (R5).
      await tester.ensureVisible(byKey('critique-recritique'));
      await tester.pump();
      await tester.tap(byKey('critique-recritique'));
      await drain(tester);
      expect(fake.runs, hasLength(2));
    });

    testWidgets('uma crítica por decisão, cada uma com o seu item', (
      tester,
    ) async {
      final fake = FakeCritiqueRunner();
      await openModal(tester, result: two, overrides: _critique(fake));
      await drain(tester);
      expect(fake.runs.map((r) => r.request.itemKey).toSet(), {'R3·1', 'R3·2'});
    });

    testWidgets('falhou: o motivo, "Tentar de novo", e o gate segue igual', (
      tester,
    ) async {
      final fake = FakeCritiqueRunner()
        ..failure = const CritiqueFailure('a cota de 5 horas acabou');
      final h = await openModal(tester, overrides: _critique(fake));
      await drain(tester);
      expect(
        find.text('Não consegui criticar: a cota de 5 horas acabou'),
        findsOneWidget,
      );
      expect(_skeletons, findsNothing);
      await press(tester, LogicalKeyboardKey.digit1);
      expect(h.choices().single.option, first.options.first);

      fake.failure = null;
      await tester.ensureVisible(byKey('critique-retry'));
      await tester.pump();
      await tester.tap(byKey('critique-retry'));
      await drain(tester);
      expect(fake.runs, hasLength(2));
      expect(byKey('critique-badge-grave'), findsOneWidget);
    });

    testWidgets('desligado: nada aparece e nada roda', (tester) async {
      final fake = FakeCritiqueRunner();
      final h = await openModal(
        tester,
        overrides: _critique(fake, mode: CritiqueGateMode.off),
      );
      await drain(tester);
      expect(fake.runs, isEmpty);
      expect(_skeletons, findsNothing);
      expect(byKey('critique-button'), findsNothing);
      expect(byKey('step-decision-tab-critique'), findsNothing);
      expect(find.text('Como a etapa fica'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.digit2);
      expect(h.choices().single.option, answer);
    });

    testWidgets('Botão: "Criticar abordagem" com a estimativa; roda só no '
        'clique', (tester) async {
      final fake = FakeCritiqueRunner();
      await openModal(
        tester,
        overrides: _critique(fake, mode: CritiqueGateMode.button),
      );
      await drain(tester);
      expect(fake.runs, isEmpty);
      expect(byKey('critique-button'), findsOneWidget);
      expect(byKey('critique-button-estimate'), findsOneWidget);
      await tester.ensureVisible(byKey('critique-button'));
      await tester.pump();
      await tester.tap(byKey('critique-button'));
      await drain(tester);
      expect(fake.runs, hasLength(1));
      expect(byKey('critique-button'), findsNothing);
      expect(byKey('critique-badge-grave'), findsOneWidget);
    });

    testWidgets('sem base do projeto: "Só a base do app" com o link', (
      tester,
    ) async {
      final fake = FakeCritiqueRunner();
      await openModal(
        tester,
        overrides: _critique(fake, knowledge: KnowledgeContext.empty),
      );
      await drain(tester);
      await tester.tap(byKey('step-decision-tab-critique'));
      await tester.pump();
      expect(byKey('critique-only-app-base'), findsOneWidget);
      expect(byKey('critique-open-knowledge'), findsOneWidget);
    });
  });

  group('R12 · Compilar', () {
    testWidgets('a crítica da opção escolhida entra no resumo, mas não na '
        'mensagem ao agente', (tester) async {
      final fake = FakeCritiqueRunner();
      final h = await compileOption(tester, 2, overrides: _critique(fake));
      expect(byKey('step-decision-decided-critique-1'), findsOneWidget);
      expect(find.text('Resumo 2'), findsOneWidget);
      expect(byKey('step-decision-send-critique'), findsOneWidget);
      await submit(tester);
      expect(h.manager.sent.single, contains('Guardar em metadata'));
      expect(h.manager.sent.single, isNot(contains('Crítica de abordagem')));
    });

    testWidgets('"Enviar a crítica ao agente" põe a crítica ao fim', (
      tester,
    ) async {
      final fake = FakeCritiqueRunner();
      final h = await compileOption(tester, 2, overrides: _critique(fake));
      await tester.ensureVisible(byKey('step-decision-send-critique'));
      await tester.pump();
      await tester.tap(byKey('step-decision-send-critique'));
      await tester.pump();
      expect(
        find.text('A crítica vai ao fim da mensagem. Ela só aconselha.'),
        findsOneWidget,
      );
      await submit(tester);
      final sent = h.manager.sent.single;
      expect(sent, contains('Guardar em metadata'));
      expect(sent, contains('Crítica de abordagem'));
      expect(sent, contains('risco 2'));
      expect(sent, contains('CA-01 (app)'));
    });

    testWidgets('desligado: o Compilar fica como hoje', (tester) async {
      final fake = FakeCritiqueRunner();
      await compileOption(
        tester,
        2,
        overrides: _critique(fake, mode: CritiqueGateMode.off),
      );
      expect(byKey('step-decision-decided-critique-1'), findsNothing);
      expect(byKey('step-decision-send-critique'), findsNothing);
    });
  });

  group('stepDecisionCritiqueNote', () {
    test('vazio sem crítica; lista severidade, riscos e princípios', () {
      const choice = StepDecisionChoice(
        decision: 0,
        question: 'Onde?',
        option: answer,
      );
      expect(stepDecisionCritiqueNote(const [choice], const {}), isEmpty);
      final note = stepDecisionCritiqueNote(
        const [choice],
        {
          0: OptionCritique.fromJson({
            'key': '2',
            'summary': 'Simples',
            'severity': 'atencao',
            'risks': ['Sem migração, o dado se perde'],
            'principles': [
              {'id': 'PRJ-02', 'source': 'projeto', 'reason': 'x'},
              {'id': 'TS-04', 'source': 'app', 'reason': 'y', 'applies': false},
            ],
          }),
        },
      );
      expect(note, contains('Guardar em metadata: atenção · Simples'));
      expect(note, contains('risco: Sem migração, o dado se perde'));
      expect(note, contains('PRJ-02 (projeto)'));
      expect(note, isNot(contains('TS-04')));
    });
  });
}
