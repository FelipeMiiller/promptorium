// SPEC-115 R13 · A aba "Decisões" da spec: as perguntas em aberto com a
// recomendação e as alternativas, cada opção com o selo da crítica; as
// decisões já tomadas de `## Decisões`, criticadas só a pedido; e, no topo,
// a leitura geral da abordagem. A crítica só aconselha (R3): nada aqui muda
// a spec.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../../ui/theme/tokens.dart';
import '../../critique/critique_contract.dart';
import '../../critique/critique_models.dart';
import '../../critique/critique_service.dart';
import '../../critique/critique_state.dart';
import '../../critique/widgets/critique_badge.dart';
import '../../critique/widgets/critique_button.dart';
import '../../critique/widgets/critique_panel.dart';
import '../../critique/widgets/knowledge_base_dialog.dart';
import '../spec_answers.dart';
import '../spec_decisions.dart';
import '../spec_file.dart';

/// Largura do painel da crítica, à direita.
const _panelWidth = 360.0;

/// Abaixo disso o painel vai para baixo da lista.
const _sideBySideMinWidth = 760.0;

const _label = TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w700,
  letterSpacing: 0.6,
  color: AppColors.textSecondary,
);
const _note = TextStyle(fontSize: 12, color: AppColors.textSecondary);

/// O que está aberto no painel: o item (P-n) e a opção.
typedef _Selection = ({String item, String option});

class SpecDecisionsView extends ConsumerStatefulWidget {
  const SpecDecisionsView({
    super.key,
    required this.ws,
    required this.spec,
    required this.text,
  });

  final Workspace ws;
  final Spec spec;

  /// O texto atual da spec (o do editor).
  final String text;

  @override
  ConsumerState<SpecDecisionsView> createState() => _SpecDecisionsViewState();
}

class _SpecDecisionsViewState extends ConsumerState<SpecDecisionsView> {
  /// As alternativas de cada pergunta (pela assinatura da pergunta).
  final _alternatives = <String, List<QuestionAlternative>>{};

  /// Perguntas cujas alternativas estão sendo propostas antes da crítica.
  final _preparing = <String>{};

  /// A última entrada carregada de cada item: só recarrega se mudar.
  final _synced = <String, String>{};

  /// Estimativa de tokens das decisões já tomadas, no modo Automático.
  final _estimates = <String, int>{};

  _Selection? _selection;

  CritiqueWorkspace get _ws => (id: widget.ws.id, path: widget.ws.path);
  Spec get _spec => widget.spec;

  CritiqueGateMode get _mode => ref.watch(
    critiqueGateModeProvider((
      workspaceId: widget.ws.id,
      gate: CritiqueGate.specDecisions,
    )),
  );

  CritiqueTarget _target(String item) =>
      specDecisionTarget(widget.ws.id, _spec.id, item);

  CritiqueController _controller(String item) =>
      ref.read(critiqueControllerProvider(_target(item)).notifier);

  String _signature(OpenQuestion q) => '${q.id}|${q.text}|${q.suggestion}';

  CritiqueRequest _questionRequest(OpenQuestion q) =>
      openQuestionCritiqueRequest(
        workspace: _ws,
        specId: _spec.id,
        specCode: _spec.code,
        specText: widget.text,
        q: q,
        alternatives: _alternatives[_signature(q)] ?? const [],
      );

  CritiqueRequest _decidedRequest(DecidedItem d) => decidedCritiqueRequest(
    workspace: _ws,
    specId: _spec.id,
    specCode: _spec.code,
    specText: widget.text,
    d: d,
  );

  /// As alternativas da pergunta: as mesmas de "Responder perguntas"
  /// (guardadas por pergunta). Falhar = criticar só a recomendação.
  Future<void> _ensureAlternatives(OpenQuestion q) async {
    final sig = _signature(q);
    if (_alternatives.containsKey(sig)) return;
    // R5: as alternativas só vivem na memória; as da última crítica
    // guardada desta pergunta (com a mesma recomendação) voltam daqui, e a
    // crítica guardada aparece sem gerar alternativas nem criticar de novo.
    final kept = await _storedAlternatives(q);
    if (kept != null) {
      _alternatives[sig] = kept;
      return;
    }
    List<QuestionAlternative> alts;
    try {
      alts = await ref
          .read(specQuestionOptionsProvider)
          .forQuestion(widget.ws, _spec.id, widget.text, q);
    } catch (e) {
      debugPrint('decisões: alternativas de ${q.id}: $e');
      alts = const [];
    }
    _alternatives[sig] = alts;
  }

