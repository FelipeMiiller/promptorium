import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/core/claude/readonly_run.dart'
    show PlannerException;
import 'package:promptorium/data/providers.dart';
import 'package:promptorium/features/critique/critique_contract.dart';
import 'package:promptorium/features/critique/critique_models.dart';
import 'package:promptorium/features/critique/critique_schema.dart';
import 'package:promptorium/features/critique/critique_service.dart';

import 'critique_test_helpers.dart';

void main() {
  const knowledge = KnowledgeContext(
    appBase: '## CA-01 Regra de dependência',
    projectIndex: 'docs/arquitetura/camadas.md: PRJ-02 Regra de negócio',
    hasProjectBase: true,
  );

  group('prompt (R1, R2, R8)', () {
    test('leva o gate, as opções, a spec, a base e as instruções', () async {
      final (c, fake) = await critiqueContainer(knowledge: knowledge);
      addTearDown(c.dispose);
      await c.read(critiqueServiceProvider).critique(critiqueRequest());
      final run = fake.runs.single;
      expect(run.schema, same(critiqueSchema));
      expect(run.prompt, contains('Modal de decisão da etapa'));
      expect(run.prompt, contains('Spec SPEC-031 · item R3'));
      expect(run.prompt, contains('- [2] Caso de uso CalcularFrete'));
      expect(run.prompt, contains('(sugerida pelo gate)'));
      expect(run.prompt, contains('  Uma classe no domínio'));
      expect(run.prompt, contains('# SPEC-031 Frete'));
      expect(run.prompt, contains('## CA-01 Regra de dependência'));
      expect(run.prompt, contains('PRJ-02 Regra de negócio'));
      expect(run.prompt, contains('cada chave: 1, 2, 3'));
      expect(run.instructions, contains('só aconselha'));
      expect(run.instructions, contains('"grave" só quando'));
      expect(run.instructions, contains('não se aplica'));
      expect(run.instructions, contains('O projeto prevalece'));
      expect(run.instructions, contains('somente leitura'));
      expect(run.instructions, contains('Nunca grave'));
    });

    test('sem base do projeto, o prompt diz para usar só a do app', () {
      final p = CritiqueService.buildPrompt(
        critiqueRequest(),
        KnowledgeContext.empty,
      );
      expect(p, contains('use só a base do app'));
      expect(p, contains('nenhum tema do app ligado'));
    });

    test('o gate do plano pede a abordagem e as etapas', () {
      final p = CritiqueService.buildPrompt(
        CritiqueRequest(
          workspace: (id: 1, path: '/ws'),
          gate: CritiqueGate.plan,
          itemKey: 'plano',
          title: 'Plano',
          plan: '## Plano\n1. E1 tela',
        ),
        KnowledgeContext.empty,
      );
      expect(p, contains('## Plano\n## Plano\n1. E1 tela'));
      expect(p, contains('key "plano"'));
    });
  });

  group('hash (R5)', () {
    test('muda com a entrada e com a base; não com o provedor', () {
      final a = CritiqueService.inputHash(critiqueRequest(), knowledge);
      expect(CritiqueService.inputHash(critiqueRequest(), knowledge), a);
      expect(
        CritiqueService.inputHash(
          critiqueRequest(specText: 'outra'),
          knowledge,
        ),
        isNot(a),
      );
      expect(
        CritiqueService.inputHash(critiqueRequest(itemKey: 'R4'), knowledge),
        isNot(a),
      );
      expect(
        CritiqueService.inputHash(
          critiqueRequest(),
          const KnowledgeContext(
            appBase: '## CA-01 outra',
            projectIndex: '',
            hasProjectBase: false,
          ),
        ),
        isNot(a),
      );
    });

    test('a estimativa cresce com a entrada', () {
      final small = CritiqueService.estimateTokens(
        critiqueRequest(),
        KnowledgeContext.empty,
      );
      final big = CritiqueService.estimateTokens(
        critiqueRequest(specText: 'x' * 40000),
        KnowledgeContext.empty,
      );
      expect(small, greaterThan(6000));
      expect(big, greaterThan(small));
    });
  });

  group('execução, reuso e force (R3, R5)', () {
    test(
      'parse: só as opções do gate, na ordem do gate; guarda no banco',
      () async {
        final (c, _) = await critiqueContainer();
        addTearDown(c.dispose);
        final out = await c
            .read(critiqueServiceProvider)
            .critique(critiqueRequest());
        expect(out.reused, isFalse);
        expect(out.critique.options.map((o) => o.key), ['1', '2', '3']);
        expect(out.critique.option('1')!.severity, CritiqueSeverity.serious);
        expect(out.critique.provider, 'claude');
        expect(out.critique.model, 'sonnet');
        expect(out.critique.tokens, 2400);
        final row = await c
            .read(approachCritiquesRepoProvider)
            .latest(
              workspaceId: 1,
              specId: null,
              gate: 'stepDecision',
              itemKey: 'R3',
            );
        expect(row, isNotNull);
        expect(row!.inputHash, out.inputHash);
        expect(
          (row.provider, row.model, row.tokens),
          ('claude', 'sonnet', 2400),
        );
      },
    );

    test('a mesma entrada não roda de novo; "Criticar de novo" roda', () async {
      final (c, fake) = await critiqueContainer();
      addTearDown(c.dispose);
      final s = c.read(critiqueServiceProvider);
      await s.critique(critiqueRequest());
      final again = await s.critique(critiqueRequest());
      expect(fake.runs, hasLength(1));
      expect(again.reused, isTrue);
      expect(again.critique.option('2')!.summary, 'Resumo 2');
      expect(again.critique.model, 'sonnet');

      final forced = await s.critique(critiqueRequest(), force: true);
      expect(fake.runs, hasLength(2));
      expect(forced.reused, isFalse);
      // Uma linha por item: "Criticar de novo" substitui.
      final db = c.read(appDatabaseProvider);
      expect(await db.select(db.approachCritiques).get(), hasLength(1));

      // Outra entrada roda e substitui a guardada.
      await s.critique(critiqueRequest(specText: 'mudou'));
      expect(fake.runs, hasLength(3));
      expect(await s.stored(critiqueRequest()), isNull);
    });

    test('a base de conhecimento mudou: roda de novo', () async {
      var kb = KnowledgeContext.empty;
      final (c, fake) = await critiqueContainer(knowledgeOf: () => kb);
      addTearDown(c.dispose);
      final s = c.read(critiqueServiceProvider);
      await s.critique(critiqueRequest());
      await s.critique(critiqueRequest());
      expect(fake.runs, hasLength(1));
      kb = knowledge;
      c.invalidate(critiqueKnowledgeProvider);
      final out = await s.critique(critiqueRequest());
      expect(fake.runs, hasLength(2));
      expect(out.knowledge.hasProjectBase, isTrue);
    });

    test('R6: o ID registrado num risco fica guardado', () async {
      final (c, _) = await critiqueContainer();
      addTearDown(c.dispose);
      final s = c.read(critiqueServiceProvider);
      final out = await s.critique(critiqueRequest());
      await s.registerRisk(
        out.rowId!,
        out.critique,
        optionKey: '2',
        riskIndex: 0,
        registeredId: 'DT-09',
      );
      final again = await s.stored(critiqueRequest());
      expect(again!.critique.option('2')!.risks.first.registeredId, 'DT-09');
    });
  });

  group('falha e cancelamento (R16)', () {
    test('falha do provedor vira CritiqueFailure com o motivo', () async {
      final (c, fake) = await critiqueContainer();
      addTearDown(c.dispose);
      fake.failure = const PlannerException('a cota de 5 horas acabou');
      await expectLater(
        c.read(critiqueServiceProvider).critique(critiqueRequest()),
        throwsA(
          isA<CritiqueFailure>().having(
            (e) => e.reason,
            'reason',
            'a cota de 5 horas acabou',
          ),
        ),
      );
      final db = c.read(appDatabaseProvider);
      expect(await db.select(db.approachCritiques).get(), isEmpty);
    });

    test('resposta fora do formato ou sem as opções falha', () async {
      final (c, fake) = await critiqueContainer();
      addTearDown(c.dispose);
      fake.answer = (_) => 'texto';
      await expectLater(
        c.read(critiqueServiceProvider).critique(critiqueRequest()),
        throwsA(isA<CritiqueFailure>()),
      );
      fake.answer = (_) => {
        'overall': 'x',
        'filesRead': [],
        'options': [
          {'key': '7', 'severity': 'ok'},
        ],
      };
      await expectLater(
        c.read(critiqueServiceProvider).critique(critiqueRequest()),
        throwsA(
          isA<CritiqueFailure>().having(
            (e) => e.reason,
            'reason',
            contains('sem as opções'),
          ),
        ),
      );
    });

    test(
      'o gate fechou no meio: cancela, avisa o provedor e não guarda',
      () async {
        final (c, fake) = await critiqueContainer();
        addTearDown(c.dispose);
        fake.gate = Completer<void>();
        final cancel = Completer<void>();
        final running = c
            .read(critiqueServiceProvider)
            .critique(critiqueRequest(), cancelled: cancel.future);
        await pumpEventQueue();
        expect(fake.runs, hasLength(1));
        cancel.complete();
        await expectLater(running, throwsA(isA<CritiqueCancelled>()));
        expect(fake.sawCancel, isTrue);
        fake.gate!.complete();
        await pumpEventQueue();
        final db = c.read(appDatabaseProvider);
        expect(await db.select(db.approachCritiques).get(), isEmpty);
      },
    );
  });
}
