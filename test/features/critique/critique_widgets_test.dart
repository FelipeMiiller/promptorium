import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/features/critique/critique_models.dart';
import 'package:promptorium/features/critique/critique_state.dart';
import 'package:promptorium/features/critique/widgets/critique_badge.dart';
import 'package:promptorium/features/critique/widgets/critique_button.dart';
import 'package:promptorium/features/critique/widgets/critique_panel.dart';
import 'package:promptorium/ui/theme/tokens.dart';
import 'package:promptorium/ui/theme/app_theme.dart';

const _critique = ApproachCritique(
  overall: 'A regra de frete é do domínio.',
  filesRead: ['lib/cart_widget.dart', 'lib/cep_repository.dart'],
  provider: 'claude',
  model: 'sonnet',
  tokens: 2400,
  options: [
    OptionCritique(
      key: '1',
      summary: 'No widget do carrinho',
      severity: CritiqueSeverity.serious,
    ),
    OptionCritique(
      key: '2',
      summary: 'Caso de uso CalcularFrete',
      severity: CritiqueSeverity.ok,
      pros: ['A regra fica fora da tela.'],
      risks: [
        CritiqueRisk(
          text: 'Mais um arquivo para três linhas.',
          principleId: 'TS-04',
        ),
        CritiqueRisk(text: 'Já registrado.', registeredId: 'DT-09'),
      ],
      principles: [
        CritiquePrinciple(
          id: 'PRJ-02',
          name: 'Regra de negócio em lib/domain/',
          source: CritiquePrincipleSource.project,
          reason: 'o projeto manda',
          file: 'docs/arquitetura/camadas.md',
        ),
        CritiquePrinciple(
          id: 'TS-04',
          name: 'YAGNI',
          source: CritiquePrincipleSource.app,
          reason: 'se o frete ganhar regra por região',
          applies: false,
        ),
      ],
    ),
    OptionCritique(
      key: '3',
      summary: 'No repositório',
      severity: CritiqueSeverity.attention,
    ),
  ],
);

