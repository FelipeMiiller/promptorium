// SPEC-115 R15, R16 · A crítica do plano antes de executar: depois de
// Planejar (tela Specs) e no diálogo Executar spec. Só aconselha (R3):
// nada aqui bloqueia Executar.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/shell/navigation.dart';
import '../../../ui/theme/tokens.dart';
import '../../critique/critique_models.dart';
import '../../critique/critique_service.dart';
import '../../critique/critique_state.dart';
import '../../critique/widgets/critique_badge.dart';
import '../../critique/widgets/critique_button.dart';
import '../../critique/widgets/critique_panel.dart';

/// O link de "Só a base do app" (R16): Projeto, onde fica a seção "Crítica
/// de abordagem" da Configuração (R10).
void openCritiqueKnowledgeBase(BuildContext context) =>
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(navigationProvider.notifier).go(AppSection.project);

/// Pede [request] ao controlador do alvo depois do quadro: [critiqueControllerProvider]
/// não pode mudar enquanto a árvore é montada.
void loadCritiqueAfterFrame(
  WidgetRef ref,
  CritiqueRequest request, {
  required bool Function() mounted,
}) => WidgetsBinding.instance.addPostFrameCallback((_) {
  if (!mounted()) return;
  ref
      .read(critiqueControllerProvider(critiqueTargetOf(request)).notifier)
      .load(request);
});

/// Aviso discreto "Só a base do app" (R16), com o link para a seção da base
/// em Projeto › Configuração (R10).
class CritiqueOnlyAppBaseLink extends StatelessWidget {
  const CritiqueOnlyAppBaseLink({super.key, required this.onOpen});

  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => Wrap(
    key: const ValueKey('critique-only-app-base-link'),
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      const Text(
        'Só a base do app · ',
        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
      ),
      CritiqueFocusable(
        onTap: onOpen,
        semanticLabel: 'Abrir a base de conhecimento em Projeto, Configuração',
        borderRadius: BorderRadius.circular(4),
        child: const ExcludeSemantics(
          child: Text(
            'Configurar a base',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.text,
              decoration: TextDecoration.underline,
              decorationColor: AppColors.textSecondary,
            ),
          ),
        ),
      ),
    ],
  );
}

/// "Crítica do plano" (R15): a leitura geral, as etapas que ferem a base
/// com o selo, a crítica completa sob demanda, e os estados de R16. Com o
/// gate desligado, nada aparece.
class PlanCritiqueSection extends ConsumerStatefulWidget {
  const PlanCritiqueSection({
    super.key,
    required this.request,
    this.onOpenKnowledgeBase,
    this.advice,
    this.onClose,
  });

  /// "Fechar" no canto (a crítica depois de Planejar); null = sem.
  final VoidCallback? onClose;

  final CritiqueRequest request;

  /// O link de "Só a base do app".
  final VoidCallback? onOpenKnowledgeBase;

  /// Linha final ("A crítica só aconselha: Executar continua liberado.").
  final String? advice;

  @override
  ConsumerState<PlanCritiqueSection> createState() =>
      _PlanCritiqueSectionState();
}

class _PlanCritiqueSectionState extends ConsumerState<PlanCritiqueSection> {
  bool _expanded = false;

  CritiqueTarget get _target => critiqueTargetOf(widget.request);

  CritiqueController get _controller =>
      ref.read(critiqueControllerProvider(_target).notifier);

  void _load() =>
      loadCritiqueAfterFrame(ref, widget.request, mounted: () => mounted);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PlanCritiqueSection old) {
    super.didUpdateWidget(old);
    if (critiqueTargetOf(old.request) != _target ||
        old.request.plan != widget.request.plan ||
        old.request.specText != widget.request.specText) {
      _expanded = false;
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(critiqueControllerProvider(_target));
    if (state.isOff) return const SizedBox.shrink();
    final critique = state.isReady ? state.critique! : null;
    final flagged = [
      for (final o in critique?.options ?? const <OptionCritique>[])
        if (o.severity != CritiqueSeverity.ok) o,
    ];
    final serious = flagged
        .where((o) => o.severity == CritiqueSeverity.serious)
        .length;
    return Container(
      key: const ValueKey('plan-critique'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: const Text(
                    'CRÍTICA DO PLANO',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: AppColors.lilac,
                    ),
                  ),
                ),
              ),
              if (critique != null && flagged.isNotEmpty)
                Text(
                  serious > 0
                      ? '$serious ${serious == 1 ? 'etapa grave' : 'etapas graves'}'
                      : '${flagged.length} com atenção',
                  key: const ValueKey('plan-critique-count'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: critiqueSeverityColor(
                      serious > 0
                          ? CritiqueSeverity.serious
                          : CritiqueSeverity.attention,
                    ),
                  ),
                ),
              if (widget.onClose case final close?) ...[
                const SizedBox(width: 4),
                IconButton(
                  key: const ValueKey('plan-critique-close'),
                  tooltip: 'Fechar a crítica do plano',
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  color: AppColors.textSecondary,
                  onPressed: close,
                  icon: const Icon(Icons.close),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          ...switch (state.status) {
            CritiqueStatus.off => const <Widget>[],
            CritiqueStatus.idle => [
              const Text(
                'A crítica avalia a abordagem do plano e aponta as etapas '
                'que ferem a base de conhecimento.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: CritiqueButton.forState(
                  state,
                  onPressed: () => _controller.request(),
                ),
              ),
            ],
            CritiqueStatus.generating || CritiqueStatus.failed => [
              CritiquePanel(
                state: state,
                onRetry: () => _controller.retry(),
                onCancel: () => _controller.cancel(),
                onOpenKnowledgeBase: widget.onOpenKnowledgeBase,
              ),
            ],
            CritiqueStatus.ready when critique == null => const <Widget>[],
            CritiqueStatus.ready when _expanded => [
              CritiquePanel(
                state: state,
                onRecritique: () => _controller.recritique(),
                onOpenKnowledgeBase: widget.onOpenKnowledgeBase,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: CritiqueActionButton(
                  key: const ValueKey('plan-critique-toggle'),
                  label: 'Esconder a crítica completa',
                  onTap: () => setState(() => _expanded = false),
                ),
              ),
            ],
            CritiqueStatus.ready => [
              if (critique!.overall.isNotEmpty)
                Text(
                  critique.overall,
                  key: const ValueKey('plan-critique-overall'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: AppColors.text,
                  ),
                ),
              if (flagged.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Nenhuma etapa fere a base.',
                    key: ValueKey('plan-critique-clean'),
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              for (final o in flagged)
                Padding(
                  key: ValueKey('plan-critique-step-${o.key}'),
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${o.key} · ${o.summary}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.text,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      CritiqueBadge(severity: o.severity),
                    ],
                  ),
                ),
              if (state.semBaseDoProjeto) ...[
                const SizedBox(height: 8),
                CritiqueOnlyAppBaseLink(onOpen: widget.onOpenKnowledgeBase),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  CritiqueActionButton(
                    key: const ValueKey('plan-critique-toggle'),
                    label: 'Ver crítica completa',
                    onTap: () => setState(() => _expanded = true),
                  ),
                  CritiqueActionButton(
                    key: const ValueKey('plan-critique-recritique'),
                    label: 'Criticar de novo',
                    onTap: () => _controller.recritique(),
                  ),
                  Text(
                    critiqueFooterText(critique),
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          },
          if (widget.advice case final advice?) ...[
            const SizedBox(height: 10),
            Text(
              advice,
              key: const ValueKey('plan-critique-advice'),
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
