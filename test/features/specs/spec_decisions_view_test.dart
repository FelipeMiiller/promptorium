// SPEC-115 R13, R16 · A crítica nas Decisões da spec: perguntas em aberto
// criticadas no modo do gate, decisões já tomadas só a pedido, a leitura
// geral no topo e os estados gerando, falhou, só a base do app e desligado.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/data/providers.dart';
import 'package:promptorium/features/critique/critique_contract.dart';
import 'package:promptorium/features/critique/critique_service.dart';
import 'package:promptorium/features/critique/critique_state.dart';
import 'package:promptorium/features/specs/spec_answers.dart';
import 'package:promptorium/features/specs/spec_decisions.dart';
import 'package:promptorium/features/specs/spec_file.dart';
import 'package:promptorium/features/specs/widgets/spec_decisions_view.dart';
import 'package:promptorium/ui/theme/app_theme.dart';

import '../../helpers/test_db.dart';
import '../critique/critique_test_helpers.dart' show FakeCritiqueRunner;

const specText = '''---
id: SPEC-031
status: em revisão
---

# Frete no carrinho

## Decisões

- P1 · Calcular o frete no checkout, não a cada item (2026-11-26)

## Perguntas em aberto

- P2 · Onde fica a tabela de preços do frete?
  - Sugestão: Um JSON dentro do app
- P3 · Frete grátis acima de R\$ 200: onde mora a regra?
  - Sugestão: Na entidade Promoção
''';

const _withBase = KnowledgeContext(
  appBase: '# CA-01',
  projectIndex: 'docs/arquitetura/regras.md: PRJ-05',
  hasProjectBase: true,
);

class FakeQuestionOptions extends SpecQuestionOptions {
  FakeQuestionOptions(super.ref);

  final asked = <String>[];

  @override
  Future<List<QuestionAlternative>> forQuestion(
    Workspace ws,
    int specId,
    String specText,
    OpenQuestion q,
  ) async {
    asked.add(q.id);
    return const [
      QuestionAlternative(
        title: 'Endpoint /frete no backend',
        consequence: 'Depende da rede',
      ),
    ];
  }
}

/// P2: a recomendação é grave; as alternativas pedem atenção; P3 vai bem.
Object? answer(CritiqueRun run) => {
  'overall': 'Leitura ${run.request.itemKey}',
  'filesRead': ['api/routes.py'],
  'options': [
    for (final o in run.request.options)
      {
        'key': o.key,
        'summary': 'Resumo ${o.key}',
        'pros': ['simples'],
        'risks': [
          {
            'text': 'risco ${run.request.itemKey} ${o.key}',
            'principle': 'PRJ-05',
          },
        ],
        'principles': [
          {
            'id': 'PRJ-05',
            'name': 'Configuração vem do backend',
            'source': 'projeto',
            'reason': 'motivo',
            'applies': true,
          },
        ],
        'severity': switch ((run.request.itemKey, o.key)) {
          ('P2', 'rec') => 'grave',
          (_, 'alt1') => 'atencao',
          _ => 'ok',
        },
      },
  ],
};

typedef Pumped = ({
  FakeCritiqueRunner runner,
  FakeQuestionOptions options,
  ProviderContainer container,
});

Future<Pumped> pumpView(
  WidgetTester tester, {
  CritiqueGateMode? mode,
  KnowledgeContext knowledge = _withBase,
  void Function(FakeCritiqueRunner runner)? setup,
  AppDatabase? database,
}) async {
  tester.view.physicalSize = const Size(1300, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final db = database ?? memoryDatabase();
  final ws =
      await db.select(db.workspaces).getSingleOrNull() ??
      await db
          .into(db.workspaces)
          .insertReturning(WorkspacesCompanion.insert(path: '/ws', name: 'ws'));
  final spec =
      await db.select(db.specs).getSingleOrNull() ??
      await db
          .into(db.specs)
          .insertReturning(
            SpecsCompanion.insert(
              workspaceId: ws.id,
              code: 'SPEC-031',
              title: 'Frete no carrinho',
              path: 'specs/SPEC-031.md',
            ),
          );
  final runner = FakeCritiqueRunner()..answer = answer;
  setup?.call(runner);
  late FakeQuestionOptions options;
  final overrides = <Override>[
    databaseOverride(db),
    critiqueRunnerProvider.overrideWithValue(runner.call),
    critiqueKnowledgeProvider.overrideWith((ref, w) async => knowledge),
    specQuestionOptionsProvider.overrideWith(
      (ref) => options = FakeQuestionOptions(ref),
    ),
    if (mode != null) critiqueGateModeProvider.overrideWith((ref, g) => mode),
  ];
  final c = ProviderContainer(retry: (_, _) => null, overrides: overrides);
  c.read(specQuestionOptionsProvider);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: SpecDecisionsView(ws: ws, spec: spec, text: specText),
        ),
      ),
    ),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pump(Duration.zero);
  });
  await settle(tester);
  return (runner: runner, options: options, container: c);
}

