import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../ui/theme/tokens.dart';
import '../critique_models.dart';
import '../critique_state.dart';

/// Cor de cada gravidade (R2). As três passam de 4,5:1 sobre os painéis
/// escuros do app.
Color critiqueSeverityColor(CritiqueSeverity s) => switch (s) {
  CritiqueSeverity.ok => AppColors.teal,
  CritiqueSeverity.attention => AppColors.yellow,
  CritiqueSeverity.serious => AppColors.red,
};

/// Anel de foco visível dos controles da crítica (validação do canvas):
/// âmbar, 2 px, só com o foco de teclado. Enter e espaço acionam [onTap].
class CritiqueFocusable extends StatefulWidget {
  const CritiqueFocusable({
    super.key,
    required this.child,
    required this.onTap,
    this.borderRadius = const BorderRadius.all(Radius.circular(6)),
    this.semanticLabel,
    this.focusNode,
  });

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius borderRadius;
  final String? semanticLabel;
  final FocusNode? focusNode;

  @override
  State<CritiqueFocusable> createState() => _CritiqueFocusableState();
}

class _CritiqueFocusableState extends State<CritiqueFocusable> {
  bool _focused = false;
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: FocusableActionDetector(
        enabled: enabled,
        focusNode: widget.focusNode,
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        onShowHoverHighlight: (v) => setState(() => _hover = v),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap?.call();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: BoxDecoration(
              borderRadius: widget.borderRadius,
              color: _hover && enabled ? const Color(0x0FFFFFFF) : null,
            ),
            // The ring is painted over the child's edge: it never shifts the
            // layout and, unlike a BoxShadow, never fills a transparent child
            // (a tab or a text button) with amber.
            foregroundDecoration: _focused
                ? BoxDecoration(
                    borderRadius: widget.borderRadius,
                    border: Border.all(color: AppColors.amber, width: 2),
                  )
                : null,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Selo de gravidade de uma opção (R2, R12): "● GRAVE", "● ATENÇÃO",
/// "● OK". Sem [severity] e com [generating], o esqueleto do estado
/// Gerando (R16).
class CritiqueBadge extends StatelessWidget {
  const CritiqueBadge({
    super.key,
    this.severity,
    this.generating = false,
    this.onTap,
  });

  /// O selo da opção [optionKey] no [state]: esqueleto gerando, o selo
  /// pronto, ou nada (desligado, idle, falha ou opção sem crítica).
  static Widget forOption(
    CritiqueState state,
    String optionKey, {
    Key? key,
    VoidCallback? onTap,
  }) {
    if (state.isGenerating) {
      return CritiqueBadge(key: key, generating: true);
    }
    final option = state.isReady ? state.critique!.option(optionKey) : null;
    if (option == null) return const SizedBox.shrink();
    return CritiqueBadge(key: key, severity: option.severity, onTap: onTap);
  }

  final CritiqueSeverity? severity;
  final bool generating;

  /// Abre a crítica da opção (a aba "Crítica"); null = só o selo.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = severity;
    if (s == null) {
      if (!generating) return const SizedBox.shrink();
      return Semantics(
        label: 'Criticando a opção',
        child: Container(
          key: const ValueKey('critique-badge-skeleton'),
          height: 20,
          width: 62,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: AppColors.surfaceRaisedSolid,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.borderHover),
          ),
          child: const Row(
            children: [
              _Dot(color: AppColors.textSecondary),
              SizedBox(width: 6),
              Expanded(
                child: ExcludeSemantics(
                  child: Text(
                    '…',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final color = critiqueSeverityColor(s);
    final pill = Container(
      key: ValueKey('critique-badge-${s.key}'),
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.75)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Dot(color: color),
          const SizedBox(width: 5),
          Text(
            s.label.toUpperCase(),
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: color,
              height: 1,
            ),
          ),
        ],
      ),
    );
    final label = 'Crítica: ${s.label.toLowerCase()}';
    if (onTap == null) {
      return Semantics(
        label: label,
        child: ExcludeSemantics(child: pill),
      );
    }
    return CritiqueFocusable(
      onTap: onTap,
      semanticLabel: label,
      borderRadius: BorderRadius.circular(10),
      child: ExcludeSemantics(child: pill),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 6,
    height: 6,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}
