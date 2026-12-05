import 'package:flutter/material.dart';

import '../../../core/providers/structured_run.dart' show providerDisplayName;
import '../../../ui/theme/tokens.dart';
import '../../cost/cost_format.dart' show spokenTokens;
import '../critique_models.dart';
import '../critique_state.dart';
import 'critique_badge.dart';
import 'critique_button.dart';
import 'critique_risk_actions.dart';

/// Ações de um risco (R6, T5): "Registrar como débito" e "Como decisão".
typedef CritiqueRiskActionsBuilder = Widget Function(
  BuildContext context,
  OptionCritique option,
  int riskIndex,
  CritiqueRisk risk,
);

/// "Claude Code · sonnet · 2 mil tokens · somente leitura" (R4).
String critiqueFooterText(ApproachCritique c) => [
  if (c.provider.isNotEmpty) providerDisplayName(c.provider),
  if (c.model case final m? when m.isNotEmpty) m,
  spokenTokens(c.tokens),
  'somente leitura',
].join(' · ');

/// A crítica de um gate (R2, R4, R16): a leitura geral, as opções (prós,
/// riscos, princípios com ID e fonte), o rodapé com provedor, modelo e
/// tokens, e "Criticar de novo". Também os estados Gerando, Falhou e "Só a
/// base do app". Desligado e idle não mostram nada.
class CritiquePanel extends StatelessWidget {
  const CritiquePanel({
    super.key,
    required this.state,
    this.optionKey,
    this.showOverall = true,
    this.onRecritique,
    this.onRetry,
    this.onCancel,
    this.onOpenKnowledgeBase,
    this.riskActions,
  });

  final CritiqueState state;

  /// Só esta opção (a aba "Crítica" da opção escolhida); null = todas.
  final String? optionKey;
  final bool showOverall;

  /// "Criticar de novo" (R5).
  final VoidCallback? onRecritique;

  /// "Tentar de novo" (R16).
  final VoidCallback? onRetry;

  /// "Parar" no estado Gerando.
  final VoidCallback? onCancel;

  /// O link de "Só a base do app" para a tela da base (R10, R16).
  final VoidCallback? onOpenKnowledgeBase;

  /// Ações de cada risco. Null = o padrão (R6): "Registrar como débito" e
  /// "Registrar como decisão pendente" ([CritiqueRiskActions]), quando a
  /// crítica pronta veio de um pedido e está guardada.
  final CritiqueRiskActionsBuilder? riskActions;