  /// As alternativas da última crítica guardada de [q], quando ela criticou
  /// a mesma recomendação. Null sem crítica guardada ou sem alternativas.
  Future<List<QuestionAlternative>?> _storedAlternatives(OpenQuestion q) async {
    try {
      final options = await ref
          .read(critiqueServiceProvider)
          .lastInputOptions(
            workspace: _ws,
            specId: _spec.id,
            gate: CritiqueGate.specDecisions,
            itemKey: q.id,
          );
      final rec = options
          .where((o) => o.key == specDecisionRecommended)
          .firstOrNull;
      if (rec == null || rec.title != (q.suggestion ?? '').trim()) return null;
      final alts = [
        for (final o in options)
          if (o.key != specDecisionRecommended)
            QuestionAlternative(title: o.title, consequence: o.detail),
      ];
      return alts.isEmpty ? null : alts;
    } catch (e) {
      debugPrint('decisões: alternativas guardadas de ${q.id}: $e');
      return null;
    }
  }

  /// Carrega a crítica de cada item no modo do gate (R11, R13), depois do
  /// quadro que já observa os alvos.
  void _syncSoon(
    List<OpenQuestion> questions,
    List<DecidedItem> decided,
    CritiqueGateMode mode,
  ) {
    final todo = <VoidCallback>[];
    for (final q in questions) {
      final sig = '${_signature(q)}|${widget.text.hashCode}|${mode.key}';
      if (_synced[q.id] == sig) continue;
      _synced[q.id] = sig;
      todo.add(() => unawaited(_loadQuestion(q, mode)));
    }
    for (final d in decided) {
      final sig = '${d.id}|${d.text}|${widget.text.hashCode}|${mode.key}';
      if (_synced['d:${d.id}'] == sig) continue;
      _synced['d:${d.id}'] = sig;
      todo.add(() => unawaited(_loadDecided(d, mode)));
    }
    if (todo.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final f in todo) {
        f();
      }
    });
  }

  Future<void> _loadQuestion(OpenQuestion q, CritiqueGateMode mode) async {
    if (mode == CritiqueGateMode.automatic) {
      setState(() => _preparing.add(q.id));
      await _ensureAlternatives(q);
      if (!mounted) return;
      setState(() => _preparing.remove(q.id));
    }
    if (!mounted) return;
    final request = _questionRequest(q);
    if (request.options.isEmpty) return;
    await _controller(q.id).load(request);
  }

  /// R13: uma decisão já tomada só é criticada a pedido. No Automático, só
  /// a crítica guardada aparece sozinha; no Botão, `load` já faz isso.
  Future<void> _loadDecided(DecidedItem d, CritiqueGateMode mode) async {
    final request = _decidedRequest(d);
    if (mode != CritiqueGateMode.automatic) {
      await _controller(d.id).load(request);
      return;
    }
    final service = ref.read(critiqueServiceProvider);
    try {
      if (await service.stored(request) != null) {
        if (mounted) await _controller(d.id).request(request);
        return;
      }
      final knowledge = await service.knowledgeFor(request);
      if (!mounted) return;
      setState(
        () => _estimates[d.id] = CritiqueService.estimateTokens(
          request,
          knowledge,
        ),
      );
    } catch (e) {
      debugPrint('decisões: crítica guardada de ${d.id}: $e');
    }
  }

  /// "Criticar abordagem" de uma pergunta (modo Botão): as alternativas
  /// primeiro, depois a crítica.
  Future<void> _requestQuestion(OpenQuestion q) async {
    setState(() => _preparing.add(q.id));
    await _ensureAlternatives(q);
    if (!mounted) return;
    setState(() => _preparing.remove(q.id));
    final request = _questionRequest(q);
    if (request.options.isEmpty) return;
    await _controller(q.id).request(request);
  }

  void _select(String item, String option) =>
      setState(() => _selection = (item: item, option: option));

  void _openKnowledgeBase() =>
      unawaited(showKnowledgeBaseDialog(context, widget.ws));

  @override
  Widget build(BuildContext context) {
    final doc = SpecDocument.parse(widget.text);
    final questions = doc.openQuestions;
    final openIds = {for (final q in questions) q.id};
    final decided = [
      for (final d in decidedItems(doc))
        if (!openIds.contains(d.id)) d,
    ];
    final mode = _mode;
    final on = mode != CritiqueGateMode.off;
    final states = <String, CritiqueState>{
      if (on) ...{
        for (final q in questions)
          q.id: ref.watch(critiqueControllerProvider(_target(q.id))),
        for (final d in decided)
          d.id: ref.watch(critiqueControllerProvider(_target(d.id))),
      },
    };
    if (on) _syncSoon(questions, decided, mode);

    final selection = _selection ?? _defaultSelection(questions, states);
    final list = _list(questions, decided, states, selection, on);
    final panel = on && selection != null
        ? _Panel(
            selection: selection,
            title: _optionTitle(questions, decided, selection),
            state: states[selection.item],
            preparing: _preparing.contains(selection.item),
            buttonMode: mode == CritiqueGateMode.button,
            onRequest: () => _requestItem(questions, decided, selection.item),
            onRecritique: () =>
                unawaited(_controller(selection.item).recritique()),
            onRetry: () => unawaited(_controller(selection.item).retry()),
            onCancel: _controller(selection.item).cancel,
            onOpenKnowledgeBase: _openKnowledgeBase,
          )
        : null;

    return ColoredBox(
      key: const ValueKey('spec-decisions-view'),
      color: AppColors.background,
      child: LayoutBuilder(
        builder: (context, c) {
          final side = c.maxWidth >= _sideBySideMinWidth;
          final header = on
              ? _Overall(
                  questions: questions,
                  states: states,
                  preparing: _preparing.isNotEmpty,
                  onOpenKnowledgeBase: _openKnowledgeBase,
                )
              : null;
          if (!side || panel == null) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (header != null) ...[header, const SizedBox(height: 14)],
                  list,
                  if (panel != null) ...[const SizedBox(height: 16), panel],
                ],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (header != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                  child: header,
                ),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: list,
                      ),
                    ),
                    Container(
                      width: _panelWidth,
                      decoration: const BoxDecoration(
                        color: AppColors.panel,
                        border: Border(
                          left: BorderSide(color: AppColors.border),
                        ),
                      ),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: panel,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _requestItem(
    List<OpenQuestion> questions,
    List<DecidedItem> decided,
    String item,
  ) {
    final q = questions.where((q) => q.id == item).firstOrNull;
    if (q != null) {
      unawaited(_requestQuestion(q));
      return;
    }
    final d = decided.where((d) => d.id == item).firstOrNull;
    if (d != null) unawaited(_controller(d.id).request(_decidedRequest(d)));
  }

  /// A primeira pergunta, na recomendação (ou na primeira opção).
  _Selection? _defaultSelection(
    List<OpenQuestion> questions,
    Map<String, CritiqueState> states,
  ) {
    final q = questions.firstOrNull;
    if (q == null) return null;
    return (
      item: q.id,
      option: q.suggestion == null
          ? specDecisionAlternative(0)
          : specDecisionRecommended,
    );
  }

  String _optionTitle(
    List<OpenQuestion> questions,
    List<DecidedItem> decided,
    _Selection s,
  ) {
    final q = questions.where((q) => q.id == s.item).firstOrNull;
    if (q != null) {
      if (s.option == specDecisionRecommended) return q.suggestion ?? '';
      final alts = _alternatives[_signature(q)] ?? const [];
      final i = int.tryParse(s.option.replaceFirst('alt', '')) ?? 0;
      return i >= 1 && i <= alts.length ? alts[i - 1].title : '';
    }
    return decided.where((d) => d.id == s.item).firstOrNull?.text ?? '';
  }

  Widget _list(
    List<OpenQuestion> questions,
    List<DecidedItem> decided,
    Map<String, CritiqueState> states,
    _Selection? selection,
    bool on,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        header: true,
        child: Text('PERGUNTAS EM ABERTO · ${questions.length}', style: _label),
      ),
      const SizedBox(height: 8),
      if (questions.isEmpty)
        const Text('Nenhuma pergunta em aberto.', style: _note),
      for (final q in questions) ...[
        _QuestionCard(
          key: ValueKey('spec-decision-question-${q.id}'),
          question: q,
          alternatives: _alternatives[_signature(q)] ?? const [],
          state: states[q.id],
          preparing: _preparing.contains(q.id),
          selected: selection?.item == q.id ? selection!.option : null,
          onSelect: on ? (option) => _select(q.id, option) : null,
          onRetry: () => unawaited(_controller(q.id).retry()),
        ),
        const SizedBox(height: 10),
      ],
      const SizedBox(height: 8),
      Semantics(
        header: true,
        child: Text('DECISÕES · ${decided.length}', style: _label),
      ),
      const SizedBox(height: 8),
      if (decided.isEmpty)
        const Text('Nenhuma decisão tomada ainda.', style: _note)
      else
        _DecidedCard(
          items: decided,
          states: states,
          estimates: _estimates,
          on: on,
          selected: selection?.item,
          onSelect: (id) => _select(id, specDecisionDecided),
          onRequest: (d) {
            _select(d.id, specDecisionDecided);
            unawaited(_controller(d.id).request(_decidedRequest(d)));
          },
        ),
    ],
  );
}

