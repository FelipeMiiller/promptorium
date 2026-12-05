import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/core/claude/readonly_run.dart'
    show PlannerException;
import 'package:promptorium/data/providers.dart';
import 'package:promptorium/data/repos/app_settings_repo.dart';
import 'package:promptorium/features/critique/critique_contract.dart';
import 'package:promptorium/features/critique/critique_state.dart';

import 'critique_test_helpers.dart';

void main() {
  group('preferências por gate (R11)', () {
    test('padrão de fábrica, gravar e voltar ao padrão por projeto', () async {
      final (c, _) = await critiqueContainer();
      addTearDown(c.dispose);
      CritiqueGateMode mode(int ws, CritiqueGate g) =>
          c.read(critiqueGateModeProvider((workspaceId: ws, gate: g)));
      expect(mode(1, CritiqueGate.stepDecision), CritiqueGateMode.automatic);
      expect(mode(1, CritiqueGate.specDecisions), CritiqueGateMode.automatic);
      expect(mode(1, CritiqueGate.miniPlanning), CritiqueGateMode.button);
      expect(mode(1, CritiqueGate.plan), CritiqueGateMode.button);

      final settings = c.read(appSettingsProvider.notifier);
      await setCritiqueGateMode(
        settings,
        1,
        CritiqueGate.plan,
        CritiqueGateMode.off,
      );
      expect(mode(1, CritiqueGate.plan), CritiqueGateMode.off);
      // Outro projeto segue o padrão.
      expect(mode(2, CritiqueGate.plan), CritiqueGateMode.button);
      final repo = AppSettingsRepo(c.read(appDatabaseProvider));
      expect(await repo.get('critica.gate.1.plan'), 'off');

      // O modo de fábrica apaga a chave.
      await setCritiqueGateMode(
        settings,
        1,
        CritiqueGate.plan,
        CritiqueGateMode.button,
      );
      expect(await repo.get('critica.gate.1.plan'), isNull);
      expect(mode(1, CritiqueGate.plan), CritiqueGateMode.button);

      // Valor inválido = padrão.
      expect(
        critiqueGateModeFrom(
          {AppSettingKeys.critiqueGateMode(1, 'plan'): 'x'},
          1,
          CritiqueGate.plan,
        ),
        CritiqueGateMode.button,
      );
      expect(
        critiqueGateModeFrom(const {}, null, CritiqueGate.stepDecision),
        CritiqueGateMode.automatic,
      );
    });
  });

  group('controlador (R5, R11, R16)', () {
    CritiqueTarget target([CritiqueGate gate = CritiqueGate.stepDecision]) =>
        critiqueTargetOf(critiqueRequest(gate: gate));

    test('automático: gerando → pronta; a mesma entrada reaproveita', () async {
      final (c, fake) = await critiqueContainer();
      addTearDown(c.dispose);
      final t = target();
      final sub = c.listen(critiqueControllerProvider(t), (_, _) {});
      addTearDown(sub.close);
      fake.gate = Completer<void>();
      final ctl = c.read(critiqueControllerProvider(t).notifier);
      final loading = ctl.load(critiqueRequest());
      await pumpEventQueue();
      expect(c.read(critiqueControllerProvider(t)).isGenerating, isTrue);
      fake.gate!.complete();
      await loading;
      final s = c.read(critiqueControllerProvider(t));
      expect(s.isReady, isTrue);
      expect(s.reused, isFalse);
      expect(s.critique!.option('1')!.summary, 'Resumo 1');
      expect(s.semBaseDoProjeto, isTrue);

      fake.gate = null;
      await ctl.load(critiqueRequest());
      expect(fake.runs, hasLength(1));
      expect(c.read(critiqueControllerProvider(t)).reused, isTrue);

      await ctl.recritique();
      expect(fake.runs, hasLength(2));
      expect(c.read(critiqueControllerProvider(t)).reused, isFalse);
    });

    test('botão: fica em idle com a estimativa até o pedido', () async {
      final (c, fake) = await critiqueContainer();
      addTearDown(c.dispose);
      final t = target(CritiqueGate.miniPlanning);
      final sub = c.listen(critiqueControllerProvider(t), (_, _) {});
      addTearDown(sub.close);
      final ctl = c.read(critiqueControllerProvider(t).notifier);
      await ctl.load(critiqueRequest(gate: CritiqueGate.miniPlanning));
      final idle = c.read(critiqueControllerProvider(t));
      expect(idle.status, CritiqueStatus.idle);
      expect(idle.estimatedTokens, greaterThan(0));
      expect(fake.runs, isEmpty);
      await ctl.request();
      expect(c.read(critiqueControllerProvider(t)).isReady, isTrue);
      expect(fake.runs, hasLength(1));
    });

    test('desligado: nada aparece e nada roda', () async {
      final (c, fake) = await critiqueContainer(
        settings: {AppSettingKeys.critiqueGateMode(1, 'stepDecision'): 'off'},
      );
      addTearDown(c.dispose);
      final t = target();
      final sub = c.listen(critiqueControllerProvider(t), (_, _) {});
      addTearDown(sub.close);
      expect(c.read(critiqueControllerProvider(t)).isOff, isTrue);
      final ctl = c.read(critiqueControllerProvider(t).notifier);
      await ctl.load(critiqueRequest());
      await ctl.request();
      expect(c.read(critiqueControllerProvider(t)).isOff, isTrue);
      expect(c.read(critiqueControllerProvider(t)).semBaseDoProjeto, isFalse);
      expect(fake.runs, isEmpty);
    });

    test('falha: mostra o motivo e "Tentar de novo" roda', () async {
      final (c, fake) = await critiqueContainer();
      addTearDown(c.dispose);
      final t = target();
      final sub = c.listen(critiqueControllerProvider(t), (_, _) {});
      addTearDown(sub.close);
      fake.failure = const PlannerException('o Claude Code não respondeu');
      final ctl = c.read(critiqueControllerProvider(t).notifier);
      await ctl.load(critiqueRequest());
      final failed = c.read(critiqueControllerProvider(t));
      expect(failed.isFailed, isTrue);
      expect(failed.failure, 'o Claude Code não respondeu');
      fake.failure = null;
      await ctl.retry();
      expect(c.read(critiqueControllerProvider(t)).isReady, isTrue);
    });

    test('o gate fechou no meio: a execução é cancelada', () async {
      final (c, fake) = await critiqueContainer();
      addTearDown(c.dispose);
      final t = target();
      final sub = c.listen(critiqueControllerProvider(t), (_, _) {});
      fake.gate = Completer<void>();
      final loading = c
          .read(critiqueControllerProvider(t).notifier)
          .load(critiqueRequest());
      await pumpEventQueue();
      expect(fake.runs, hasLength(1));
      // Ninguém mais observa: o provider autoDispose some e cancela.
      sub.close();
      await pumpEventQueue();
      expect(fake.sawCancel, isTrue);
      fake.gate!.complete();
      await loading;
      final db = c.read(appDatabaseProvider);
      expect(await db.select(db.approachCritiques).get(), isEmpty);
    });

    test('desligar o gate durante a execução cancela e esconde', () async {
      final (c, fake) = await critiqueContainer();
      addTearDown(c.dispose);
      final t = target();
      final sub = c.listen(critiqueControllerProvider(t), (_, _) {});
      addTearDown(sub.close);
      fake.gate = Completer<void>();
      final loading = c
          .read(critiqueControllerProvider(t).notifier)
          .load(critiqueRequest());
      await pumpEventQueue();
      await setCritiqueGateMode(
        c.read(appSettingsProvider.notifier),
        1,
        CritiqueGate.stepDecision,
        CritiqueGateMode.off,
      );
      await pumpEventQueue();
      expect(fake.sawCancel, isTrue);
      expect(c.read(critiqueControllerProvider(t)).isOff, isTrue);
      fake.gate!.complete();
      await loading;
      expect(c.read(critiqueControllerProvider(t)).isOff, isTrue);
    });

    test('com base do projeto, sem aviso "Só a base do app"', () async {
      final (c, _) = await critiqueContainer(
        knowledge: const KnowledgeContext(
          appBase: 'a',
          projectIndex: 'p',
          hasProjectBase: true,
        ),
      );
      addTearDown(c.dispose);
      final t = target();
      final sub = c.listen(critiqueControllerProvider(t), (_, _) {});
      addTearDown(sub.close);
      await c
          .read(critiqueControllerProvider(t).notifier)
          .load(critiqueRequest());
      expect(c.read(critiqueControllerProvider(t)).semBaseDoProjeto, isFalse);
    });
  });
}