  CritiqueRiskActionsBuilder? get _riskActions =>
      riskActions ??
      (CritiqueRiskActions.available(state)
          ? (context, option, i, risk) => CritiqueRiskActions(
              key: ValueKey('critique-risk-actions-${option.key}-$i'),
              state: state,
              option: option,
              riskIndex: i,
              risk: risk,
            )
          : null);

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[
      ...switch (state.status) {
        CritiqueStatus.off || CritiqueStatus.idle => const <Widget>[],
        CritiqueStatus.generating => [_generating()],
        CritiqueStatus.failed => [_failed()],
        CritiqueStatus.ready => _ready(context),
      },
      if (state.semBaseDoProjeto &&
          state.status != CritiqueStatus.idle &&
          state.status != CritiqueStatus.failed)
        _OnlyAppBase(onOpen: onOpenKnowledgeBase),
    ];
    if (children.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const ValueKey('critique-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, w) in children.indexed) ...[
          if (i > 0) const SizedBox(height: 12),
          w,
        ],
      ],
    );
  }

  Widget _generating() => Column(
    key: const ValueKey('critique-generating'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final f in const [0.8, 1.0, 0.55]) ...[
        FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: f,
          child: Container(
            height: 9,
            decoration: BoxDecoration(
              color: AppColors.surfaceRaisedSolid,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
        const SizedBox(height: 8),
      ],
      Row(
        children: [
          const Expanded(
            child: Text(
              'Criticando a abordagem… as escolhas do gate já funcionam.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ),
          if (onCancel != null)
            CritiqueActionButton(
              key: const ValueKey('critique-cancel'),
              label: 'Parar',
              onTap: onCancel,
            ),
        ],
      ),
    ],
  );

  Widget _failed() => Column(
    key: const ValueKey('critique-failed'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.red.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.red.withValues(alpha: 0.6)),
        ),
        child: Text(
          'Não consegui criticar: ${state.failure ?? 'erro desconhecido'}',
          key: const ValueKey('critique-failure-text'),
          style: const TextStyle(fontSize: 12.5, color: AppColors.text),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 10,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (onRetry != null)
            CritiqueActionButton(
              key: const ValueKey('critique-retry'),
              label: 'Tentar de novo',
              onTap: onRetry,
            ),
          const Text(
            'O gate funciona como sempre: escolher continua liberado.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ],
      ),
    ],
  );

  List<Widget> _ready(BuildContext context) {
    final c = state.critique;
    if (c == null) return const [];
    final options = optionKey == null ? c.options : [?c.option(optionKey!)];
    return [
      if (showOverall && c.overall.isNotEmpty) _Overall(text: c.overall),
      for (final o in options)
        _OptionSection(
          key: ValueKey('critique-option-${o.key}'),
          option: o,
          riskActions: _riskActions,
        ),
      if (optionKey != null && options.isEmpty)
        const Text(
          'A crítica não trouxe esta opção.',
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      if (c.filesRead.isNotEmpty)
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'Arquivos lidos: '),
              TextSpan(
                text: c.filesRead.join(' · '),
                style: const TextStyle(
                  fontFamily: AppFonts.mono,
                  color: AppColors.text,
                ),
              ),
            ],
          ),
          key: const ValueKey('critique-files-read'),
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      _Footer(critique: c, reused: state.reused, onRecritique: onRecritique),
    ];
  }
}

class _Overall extends StatelessWidget {
  const _Overall({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('critique-overall'),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.lilac.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: AppColors.lilac.withValues(alpha: 0.55)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionLabel('Leitura geral da crítica', color: AppColors.lilac),
        const SizedBox(height: 6),
        Text(
          text,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 12.5,
            height: 1.45,
            color: AppColors.text,
          ),
        ),
      ],
    ),
  );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, {this.color = AppColors.textSecondary});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: color,
      ),
    ),
  );
}

class _OptionSection extends StatelessWidget {
  const _OptionSection({super.key, required this.option, this.riskActions});

  final OptionCritique option;
  final CritiqueRiskActionsBuilder? riskActions;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Row(
        children: [
          Flexible(
            child: Text(
              critiqueKeyIsLabel(option.key)
                  ? '${option.key} · ${option.summary}'
                  : option.summary,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
              ),
            ),
          ),
          const SizedBox(width: 8),
          CritiqueBadge(severity: option.severity),
        ],
      ),
      if (option.pros.isNotEmpty) ...[
        const SizedBox(height: 10),
        const _SectionLabel('A favor'),
        const SizedBox(height: 4),
        for (final p in option.pros) _Bullet(p),
      ],
      if (option.risks.isNotEmpty) ...[
        const SizedBox(height: 10),
        const _SectionLabel('Riscos'),
        const SizedBox(height: 6),
        for (final (i, r) in option.risks.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _RiskBox(
              key: ValueKey('critique-risk-${option.key}-$i'),
              risk: r,
              actions: riskActions?.call(context, option, i, r),
            ),
          ),
      ],
      if (option.principles.isNotEmpty) ...[
        const SizedBox(height: 10),
        const _SectionLabel('Princípios citados'),
        const SizedBox(height: 6),
        for (final p in option.principles) _PrincipleRow(principle: p),
      ],
    ],
  );
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 7, right: 8),
          child: SizedBox(
            width: 4,
            height: 4,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.textSecondary,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: AppColors.text,
            ),
          ),
        ),
      ],
    ),
  );
}

class _RiskBox extends StatelessWidget {
  const _RiskBox({super.key, required this.risk, this.actions});