/// "Leitura geral da abordagem" no topo (R13): a leitura da pergunta mais
/// grave e a contagem de selos; os estados de R16.
class _Overall extends StatelessWidget {
  const _Overall({
    required this.questions,
    required this.states,
    required this.preparing,
    required this.onOpenKnowledgeBase,
  });

  final List<OpenQuestion> questions;
  final Map<String, CritiqueState> states;
  final bool preparing;
  final VoidCallback onOpenKnowledgeBase;

  @override
  Widget build(BuildContext context) {
    final ready = [
      for (final q in questions)
        if (states[q.id] case final s? when s.isReady)
          (itemKey: q.id, critique: s.critique!),
    ];
    final generating =
        preparing || questions.any((q) => states[q.id]?.isGenerating ?? false);
    final overall = specDecisionsOverall(ready);
    final noBase = [for (final q in questions) ?states[q.id]]
        .any((s) => (s.isReady || s.isGenerating) && s.semBaseDoProjeto);
    if (overall == null && !generating) return const SizedBox.shrink();
    final counts = severityCounts([for (final r in ready) r.critique]);
    return Container(
      key: const ValueKey('spec-decisions-overall'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.lilac.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.lilac.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Semantics(
                header: true,
                child: const Text(
                  'LEITURA GERAL DA ABORDAGEM',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: AppColors.lilac,
                  ),
                ),
              ),
              if (ready.isNotEmpty)
                Wrap(
                  spacing: 6,
                  children: [
                    for (final s in CritiqueSeverity.values.reversed)
                      if (counts[s]! > 0)
                        _CountChip(severity: s, n: counts[s]!),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (overall != null)
            Text(
              questions.length > 1
                  ? '${overall.overall} (a partir da ${overall.itemKey})'
                  : overall.overall,
              key: const ValueKey('spec-decisions-overall-text'),
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: AppColors.text,
              ),
            )
          else
            const Text(
              'Criticando as decisões… a spec continua editável.',
              key: ValueKey('spec-decisions-overall-generating'),
              style: _note,
            ),
          if (noBase) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Só a base do app.', style: _note),
                CritiqueFocusable(
                  key: const ValueKey('spec-decisions-open-knowledge'),
                  onTap: onOpenKnowledgeBase,
                  semanticLabel: 'Configurar a base de conhecimento',
                  borderRadius: BorderRadius.circular(3),
                  child: const ExcludeSemantics(
                    child: Text(
                      'Projeto › Configuração',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.amberLight,
                        decoration: TextDecoration.underline,
                        decorationColor: AppColors.amberLight,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({required this.severity, required this.n});

  final CritiqueSeverity severity;
  final int n;

  @override
  Widget build(BuildContext context) {
    final color = critiqueSeverityColor(severity);
    return Container(
      key: ValueKey('spec-decisions-count-${severity.key}'),
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: color.withValues(alpha: 0.75)),
      ),
      // Sem `alignment` no Container: dentro do Wrap ele ocuparia a largura
      // toda. O Center com widthFactor 1 só centraliza na altura.
      child: Center(
        widthFactor: 1,
        child: Text(
          '$n ${severity.label.toUpperCase()}',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
            color: color,
          ),
        ),
      ),
    );
  }
}

/// Uma pergunta em aberto: a recomendação da spec e as alternativas, cada
/// uma com o selo (R13); a falha com "Tentar de novo" (R16).
class _QuestionCard extends StatelessWidget {
  const _QuestionCard({
    super.key,
    required this.question,
    required this.alternatives,
    required this.state,
    required this.preparing,
    required this.selected,
    required this.onSelect,
    required this.onRetry,
  });

  final OpenQuestion question;
  final List<QuestionAlternative> alternatives;
  final CritiqueState? state;
  final bool preparing;

  /// A opção aberta no painel, quando é desta pergunta.
  final String? selected;
  final ValueChanged<String>? onSelect;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final q = question;
    final s = state;
    final worst = s != null && s.isReady ? s.critique!.worst : null;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: selected != null ? AppColors.amberTint : AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: selected != null
              ? AppColors.amber.withValues(alpha: 0.6)
              : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                q.id,
                style: const TextStyle(
                  fontFamily: AppFonts.mono,
                  fontSize: 12.5,
                  color: AppColors.amber,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  q.text,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (worst != null) ...[
                const SizedBox(width: 8),
                CritiqueBadge(severity: worst),
              ],
            ],
          ),
          const SizedBox(height: 8),
          if (q.suggestion case final suggestion?)
            _OptionRow(
              key: ValueKey('spec-decision-option-${q.id}-rec'),
              title: suggestion,
              recommended: true,
              selected: selected == specDecisionRecommended,
              badge: _badge(specDecisionRecommended),
              onTap: onSelect == null
                  ? null
                  : () => onSelect!(specDecisionRecommended),
            ),
          for (final (i, a) in alternatives.indexed)
            _OptionRow(
              key: ValueKey(
                'spec-decision-option-${q.id}-${specDecisionAlternative(i)}',
              ),
              title: a.title,
              detail: a.consequence,
              selected: selected == specDecisionAlternative(i),
              badge: _badge(specDecisionAlternative(i)),
              onTap: onSelect == null
                  ? null
                  : () => onSelect!(specDecisionAlternative(i)),
            ),
          if (s != null && s.isFailed) ...[
            const SizedBox(height: 6),
            CritiquePanel(state: s, onRetry: onRetry),
          ],
        ],
      ),
    );
  }

  Widget? _badge(String option) {
    final s = state;
    if (preparing) return const CritiqueBadge(generating: true);
    if (s == null) return null;
    if (!s.isGenerating && !(s.isReady && s.critique!.option(option) != null)) {
      return null;
    }
    return CritiqueBadge.forOption(s, option);
  }
}

