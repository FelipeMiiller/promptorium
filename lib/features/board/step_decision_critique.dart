// SPEC-115 R12 · A crítica de abordagem no modal de decisão da etapa
// (SPEC-033): a entrada de cada decisão, o alvo e o que vai ao agente quando
// a pessoa marca "Enviar a crítica ao agente".
import '../../data/providers.dart';
import '../critique/critique_contract.dart';
import '../critique/critique_models.dart';
import '../critique/critique_service.dart';
import '../critique/critique_state.dart';
import 'board_rules.dart' show StepView;
import 'step_decision.dart';
import 'step_decision_choices.dart';

/// Chave da opção da linha [row] (0-based) na crítica: o número da tecla.
String stepDecisionCritiqueOption(int row) => '${row + 1}';

/// Item da crítica da decisão [index] de [stepId]: `R3` quando a etapa tem
/// uma decisão só, `R3·2` para a segunda de várias.
String stepDecisionCritiqueItem(String stepId, int index, int count) =>
    count <= 1 ? stepId : '$stepId·${index + 1}';

/// O alvo da crítica da decisão [index] (o mesmo de [critiqueTargetOf] da
/// entrada de [stepDecisionCritiqueRequest]).
CritiqueTarget stepDecisionCritiqueTarget(
  Spec spec,
  String stepId,
  int index,
  int count,
) => (
  workspaceId: spec.workspaceId,
  specId: spec.id,
  gate: CritiqueGate.stepDecision,
  itemKey: stepDecisionCritiqueItem(stepId, index, count),
);

/// A entrada da crítica da decisão [index] de [step] (R1, R12): a pergunta,
/// o que aconteceu, as opções na ordem das teclas e a spec.
CritiqueRequest stepDecisionCritiqueRequest({
  required CritiqueWorkspace workspace,
  required Spec spec,
  required StepView step,
  required StepDecisionResult result,
  required int index,
  String specText = '',
}) {
  final decision = result.decisions[index];
  final count = result.decisions.length;
  return CritiqueRequest(
    workspace: workspace,
    gate: CritiqueGate.stepDecision,
    itemKey: stepDecisionCritiqueItem(step.id, index, count),
    title: decision.question.isEmpty
        ? 'Etapa ${step.id}: ${step.text}'
        : decision.question,
    context: [
      'Etapa ${step.id} · ${step.text}',
      if (result.summary.trim().isNotEmpty)
        'O que aconteceu: ${result.summary.trim()}',
    ].join('\n'),
    options: [
      for (final (i, o) in decision.options.indexed)
        CritiqueOption(
          key: stepDecisionCritiqueOption(i),
          title: o.title,
          detail: [
            '${o.kind.label}${o.consequence.isEmpty ? '' : ': ${o.consequence}'}',
            if (o.change.trim().isNotEmpty) o.change.trim(),
            for (final s in o.split) '- subetapa: $s',
          ].join('\n'),
          suggested: o.suggested,
        ),
    ],
    specText: specText,
    specId: spec.id,
    specCode: spec.code,
  );
}

/// A crítica da opção escolhida em [choice], quando há ("Outra resposta" não
/// tem): a linha da opção em [decision] dá a chave.
OptionCritique? stepDecisionChosenCritique(
  StepDecisionChoice choice,
  StepDecision? decision,
  CritiqueState? state,
) {
  final option = choice.option;
  final critique = state?.isReady == true ? state!.critique : null;
  if (option == null || decision == null || critique == null) return null;
  final row = decision.options.indexWhere((o) => o.title == option.title);
  if (row < 0) return null;
  return critique.option(stepDecisionCritiqueOption(row));
}

/// O que segue ao fim da mensagem quando a pessoa marca "Enviar a crítica
/// ao agente" (R12); vazio sem crítica. A crítica só aconselha: a decisão
/// já está tomada.
String stepDecisionCritiqueNote(
  List<StepDecisionChoice> choices,
  Map<int, OptionCritique> critiques,
) {
  final lines = <String>[];
  for (final c in choices) {
    final o = critiques[c.decision];
    if (o == null) continue;
    final principles = [
      for (final p in o.principles)
        if (p.applies) '${p.id} (${p.source.label})',
    ];
    lines.add(
      [
        '- ${c.title}: ${o.severity.label.toLowerCase()}'
            '${o.summary.isEmpty ? '' : ' · ${o.summary}'}',
        for (final r in o.risks) '  - risco: ${r.text}',
        if (principles.isNotEmpty) '  - princípios: ${principles.join(', ')}',
      ].join('\n'),
    );
  }
  if (lines.isEmpty) return '';
  return 'Crítica de abordagem da opção escolhida (só aconselha; a decisão '
      'acima vale):\n${lines.join('\n')}';
}
