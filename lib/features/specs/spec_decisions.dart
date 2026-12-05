// SPEC-115 R13 · A crítica nas Decisões da spec: as perguntas em aberto
// (recomendação e alternativas) e as decisões já tomadas de `## Decisões`.
import 'package:flutter/foundation.dart' show immutable;

import '../critique/critique_contract.dart';
import '../critique/critique_models.dart';
import '../critique/critique_service.dart';
import '../critique/critique_state.dart';
import 'spec_answers.dart' show QuestionAlternative;
import 'spec_file.dart';

/// Chave da recomendação da spec na crítica de uma pergunta.
const specDecisionRecommended = 'rec';

/// Chave da única opção de uma decisão já tomada.
const specDecisionDecided = 'decidida';

/// Chave da alternativa [index] (0-based) de uma pergunta: `alt1`, `alt2`…
String specDecisionAlternative(int index) => 'alt${index + 1}';

/// Uma decisão já tomada de `## Decisões` (`- P1 · Calcular no checkout`).
@immutable
class DecidedItem {
  const DecidedItem({required this.id, required this.text});

  final String id;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is DecidedItem && other.id == id && other.text == text;

  @override
  int get hashCode => Object.hash(id, text);
}

final _decidedItem = RegExp(
  r'^[-*]\s+(?:\*\*)?([A-Z]{1,4}-?\d+)(?:\*\*)?\s*(?:·|:|—|-|\.)\s*(.+)$',
);

/// As decisões de `## Decisões`, na ordem; as linhas recuadas de um item
/// entram no texto dele. Sem a seção, nenhuma.
List<DecidedItem> decidedItems(SpecDocument doc) {
  final body = doc.section(SpecDocument.decisionsSection, exact: true);
  if (body == null || body.trim().isEmpty) return const [];
  final out = <({String id, StringBuffer text})>[];
  for (final line in body.split('\n')) {
    if (line.trim().isEmpty) continue;
    final indented = line.startsWith(' ') || line.startsWith('\t');
    final m = indented ? null : _decidedItem.firstMatch(line.trim());
    if (m != null) {
      out.add((id: m.group(1)!, text: StringBuffer(m.group(2)!.trim())));
    } else if (indented && out.isNotEmpty) {
      out.last.text.write(
        ' ${line.trim().replaceFirst(RegExp(r'^[-*]\s+'), '')}',
      );
    }
  }
  return [
    for (final d in out)
      DecidedItem(
        id: d.id,
        text: d.text.toString().replaceAll('**', '').trim(),
      ),
  ];
}

/// O alvo da crítica do item [itemKey] (P-n) da spec [specId].
CritiqueTarget specDecisionTarget(
  int workspaceId,
  int specId,
  String itemKey,
) => (
  workspaceId: workspaceId,
  specId: specId,
  gate: CritiqueGate.specDecisions,
  itemKey: itemKey,
);

/// A entrada da crítica da pergunta em aberto [q] (R13): a recomendação da
/// spec (sugerida) e as alternativas.
CritiqueRequest openQuestionCritiqueRequest({
  required CritiqueWorkspace workspace,
  required int specId,
  required String specCode,
  required String specText,
  required OpenQuestion q,
  List<QuestionAlternative> alternatives = const [],
}) => CritiqueRequest(
  workspace: workspace,
  gate: CritiqueGate.specDecisions,
  itemKey: q.id,
  title: q.text,
  context:
      'Pergunta em aberto ${q.id} da spec. A recomendação é a sugestão que a '
      'própria spec traz; as alternativas foram propostas à parte.',
  options: [
    if (q.suggestion case final s? when s.trim().isNotEmpty)
      CritiqueOption(
        key: specDecisionRecommended,
        title: s.trim(),
        detail: 'Recomendação da spec',
        suggested: true,
      ),
    for (final (i, a) in alternatives.indexed)
      CritiqueOption(
        key: specDecisionAlternative(i),
        title: a.title,
        detail: a.consequence,
      ),
  ],
  specText: specText,
  specId: specId,
  specCode: specCode,
);

/// A entrada da crítica da decisão já tomada [d] (R13: só a pedido).
CritiqueRequest decidedCritiqueRequest({
  required CritiqueWorkspace workspace,
  required int specId,
  required String specCode,
  required String specText,
  required DecidedItem d,
}) => CritiqueRequest(
  workspace: workspace,
  gate: CritiqueGate.specDecisions,
  itemKey: d.id,
  title: 'Decisão ${d.id} já tomada',
  context:
      'A decisão já está em "## Decisões". Critique a abordagem escolhida; '
      'não há alternativas na mesa.',
  options: [
    CritiqueOption(key: specDecisionDecided, title: d.text, suggested: true),
  ],
  specText: specText,
  specId: specId,
  specCode: specCode,
);

/// Quantas opções de [critiques] têm cada gravidade (o topo, R13).
Map<CritiqueSeverity, int> severityCounts(
  Iterable<ApproachCritique> critiques,
) {
  final out = {for (final s in CritiqueSeverity.values) s: 0};
  for (final c in critiques) {
    for (final o in c.options) {
      out[o.severity] = out[o.severity]! + 1;
    }
  }
  return out;
}

/// A leitura geral do topo (R13): a da pergunta com a pior gravidade (a
/// primeira, no empate). Null sem nenhuma crítica pronta.
({String itemKey, String overall})? specDecisionsOverall(
  List<({String itemKey, ApproachCritique critique})> ready,
) {
  ({String itemKey, ApproachCritique critique})? worst;
  for (final r in ready) {
    if (r.critique.overall.trim().isEmpty) continue;
    if (worst == null || r.critique.worst.index > worst.critique.worst.index) {
      worst = r;
    }
  }
  return worst == null
      ? null
      : (itemKey: worst.itemKey, overall: worst.critique.overall);
}