/// Uma opção da pergunta: abre a crítica dela no painel.
class _OptionRow extends StatelessWidget {
  const _OptionRow({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.detail = '',
    this.recommended = false,
    this.badge,
  });

  final String title;
  final String detail;
  final bool recommended;
  final bool selected;
  final Widget? badge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: selected ? AppColors.amber : AppColors.border,
        ),
      ),
      child: Row(
        children: [
          Icon(
            selected ? Icons.radio_button_checked : Icons.radio_button_off,
            size: 16,
            color: selected ? AppColors.amber : AppColors.textSecondary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: recommended
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                    if (recommended) const _RecommendedTag(),
                  ],
                ),
                if (detail.isNotEmpty) Text(detail, style: _note),
              ],
            ),
          ),
          if (badge case final badge?) ...[const SizedBox(width: 8), badge],
        ],
      ),
    );
    return Semantics(
      selected: selected,
      child: CritiqueFocusable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        semanticLabel: [
          title,
          if (recommended) 'recomendada pela spec',
        ].join(', '),
        child: row,
      ),
    );
  }
}

class _RecommendedTag extends StatelessWidget {
  const _RecommendedTag();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AppColors.lilac.withValues(alpha: 0.7)),
    ),
    child: const Text(
      'recomendada pela spec',
      style: TextStyle(fontSize: 11.5, height: 1.5, color: AppColors.lilac),
    ),
  );
}