const _ready = CritiqueState(
  status: CritiqueStatus.ready,
  critique: _critique,
  hasProjectBase: true,
);

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(
        body: SingleChildScrollView(child: SizedBox(width: 560, child: child)),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('CritiqueBadge (R2, R16)', () {
    testWidgets('selo por gravidade, esqueleto gerando e nada nos outros', (
      tester,
    ) async {
      await _pump(
        tester,
        Wrap(
          children: [
            for (final k in ['1', '2', '3'])
              CritiqueBadge.forOption(_ready, k, key: ValueKey('b$k')),
            CritiqueBadge.forOption(
              const CritiqueState(status: CritiqueStatus.generating),
              '1',
            ),
            CritiqueBadge.forOption(CritiqueState.off, '1'),
            CritiqueBadge.forOption(
              const CritiqueState(status: CritiqueStatus.failed, failure: 'x'),
              '1',
            ),
            CritiqueBadge.forOption(_ready, '9'),
          ],
        ),
      );
      expect(find.text('GRAVE'), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);
      expect(find.text('ATENÇÃO'), findsOneWidget);
      expect(find.byKey(const ValueKey('critique-badge-skeleton')), findsOne);
      expect(find.bySemanticsLabel('Crítica: grave'), findsOneWidget);
    });

    testWidgets('com onTap, recebe foco de teclado visível e Enter aciona', (
      tester,
    ) async {
      var taps = 0;
      await _pump(
        tester,
        CritiqueBadge(
          severity: CritiqueSeverity.attention,
          onTap: () => taps++,
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump(const Duration(milliseconds: 200));
      final ring = tester.widget<AnimatedContainer>(
        find.descendant(
          of: find.byType(CritiqueFocusable),
          matching: find.byType(AnimatedContainer),
        ),
      );
      // Anel por cima da borda, nunca uma sombra que pinta o fundo (um
      // filho transparente, como a aba "Como a etapa fica", ficava âmbar
      // e o texto sumia).
      final deco = ring.decoration! as BoxDecoration;
      expect(deco.boxShadow, isNull);
      final fg = ring.foregroundDecoration! as BoxDecoration;
      expect((fg.border! as Border).top.color, AppColors.amber);
      expect(fg.color, isNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(taps, 1);
    });
  });

  group('CritiquePanel (R2, R4, R16)', () {
    testWidgets('pronta: leitura geral, prós, riscos, princípios e rodapé', (
      tester,
    ) async {
      var again = 0;
      await _pump(
        tester,
        CritiquePanel(
          state: _ready,
          optionKey: '2',
          onRecritique: () => again++,
          riskActions: (context, option, i, risk) => TextButton(
            key: ValueKey('debt-${option.key}-$i'),
            onPressed: () {},
            child: const Text('Registrar como débito'),
          ),
        ),
      );
      expect(find.text('LEITURA GERAL DA CRÍTICA'), findsOneWidget);
      expect(find.text('A regra de frete é do domínio.'), findsOneWidget);
      expect(find.text('2 · Caso de uso CalcularFrete'), findsOneWidget);
      expect(find.text('A FAVOR'), findsOneWidget);
      expect(find.text('A regra fica fora da tela.'), findsOneWidget);
      expect(find.text('Mais um arquivo para três linhas.'), findsOneWidget);
      expect(find.text('→ DT-09'), findsOneWidget);
      expect(find.byKey(const ValueKey('debt-2-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('debt-2-1')), findsOneWidget);
      expect(find.text('PRJ-02'), findsOneWidget);
      expect(find.text('projeto'), findsOneWidget);
      expect(find.text('app'), findsOneWidget);
      expect(find.text('docs/arquitetura/camadas.md'), findsOneWidget);
      expect(
        find.textContaining('não se aplica', findRichText: true),
        findsOneWidget,
      );
      // Só a opção 2.
      expect(find.text('1 · No widget do carrinho'), findsNothing);
      expect(
        find.textContaining('lib/cart_widget.dart', findRichText: true),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('critique-footer'))).data,
        'Claude Code · sonnet · 2 mil tokens · somente leitura',
      );
      await tester.ensureVisible(find.text('Criticar de novo'));
      await tester.pump();
      await tester.tap(find.text('Criticar de novo'));
      expect(again, 1);
      expect(
        find.byKey(const ValueKey('critique-only-app-base')),
        findsNothing,
      );
    });

    testWidgets('chave interna (rec, alt1) não aparece no título da opção', (
      tester,
    ) async {
      await _pump(
        tester,
        const CritiquePanel(
          state: CritiqueState(
            status: CritiqueStatus.ready,
            critique: ApproachCritique(
              overall: '',
              options: [
                OptionCritique(
                  key: 'rec',
                  summary: 'Caso de uso',
                  severity: CritiqueSeverity.ok,
                ),
                OptionCritique(
                  key: 'R3',
                  summary: 'Etapa da tela',
                  severity: CritiqueSeverity.attention,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Caso de uso'), findsOneWidget);
      expect(find.text('rec · Caso de uso'), findsNothing);
      expect(find.text('R3 · Etapa da tela'), findsOneWidget);
      expect(critiqueKeyIsLabel('2'), isTrue);
      expect(critiqueKeyIsLabel('alt1'), isFalse);
      expect(critiqueKeyIsLabel('plano'), isFalse);
    });

    testWidgets('sem opção escolhida mostra todas; guardada no rodapé', (
      tester,
    ) async {
      await _pump(
        tester,
        CritiquePanel(
          state: const CritiqueState(
            status: CritiqueStatus.ready,
            critique: _critique,
            reused: true,
          ),
        ),
      );
      for (final k in ['1', '2', '3']) {
        expect(find.byKey(ValueKey('critique-option-$k')), findsOneWidget);
      }
      expect(find.textContaining('· guardada'), findsOneWidget);
    });

    testWidgets('gerando: esqueleto e Parar', (tester) async {
      var stopped = 0;
      await _pump(
        tester,
        CritiquePanel(
          state: const CritiqueState(status: CritiqueStatus.generating),
          onCancel: () => stopped++,
        ),
      );
      expect(find.byKey(const ValueKey('critique-generating')), findsOne);
      await tester.tap(find.text('Parar'));
      expect(stopped, 1);
    });

    testWidgets('falhou: motivo e "Tentar de novo"', (tester) async {
      var retried = 0;
      await _pump(
        tester,
        CritiquePanel(
          state: const CritiqueState(
            status: CritiqueStatus.failed,
            failure: 'a cota de 5 horas do Claude Code acabou',
          ),
          onRetry: () => retried++,
        ),
      );
      expect(
        find.text(
          'Não consegui criticar: a cota de 5 horas do Claude Code acabou',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Tentar de novo'));
      expect(retried, 1);
    });

    testWidgets('"Tentar de novo" pelo teclado: Tab e espaço', (tester) async {
      var retried = 0;
      await _pump(
        tester,
        CritiquePanel(
          state: const CritiqueState(
            status: CritiqueStatus.failed,
            failure: 'x',
          ),
          onRetry: () => retried++,
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(retried, 1);
    });

    testWidgets('sem base do projeto: "Só a base do app" com o link', (
      tester,
    ) async {
      var opened = 0;
      await _pump(
        tester,
        CritiquePanel(
          state: const CritiqueState(
            status: CritiqueStatus.ready,
            critique: _critique,
            hasProjectBase: false,
          ),
          onOpenKnowledgeBase: () => opened++,
        ),
      );
      expect(find.text('SÓ A BASE DO APP'), findsOneWidget);
      await tester.ensureVisible(find.text('Configurar a base'));
      await tester.pump();
      await tester.tap(find.text('Configurar a base'));
      expect(opened, 1);
    });

    testWidgets('desligado e idle: nada', (tester) async {
      await _pump(
        tester,
        const Column(
          children: [
            CritiquePanel(state: CritiqueState.off),
            CritiquePanel(state: CritiqueState.idle(hasProjectBase: false)),
          ],
        ),
      );
      expect(find.byKey(const ValueKey('critique-panel')), findsNothing);
    });
  });

  group('CritiqueButton (R11)', () {
    testWidgets('mostra a estimativa e só aparece no idle', (tester) async {
      var pressed = 0;
      await _pump(
        tester,
        Column(
          children: [
            CritiqueButton.forState(
              const CritiqueState.idle(estimatedTokens: 9200),
              onPressed: () => pressed++,
            ),
            CritiqueButton.forState(_ready, onPressed: () => pressed++),
            CritiqueButton.forState(CritiqueState.off, onPressed: () {}),
          ],
        ),
      );
      expect(find.text('Criticar abordagem'), findsOneWidget);
      expect(find.text('≈ 9 mil tokens'), findsOneWidget);
      await tester.tap(find.text('Criticar abordagem'));
      expect(pressed, 1);
      expect(
        find.bySemanticsLabel('Criticar abordagem, ≈ 9 mil tokens'),
        findsOneWidget,
      );
    });

    testWidgets('ocupado não aciona', (tester) async {
      var pressed = 0;
      await _pump(
        tester,
        CritiqueButton(onPressed: () => pressed++, busy: true),
      );
      await tester.tap(find.text('Criticar abordagem'));
      expect(pressed, 0);
    });
  });
}