  final CritiqueRisk risk;
  final Widget? actions;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: AppColors.amberTint,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: SessionColors.approvalBorder),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          risk.text,
          style: const TextStyle(
            fontSize: 12.5,
            height: 1.4,
            color: AppColors.text,
          ),
        ),
        if (risk.principleId != null ||
            risk.registeredId != null ||
            actions != null) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (risk.principleId case final id?)
                Text(
                  id,
                  style: const TextStyle(
                    fontFamily: AppFonts.mono,
                    fontSize: 11.5,
                    color: AppColors.lilac,
                  ),
                ),
              if (risk.registeredId case final id?)
                Container(
                  key: ValueKey('critique-risk-registered-$id'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: AppColors.teal),
                  ),
                  child: Text(
                    '→ $id',
                    style: const TextStyle(
                      fontFamily: AppFonts.mono,
                      fontSize: 11,
                      color: AppColors.teal,
                    ),
                  ),
                ),
              ?actions,
            ],
          ),
        ],
      ],
    ),
  );
}

class _SourceTag extends StatelessWidget {
  const _SourceTag(this.source);

  final CritiquePrincipleSource source;

  @override
  Widget build(BuildContext context) {
    final project = source == CritiquePrincipleSource.project;
    final color = project ? AppColors.amber : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.7)),
      ),
      child: Text(source.label, style: TextStyle(fontSize: 10.5, color: color)),
    );
  }
}

class _PrincipleRow extends StatelessWidget {
  const _PrincipleRow({required this.principle});

  final CritiquePrinciple principle;

  @override
  Widget build(BuildContext context) {
    final p = principle;
    final project = p.source == CritiquePrincipleSource.project;
    return Padding(
      key: ValueKey('critique-principle-${p.id}'),
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              p.id,
              style: TextStyle(
                fontFamily: AppFonts.mono,
                fontSize: 11.5,
                color: project ? AppColors.lilac : AppColors.blue,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      if (p.name.isNotEmpty)
                        TextSpan(
                          text: p.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      if (p.name.isNotEmpty && p.reason.isNotEmpty)
                        const TextSpan(text: ' · '),
                      if (!p.applies)
                        const TextSpan(
                          text: 'não se aplica: ',
                          style: TextStyle(color: AppColors.yellow),
                        ),
                      TextSpan(text: p.reason),
                    ],
                  ),
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: AppColors.text,
                  ),
                ),
                if (p.file case final f?)
                  Text(
                    f,
                    style: const TextStyle(
                      fontFamily: AppFonts.mono,
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _SourceTag(p.source),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.critique,
    required this.reused,
    this.onRecritique,
  });

  final ApproachCritique critique;
  final bool reused;
  final VoidCallback? onRecritique;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.only(top: 10),
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: AppColors.border)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            '${critiqueFooterText(critique)}${reused ? ' · guardada' : ''}',
            key: const ValueKey('critique-footer'),
            style: const TextStyle(
              fontFamily: AppFonts.mono,
              fontSize: 11,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        if (onRecritique != null)
          CritiqueActionButton(
            key: const ValueKey('critique-recritique'),
            label: 'Criticar de novo',
            onTap: onRecritique,
          ),
      ],
    ),
  );
}

/// R16: "Só a base do app", discreto, com o caminho para a base (R10).
class _OnlyAppBase extends StatelessWidget {
  const _OnlyAppBase({this.onOpen});

  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('critique-only-app-base'),
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      const _SectionLabel('Só a base do app'),
      const SizedBox(height: 4),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        children: [
          const Text(
            'Este projeto não tem docs/arquitetura/. A crítica usou só os '
            'princípios do app.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          if (onOpen != null)
            CritiqueFocusable(
              key: const ValueKey('critique-open-knowledge'),
              onTap: onOpen,
              semanticLabel: 'Configurar a base de conhecimento',
              borderRadius: BorderRadius.circular(3),
              child: const ExcludeSemantics(
                child: Text(
                  'Configurar a base',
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
  );
}