/// As decisões de `## Decisões` (R13): criticadas só a pedido, com
/// "Criticar esta decisão" e a estimativa; a crítica guardada aparece sozinha.
class _DecidedCard extends StatelessWidget {
  const _DecidedCard({
    required this.items,
    required this.states,
    required this.estimates,
    required this.on,
    required this.selected,
    required this.onSelect,
    required this.onRequest,
  });

  final List<DecidedItem> items;
  final Map<String, CritiqueState> states;
  final Map<String, int> estimates;
  final bool on;
  final String? selected;
  final ValueChanged<String> onSelect;
  final ValueChanged<DecidedItem> onRequest;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    decoration: BoxDecoration(
      color: AppColors.surfaceRaised,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: AppColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, d) in items.indexed) ...[
          if (i > 0) const Divider(height: 1, color: AppColors.border),
          _decided(d),
        ],
        if (on)
          const Padding(
            padding: EdgeInsets.only(top: 2, bottom: 8),
            child: Text(
              'Decisões já tomadas só são criticadas a pedido.',
              style: _note,
            ),
          ),
      ],
    ),
  );

  Widget _decided(DecidedItem d) {
    final s = on ? states[d.id] : null;
    final option = s != null && s.isReady
        ? s.critique!.option(specDecisionDecided)
        : null;
    // The severity stays at the right; the actions go under the text, so a
    // long label never pushes the row.
    final Widget? badge = switch (s?.status) {
      CritiqueStatus.generating => const CritiqueBadge(generating: true),
      CritiqueStatus.ready when option != null => CritiqueBadge(
        severity: option.severity,
        onTap: () => onSelect(d.id),
      ),
      _ => null,
    };
    final Widget? action = switch (s?.status) {
      CritiqueStatus.idle => CritiqueActionButton(
        key: ValueKey('spec-decision-request-${d.id}'),
        label: [
          'Criticar esta decisão',
          if ((s!.estimatedTokens ?? estimates[d.id]) case final t?)
            CritiqueButton.estimateLabel(t),
        ].join(' · '),
        semanticLabel: 'Criticar a decisão ${d.id}',
        onTap: () => onRequest(d),
      ),
      CritiqueStatus.failed => Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Não consegui criticar: ${s!.failure ?? 'erro desconhecido'}',
            style: const TextStyle(fontSize: 12, color: AppColors.red),
          ),
          CritiqueActionButton(
            key: ValueKey('spec-decision-retry-${d.id}'),
            label: 'Tentar de novo',
            onTap: () => onRequest(d),
          ),
        ],
      ),
      _ => null,
    };
    return Padding(
      key: ValueKey('spec-decision-decided-${d.id}'),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            d.id,
            style: const TextStyle(
              fontFamily: AppFonts.mono,
              fontSize: 12.5,
              color: AppColors.lilac,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  d.text,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected == d.id
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(height: 6),
                  // A falha quebra em linhas: dentro do FittedBox o Wrap
                  // ficava numa linha só, encolhida até ficar ilegível.
                  if (s?.status == CritiqueStatus.failed)
                    action
                  else
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: action,
                    ),
                ],
              ],
            ),
          ),
          if (badge != null) ...[const SizedBox(width: 8), badge],
        ],
      ),
    );
  }
}

