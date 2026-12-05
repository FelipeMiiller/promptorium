// SPEC-115 T4 · Os gates do mini planejamento (R14) e do plano antes de
// executar (R15), com os estados de R16: botão, gerando, pronta, falha e
// desligado.
import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/data/providers.dart';
import 'package:promptorium/features/board/orchestrator/orchestrator_rules.dart';
import 'package:promptorium/features/board/orchestrator/step_plan.dart';
import 'package:promptorium/features/board/orchestrator/step_plan_list.dart';
import 'package:promptorium/features/critique/critique_contract.dart';
import 'package:promptorium/features/critique/critique_service.dart';
import 'package:promptorium/features/critique/critique_state.dart';
import 'package:promptorium/features/critique/widgets/critique_badge.dart';
import 'package:promptorium/features/project/project_plan.dart';
import 'package:promptorium/features/specs/new_spec_view.dart';
import 'package:promptorium/features/specs/spec_design.dart';
import 'package:promptorium/features/specs/spec_planner.dart';
import 'package:promptorium/features/specs/widgets/plan_critique_section.dart';
import 'package:promptorium/ui/theme/app_theme.dart';

import 'critique_test_helpers.dart';

const _messages = [
  PlanMessage(fromUser: true, text: 'Mostrar o frete no carrinho.'),
  PlanMessage(
    fromUser: false,
    text: 'Antes de escrever a spec, preciso de uma resposta.',
    questions: [
      PlanQuestion(
        text: 'Onde guardar o último CEP?',
        options: [
          'Em SharedPreferences, pelo widget',
          'No perfil do cliente',
          'No estado da tela',
        ],
      ),
    ],
  ),
];

const _spec = '''
# SPEC-031 · Frete no carrinho

## Requisitos

- R1 · Caso de uso CalcularFrete
- R2 · Campo de CEP chama a API direto do widget
- R3 · Guardar o último CEP

## Plano

O frete fica no domínio; a tela chama o caso de uso.

## Etapas

- R1 → lib/domain/frete.dart
- R2 → lib/features/cart/cep_field.dart
- R3 → lib/data/perfil.dart · verificar: flutter test test/perfil_test.dart
''';

Finder _key(String k) => find.byKey(ValueKey(k));

/// Lets the database and the fake runner answer between frames.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
}

Future<(ProviderContainer, FakeCritiqueRunner)> _container(
  WidgetTester tester, {
  Map<String, String> settings = const {},
}) async {
  final out = (await tester.runAsync(() async {
    final out = await critiqueContainer(settings: settings);
    // The spec of the plan gate (R15): `approach_critiques.spec_id`.
    final db = out.$1.read(appDatabaseProvider);
    await db
        .into(db.specs)
        .insert(
          SpecsCompanion.insert(
            id: const Value(31),
            workspaceId: 1,
            code: 'SPEC-031',
            title: 'Frete no carrinho',
            path: 'docs/specs/SPEC-031.md',
          ),
        );
    return out;
  }))!;
  addTearDown(out.$1.dispose);
  return out;
}