Finder byKey(String key) => find.byKey(ValueKey(key));

Future<void> settle(WidgetTester tester, [int times = 10]) async {
  for (var i = 0; i < times; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<void> tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(byKey(key));
  await tester.pump();
  await tester.tap(byKey(key));
  await settle(tester);
}

Finder badgeIn(String row, String severity) => find.descendant(
  of: byKey(row),
  matching: byKey('critique-badge-$severity'),
);

void main() {
  group('decidedItems', () {
    test('lê os itens de "## Decisões", com as linhas recuadas', () {
      final doc = SpecDocument.parse(
        '# X\n\n## Decisões\n\n'
        '- P1 · **Gates.** **Decidido (27/11):** os quatro.\n'
        '  continuação da P1\n'
        '- P2 · Sem SKILL.md (2026-11-27)\n\n'
        '## Fora do escopo\n\n- nada\n',
      );
      expect(decidedItems(doc), const [
        DecidedItem(
          id: 'P1',
          text: 'Gates. Decidido (27/11): os quatro. continuação da P1',
        ),
        DecidedItem(id: 'P2', text: 'Sem SKILL.md (2026-11-27)'),
      ]);
      expect(decidedItems(SpecDocument.parse('# X\n')), isEmpty);
    });
  });

  group('R13 · Decisões da spec', () {
    testWidgets('automático: critica cada pergunta (recomendação e '
        'alternativas); a decisão tomada só a pedido', (tester) async {
      final p = await pumpView(tester);
      expect(p.options.asked, ['P2', 'P3']);
      expect(p.runner.runs.map((r) => r.request.itemKey), ['P2', 'P3']);
      final first = p.runner.runs.first.request;
      expect(first.gate, CritiqueGate.specDecisions);
      expect(first.options.map((o) => o.key), ['rec', 'alt1']);
      expect(first.options.first.suggested, isTrue);

      // Selos por opção.
      expect(badgeIn('spec-decision-option-P2-rec', 'grave'), findsOneWidget);
      expect(
        badgeIn('spec-decision-option-P2-alt1', 'atencao'),
        findsOneWidget,
      );
      expect(badgeIn('spec-decision-option-P3-rec', 'ok'), findsOneWidget);

      // O topo: a leitura da pergunta mais grave e a contagem.
      expect(find.text('Leitura P2 (a partir da P2)'), findsOneWidget);
      expect(find.text('1 GRAVE'), findsOneWidget);
      expect(find.text('2 ATENÇÃO'), findsOneWidget);
      expect(find.text('1 OK'), findsOneWidget);
      // Contagem é um selo do tamanho do texto, não uma faixa na largura
      // toda do cartão.
      expect(
        tester.getSize(byKey('spec-decisions-count-grave')).width,
        lessThan(tester.getSize(byKey('spec-decisions-overall')).width / 3),
      );

      // O painel abre na recomendação da primeira pergunta.
      expect(byKey('spec-decisions-panel'), findsOneWidget);
      expect(byKey('critique-option-rec'), findsOneWidget);
      expect(find.text('risco P2 rec'), findsOneWidget);
      await tap(tester, 'spec-decision-option-P3-alt1');
      expect(byKey('critique-option-alt1'), findsOneWidget);
      expect(find.text('risco P3 alt1'), findsOneWidget);

      // A decisão já tomada: só o botão, com a estimativa.
      expect(byKey('spec-decision-request-P1'), findsOneWidget);
      expect(find.textContaining('Criticar esta decisão · ≈'), findsOneWidget);
      await tap(tester, 'spec-decision-request-P1');
      expect(p.runner.runs.map((r) => r.request.itemKey), ['P2', 'P3', 'P1']);
      expect(p.runner.runs.last.request.options.single.key, 'decidida');
      expect(
        find.descendant(
          of: byKey('spec-decision-decided-P1'),
          matching: byKey('critique-badge-ok'),
        ),
        findsOneWidget,
      );
      expect(byKey('critique-option-decidida'), findsOneWidget);
    });

    testWidgets('reaberta (app reiniciado): as alternativas e a crítica '
        'guardadas voltam sem gerar nem rodar de novo (R5)', (tester) async {
      final db = memoryDatabase();
      final first = await pumpView(tester, database: db);
      expect(first.runner.runs, hasLength(2));
      // Outro container (o app reaberto) no mesmo banco: o primeiro só sai
      // da árvore; fechá-lo fecharia o banco.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);

      final again = await pumpView(tester, database: db);
      expect(again.options.asked, isEmpty);
      expect(again.runner.runs, isEmpty);
      expect(badgeIn('spec-decision-option-P2-rec', 'grave'), findsOneWidget);
      expect(
        badgeIn('spec-decision-option-P2-alt1', 'atencao'),
        findsOneWidget,
      );
      expect(find.text('Endpoint /frete no backend'), findsWidgets);
    });

    testWidgets('gerando: esqueleto nos selos e o aviso no topo', (
      tester,
    ) async {
      final gate = Completer<void>();
      final p = await pumpView(tester, setup: (r) => r.gate = gate);
      expect(p.runner.runs, hasLength(2));
      expect(byKey('critique-badge-skeleton'), findsNWidgets(4));
      expect(byKey('spec-decisions-overall-generating'), findsOneWidget);
      gate.complete();
      await settle(tester);
      expect(byKey('critique-badge-skeleton'), findsNothing);
      expect(byKey('spec-decisions-overall-text'), findsOneWidget);
    });

    testWidgets('falhou: o motivo e "Tentar de novo" na pergunta', (
      tester,
    ) async {
      final p = await pumpView(
        tester,
        setup: (r) => r.failure = const CritiqueFailure('sem rede'),
      );
      expect(find.text('Não consegui criticar: sem rede'), findsNWidgets(2));
      expect(byKey('spec-decisions-overall'), findsNothing);
      p.runner.failure = null;
      final retry = find.descendant(
        of: byKey('spec-decision-question-P2'),
        matching: byKey('critique-retry'),
      );
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await settle(tester);
      expect(p.runner.runs, hasLength(3));
      expect(p.runner.runs.last.request.itemKey, 'P2');
      expect(badgeIn('spec-decision-option-P2-rec', 'grave'), findsOneWidget);
    });

    testWidgets('decisão tomada que falha: o motivo legível, em linhas', (
      tester,
    ) async {
      final p = await pumpView(tester);
      p.runner.failure = const CritiqueFailure(
        'Falha ao iniciar Codex · Sandbox do Codex indisponível nesta '
        'máquina: ele só roda em worktree com acesso total (YOLO).',
      );
      await tap(tester, 'spec-decision-request-P1');
      final text = find.descendant(
        of: byKey('spec-decision-decided-P1'),
        matching: find.textContaining('Não consegui criticar'),
      );
      expect(text, findsOneWidget);
      // Sem escala: o texto mantém o tamanho e quebra dentro do cartão.
      expect(
        find.ancestor(of: text, matching: find.byType(FittedBox)),
        findsNothing,
      );
      expect(
        tester.getSize(text).width,
        lessThanOrEqualTo(
          tester.getSize(byKey('spec-decision-decided-P1')).width,
        ),
      );
      expect(byKey('spec-decision-retry-P1'), findsOneWidget);
    });

    testWidgets('só a base do app: o aviso com o link para a configuração', (
      tester,
    ) async {
      await pumpView(tester, knowledge: KnowledgeContext.empty);
      expect(byKey('spec-decisions-open-knowledge'), findsOneWidget);
      expect(byKey('critique-only-app-base'), findsOneWidget);
      await tap(tester, 'spec-decisions-open-knowledge');
      expect(byKey('knowledge-base-dialog'), findsOneWidget);
    });

    testWidgets('desligado: a lista como hoje, sem crítica nem execução', (
      tester,
    ) async {
      final p = await pumpView(tester, mode: CritiqueGateMode.off);
      expect(p.runner.runs, isEmpty);
      expect(p.options.asked, isEmpty);
      expect(
        find.text('Onde fica a tabela de preços do frete?'),
        findsOneWidget,
      );
      expect(
        find.text('Calcular o frete no checkout, não a cada item (2026-11-26)'),
        findsOneWidget,
      );
      expect(byKey('spec-decisions-overall'), findsNothing);
      expect(byKey('spec-decisions-panel'), findsNothing);
      expect(byKey('spec-decision-request-P1'), findsNothing);
      expect(byKey('critique-badge-skeleton'), findsNothing);
    });

    testWidgets('Botão: nada roda até "Criticar abordagem"', (tester) async {
      final p = await pumpView(tester, mode: CritiqueGateMode.button);
      expect(p.runner.runs, isEmpty);
      expect(byKey('critique-button'), findsOneWidget);
      expect(byKey('critique-button-estimate'), findsOneWidget);
      await tap(tester, 'critique-button');
      expect(p.runner.runs.single.request.itemKey, 'P2');
      expect(p.runner.runs.single.request.options.map((o) => o.key), [
        'rec',
        'alt1',
      ]);
      expect(badgeIn('spec-decision-option-P2-rec', 'grave'), findsOneWidget);
    });
  });
}