/// O painel da crítica da opção aberta (R13, R16).
class _Panel extends StatelessWidget {
  const _Panel({
    required this.selection,
    required this.title,
    required this.state,
    required this.preparing,
    required this.buttonMode,
    required this.onRequest,
    required this.onRecritique,
    required this.onRetry,
    required this.onCancel,
    required this.onOpenKnowledgeBase,
  });

  final _Selection selection;
  final String title;
  final CritiqueState? state;
  final bool preparing;
  final bool buttonMode;
  final VoidCallback onRequest;
  final VoidCallback onRecritique;
  final VoidCallback onRetry;
  final VoidCallback onCancel;
  final VoidCallback onOpenKnowledgeBase;

  String get _which => switch (selection.option) {
    specDecisionRecommended => 'opção recomendada',
    specDecisionDecided => 'decisão tomada',
    _ => 'alternativa',
  };

  @override
  Widget build(BuildContext context) {
    final s = state;
    final option = s != null && s.isReady
        ? s.critique!.option(selection.option)
        : null;
    final decided = selection.option == specDecisionDecided;
    return Semantics(
      container: true,
      label: 'Crítica da ${selection.item}',
      child: Column(
        key: const ValueKey('spec-decisions-panel'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'CRÍTICA DA ${selection.item}',
                        style: _label,
                      ),
                      TextSpan(text: '  · $_which', style: _note),
                    ],
                  ),
                ),
              ),
              if (option != null) CritiqueBadge(severity: option.severity),
            ],
          ),
          if (title.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              title,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ],
          const SizedBox(height: 10),
          if (preparing)
            const Text(
              'Preparando as alternativas para a crítica…',
              key: ValueKey('spec-decisions-preparing'),
              style: _note,
            )
          else if (s != null && s.status == CritiqueStatus.idle)
            (decided || buttonMode)
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: CritiqueButton(
                      onPressed: onRequest,
                      estimatedTokens: s.estimatedTokens,
                    ),
                  )
                : const Text('A crítica aparece aqui.', style: _note)
          else if (s != null && s.isFailed && !decided)
            const Text(
              'A crítica falhou: "Tentar de novo" fica na pergunta. A spec '
              'continua editável.',
              style: _note,
            )
          else if (s != null)
            CritiquePanel(
              state: s,
              optionKey: selection.option,
              showOverall: false,
              onRecritique: onRecritique,
              onRetry: onRetry,
              onCancel: onCancel,
              onOpenKnowledgeBase: onOpenKnowledgeBase,
            ),
        ],
      ),
    );
  }
}
