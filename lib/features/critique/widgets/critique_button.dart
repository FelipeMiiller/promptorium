import 'package:flutter/material.dart';

import '../../../ui/theme/tokens.dart';
import '../../cost/cost_format.dart' show spokenTokens;
import '../critique_state.dart';
import 'critique_badge.dart' show CritiqueFocusable;

/// Botão pequeno dos controles da crítica ("Criticar de novo", "Tentar de
/// novo", "Parar"), com o anel de foco de [CritiqueFocusable].
class CritiqueActionButton extends StatelessWidget {
  const CritiqueActionButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final color = enabled ? AppColors.text : AppColors.textDisabled;
    return CritiqueFocusable(
      onTap: onTap,
      semanticLabel: semanticLabel ?? label,
      child: ExcludeSemantics(
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: AppColors.surfaceRaisedSolid,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: AppColors.borderHover),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Criticar abordagem" do modo Botão (R11), com a estimativa de tokens.
/// Some com o gate desligado ou quando já há crítica.
class CritiqueButton extends StatelessWidget {
  const CritiqueButton({
    super.key,
    required this.onPressed,
    this.estimatedTokens,
    this.busy = false,
  });

  /// Mostra o botão para [state]: só no idle (modo Botão sem crítica).
  static Widget forState(
    CritiqueState state, {
    Key? key,
    required VoidCallback onPressed,
  }) => state.status == CritiqueStatus.idle
      ? CritiqueButton(
          key: key,
          onPressed: onPressed,
          estimatedTokens: state.estimatedTokens,
        )
      : const SizedBox.shrink();

  final VoidCallback? onPressed;

  /// Estimativa de `CritiqueService.estimateTokens`; null = sem estimativa.
  final int? estimatedTokens;
  final bool busy;

  /// "≈ 9 mil tokens".
  static String estimateLabel(int tokens) => '≈ ${spokenTokens(tokens)}';

  @override
  Widget build(BuildContext context) {
    final tokens = estimatedTokens;
    final enabled = onPressed != null && !busy;
    final semantic = tokens == null
        ? 'Criticar abordagem'
        : 'Criticar abordagem, ${estimateLabel(tokens)}';
    return CritiqueFocusable(
      key: const ValueKey('critique-button'),
      onTap: enabled ? onPressed : null,
      semanticLabel: semantic,
      child: ExcludeSemantics(
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: AppColors.lilac.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: AppColors.lilac.withValues(alpha: 0.7)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: AppColors.lilac,
                  ),
                )
              else
                const Icon(
                  Icons.rate_review_outlined,
                  size: 14,
                  color: AppColors.lilac,
                ),
              const SizedBox(width: 6),
              const Text(
                'Criticar abordagem',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text,
                ),
              ),
              if (tokens != null) ...[
                const SizedBox(width: 8),
                Text(
                  estimateLabel(tokens),
                  key: const ValueKey('critique-button-estimate'),
                  style: const TextStyle(
                    fontFamily: AppFonts.mono,
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
