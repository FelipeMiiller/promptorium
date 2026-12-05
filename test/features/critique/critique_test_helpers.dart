import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:promptorium/data/providers.dart';
import 'package:promptorium/features/critique/critique_contract.dart';
import 'package:promptorium/features/critique/critique_service.dart';

import '../../helpers/test_db.dart';

/// Provedor falso da crítica: grava as execuções e responde [answer], ou
/// espera [gate] quando dado, ou falha com [failure].
class FakeCritiqueRunner {
  final runs = <CritiqueRun>[];
  Object? Function(CritiqueRun run)? answer;
  Completer<void>? gate;
  Object? failure;
  bool sawCancel = false;

  Future<CritiqueRunOutput> call(CritiqueRun run) async {
    runs.add(run);
    unawaited(run.cancelled?.then((_) => sawCancel = true));
    if (gate case final g?) await g.future;
    if (failure case final f?) throw f;
    return (
      data: (answer ?? defaultAnswer)(run),
      provider: 'claude',
      model: 'sonnet',
      tokens: 2400,
    );
  }

  static Object? defaultAnswer(CritiqueRun run) => {
    'overall': 'A opção 2 segue a regra do projeto.',
    'filesRead': ['lib/cart_widget.dart'],
    'options': [
      for (final o in run.request.options)
        {
          'key': o.key,
          'summary': 'Resumo ${o.key}',
          'pros': ['bom'],
          'risks': [
            {'text': 'risco ${o.key}', 'principle': 'TS-04'},
          ],
          'principles': [
            {
              'id': 'CA-01',
              'name': 'Regra de dependência',
              'source': 'app',
              'reason': 'motivo',
              'file': '',
              'applies': true,
            },
          ],
          'severity': o.key == '1' ? 'grave' : 'ok',
        },
      // Opção que o gate não tem: some.
      {
        'key': '9',
        'summary': 'x',
        'pros': [],
        'risks': [],
        'principles': [],
        'severity': 'ok',
      },
    ],
  };
}

/// Container com banco em memória, um workspace (id 1) e o provedor falso.
Future<(ProviderContainer, FakeCritiqueRunner)> critiqueContainer({
  KnowledgeContext knowledge = KnowledgeContext.empty,
  KnowledgeContext Function()? knowledgeOf,
  Map<String, String> settings = const {},
}) async {
  final db = memoryDatabase();
  await db
      .into(db.workspaces)
      .insert(WorkspacesCompanion.insert(path: '/ws', name: 'ws'));
  for (final e in settings.entries) {
    await db
        .into(db.appSettings)
        .insert(AppSettingsCompanion.insert(key: e.key, value: e.value));
  }
  final fake = FakeCritiqueRunner();
  final c = ProviderContainer(
    overrides: [
      databaseOverride(db),
      critiqueRunnerProvider.overrideWithValue(fake.call),
      critiqueKnowledgeProvider.overrideWith(
        (ref, ws) async => knowledgeOf?.call() ?? knowledge,
      ),
    ],
  );
  await c.read(appSettingsProvider.notifier).load();
  return (c, fake);
}

CritiqueRequest critiqueRequest({
  CritiqueGate gate = CritiqueGate.stepDecision,
  String itemKey = 'R3',
  String title = 'Onde calcular o frete?',
  String specText = '# SPEC-031 Frete',
  List<CritiqueOption>? options,
  int? specId,
}) => CritiqueRequest(
  workspace: (id: 1, path: '/ws'),
  gate: gate,
  itemKey: itemKey,
  title: title,
  context: 'O agente parou: o cálculo pode ficar em três lugares.',
  options:
      options ??
      const [
        CritiqueOption(key: '1', title: 'No widget do carrinho'),
        CritiqueOption(
          key: '2',
          title: 'Caso de uso CalcularFrete',
          detail: 'Uma classe no domínio',
          suggested: true,
        ),
        CritiqueOption(key: '3', title: 'No repositório dos CEPs'),
      ],
  specText: specText,
  specId: specId,
  specCode: 'SPEC-031',
);