Future<void> _pump(
  WidgetTester tester,
  ProviderContainer c,
  Widget child,
) async {
  tester.view.physicalSize = const Size(900, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(width: 560, child: child),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  group('R14 · mini planejamento', () {
    final request = miniPlanningCritiqueRequest(
      workspace: (id: 1, path: '/ws'),
      messages: _messages,
      messageIndex: 1,
      questionIndex: 0,
    )!;

    test('o pedido leva a pergunta, as opções e a conversa, sem spec', () {
      expect(request.gate, CritiqueGate.miniPlanning);
      expect(request.specId, isNull);
      expect(request.itemKey, 'm1-q0');
      expect(request.title, 'Onde guardar o último CEP?');
      expect([for (final o in request.options) o.key], ['1', '2', '3']);
      expect(request.options.first.title, 'Em SharedPreferences, pelo widget');
      expect(request.context, contains('Mostrar o frete no carrinho.'));
      expect(
        miniPlanningCritiqueRequest(
          workspace: (id: 1, path: '/ws'),
          messages: _messages,
          messageIndex: 0,
          questionIndex: 0,
        ),
        isNull,
      );
    });

    Widget block(List<String> answers, {bool canAnswer = true}) =>
        PlannerQuestionBlock(
          index: 0,
          question: _messages[1].questions.first,
          canAnswer: canAnswer,
          onAnswer: answers.add,
          critique: request,
        );

    testWidgets('botão (padrão): "Criticar abordagem" com a estimativa; '
        'gerando = esqueleto nos selos e responder não espera; pronta = '
        'selos e a crítica completa', (tester) async {
      final (c, fake) = await _container(tester);
      final answers = <String>[];
      await _pump(tester, c, block(answers));

      expect(_key('critique-button'), findsOneWidget);
      expect(_key('critique-button-estimate'), findsOneWidget);
      expect(_key('critique-badge-skeleton'), findsNothing);
      expect(fake.runs, isEmpty);

      fake.gate = Completer<void>();
      await tester.tap(_key('critique-button'));
      await _settle(tester);
      expect(_key('critique-badge-skeleton'), findsNWidgets(3));
      expect(_key('critique-generating'), findsOneWidget);

      // R3: answering works while the critique runs.
      await tester.tap(
        _key('new-spec-question-0-No perfil do cliente'),
        warnIfMissed: false,
      );
      expect(answers, ['No perfil do cliente']);

      fake.gate!.complete();
      await _settle(tester);
      expect(fake.runs, hasLength(1));
      expect(_key('critique-badge-skeleton'), findsNothing);
      expect(_key('critique-badge-grave'), findsOneWidget);
      expect(_key('critique-badge-ok'), findsNWidgets(2));
      expect(_key('new-spec-question-0-critiqued'), findsOneWidget);
      expect(find.text('CA-01'), findsOneWidget);
      // KnowledgeContext.empty: "Só a base do app" (R16).
      expect(_key('critique-only-app-base-link'), findsOneWidget);

      await tester.tap(_key('new-spec-question-0-critique-toggle'));
      await tester.pump();
      expect(_key('critique-panel'), findsOneWidget);
      expect(_key('critique-option-1'), findsOneWidget);
    });

    testWidgets('falha: "Não consegui criticar" com "Tentar de novo"; as '
        'opções seguem respondendo', (tester) async {
      final (c, fake) = await _container(tester);
      fake.failure = const CritiqueFailure('a cota de 5 horas acabou');
      final answers = <String>[];
      await _pump(tester, c, block(answers));
      await tester.tap(_key('critique-button'));
      await _settle(tester);
      expect(_key('critique-failed'), findsOneWidget);
      expect(
        find.text('Não consegui criticar: a cota de 5 horas acabou'),
        findsOneWidget,
      );
      expect(_key('critique-retry'), findsOneWidget);
      await tester.tap(_key('new-spec-question-0-No estado da tela'));
      expect(answers, ['No estado da tela']);

      fake.failure = null;
      await tester.tap(_key('critique-retry'));
      await _settle(tester);
      expect(_key('critique-failed'), findsNothing);
      expect(_key('critique-badge-grave'), findsOneWidget);
    });

    testWidgets('automático: a crítica roda sozinha', (tester) async {
      final (c, fake) = await _container(
        tester,
        settings: {
          AppSettingKeys.critiqueGateMode(1, 'miniPlanning'): 'automatic',
        },
      );
      await _pump(tester, c, block([]));
      expect(fake.runs, hasLength(1));
      expect(_key('critique-button'), findsNothing);
      expect(_key('critique-badge-grave'), findsOneWidget);
    });

    testWidgets('desligado: nada aparece e nada roda', (tester) async {
      final (c, fake) = await _container(
        tester,
        settings: {AppSettingKeys.critiqueGateMode(1, 'miniPlanning'): 'off'},
      );
      await _pump(tester, c, block([]));
      expect(_key('critique-button'), findsNothing);
      expect(_key('critique-badge-skeleton'), findsNothing);
      expect(_key('critique-panel'), findsNothing);
      expect(_key('new-spec-question-0-No estado da tela'), findsOneWidget);
      expect(fake.runs, isEmpty);
    });

    testWidgets('uma pergunta já respondida não pede a crítica', (
      tester,
    ) async {
      final (c, fake) = await _container(
        tester,
        settings: {
          AppSettingKeys.critiqueGateMode(1, 'miniPlanning'): 'automatic',
        },
      );
      await _pump(tester, c, block([], canAnswer: false));
      expect(fake.runs, isEmpty);
      expect(_key('critique-button'), findsNothing);
    });
  });

  group('R15 · plano antes de executar', () {
    final request = planCritiqueRequest(
      workspace: (id: 1, path: '/ws'),
      specId: 31,
      specCode: 'SPEC-031',
      specText: _spec,
    )!;

    test('o pedido leva o plano e as etapas como opções', () {
      expect(request.gate, CritiqueGate.plan);
      expect(request.itemKey, planCritiqueItemKey);
      expect(request.plan, contains('## Plano'));
      expect(request.plan, contains('## Etapas'));
      expect(request.plan, contains('lib/domain/frete.dart'));
      expect([for (final o in request.options) o.key], ['R1', 'R2', 'R3']);
      expect(request.options[2].detail, contains('Verificar: flutter test'));
      expect(
        planCritiqueRequest(
          workspace: (id: 1, path: '/ws'),
          specId: 31,
          specCode: 'SPEC-031',
          specText: '# SPEC-031\n\n## Requisitos\n\n- R1 · x\n',
        ),
        isNull,
      );
    });

    /// R2 grave, R3 atenção, R1 ok.
    Object? answer(CritiqueRun run) => {
      'overall': 'O plano segue as camadas, menos na R2.',
      'filesRead': <String>[],
      'options': [
        for (final o in run.request.options)
          {
            'key': o.key,
            'summary': 'Resumo ${o.key}',
            'pros': <String>[],
            'risks': <Object>[],
            'principles': <Object>[],
            'severity': switch (o.key) {
              'R2' => 'grave',
              'R3' => 'atencao',
              _ => 'ok',
            },
          },
      ],
    };

    Widget section() => PlanCritiqueSection(
      request: request,
      advice: 'A crítica só aconselha: Executar continua liberado.',
    );

    testWidgets('botão: "Criticar abordagem"; gerando; pronta com as etapas '
        'que ferem a base', (tester) async {
      final (c, fake) = await _container(tester);
      fake.answer = answer;
      await _pump(tester, c, section());
      expect(_key('plan-critique'), findsOneWidget);
      expect(_key('critique-button'), findsOneWidget);
      expect(_key('plan-critique-advice'), findsOneWidget);
      expect(fake.runs, isEmpty);

      fake.gate = Completer<void>();
      await tester.tap(_key('critique-button'));
      await _settle(tester);
      expect(_key('critique-generating'), findsOneWidget);
      expect(_key('critique-cancel'), findsOneWidget);

      fake.gate!.complete();
      await _settle(tester);
      expect(fake.runs.single.request.plan, contains('## Etapas'));
      expect(_key('plan-critique-overall'), findsOneWidget);
      expect(_key('plan-critique-step-R2'), findsOneWidget);
      expect(_key('plan-critique-step-R3'), findsOneWidget);
      expect(_key('plan-critique-step-R1'), findsNothing);
      expect(find.text('1 etapa grave'), findsOneWidget);

      await tester.tap(_key('plan-critique-toggle'));
      await tester.pump();
      expect(_key('critique-panel'), findsOneWidget);
      expect(_key('critique-option-R1'), findsOneWidget);
    });

    testWidgets('falha: "Tentar de novo"', (tester) async {
      final (c, fake) = await _container(tester);
      fake.failure = const CritiqueFailure('sem rede');
      await _pump(tester, c, section());
      await tester.tap(_key('critique-button'));
      await _settle(tester);
      expect(find.text('Não consegui criticar: sem rede'), findsOneWidget);
      expect(_key('critique-retry'), findsOneWidget);
    });

    testWidgets('desligado: a seção some', (tester) async {
      final (c, fake) = await _container(
        tester,
        settings: {AppSettingKeys.critiqueGateMode(1, 'plan'): 'off'},
      );
      await _pump(tester, c, section());
      expect(_key('plan-critique'), findsNothing);
      expect(fake.runs, isEmpty);
    });

    testWidgets('a etapa grave ganha o selo na lista de etapas', (
      tester,
    ) async {
      final (c, fake) = await _container(
        tester,
        settings: {AppSettingKeys.critiqueGateMode(1, 'plan'): 'automatic'},
      );
      fake.answer = answer;
      final target = critiqueTargetOf(request);
      StepPlanEntry entry(String step) => StepPlanEntry(
        step: step,
        title: 'Etapa $step',
        kind: StepKind.implementacao,
        reason: 'motivo',
        suggested: const StepRule('sonnet', 'medium'),
      );
      await _pump(
        tester,
        c,
        Consumer(
          builder: (context, ref, _) {
            final state = ref.watch(critiqueControllerProvider(target));
            return Column(
              children: [
                StepPlanList(
                  entries: [entry('R1'), entry('R2'), entry('R3')],
                  onPick: (_, _) {},
                  badge: (step) => CritiqueBadge.forOption(
                    state,
                    step,
                    key: ValueKey('step-plan-critique-$step'),
                  ),
                ),
                PlanCritiqueSection(request: request),
              ],
            );
          },
        ),
      );
      expect(fake.runs, hasLength(1));
      expect(
        find.descendant(
          of: _key('step-plan-R2'),
          matching: _key('critique-badge-grave'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key('step-plan-R3'),
          matching: _key('critique-badge-atencao'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _key('step-plan-R1'),
          matching: _key('critique-badge-ok'),
        ),
        findsOneWidget,
      );
    });
  });
}
