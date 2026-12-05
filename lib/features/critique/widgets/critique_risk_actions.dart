// SPEC-115 R6 · "Registrar como débito" e "Registrar como decisão pendente"
// em cada risco da crítica. As duas abrem o diálogo da SPEC-112 já
// preenchido com o texto do risco, o princípio (ID e nome) e a origem
// ("crítica · R3 da SPEC-031"); ao salvar, o ID criado fica no risco.
//
// É o padrão do [CritiquePanel] quando o gate não passa `riskActions`.
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../../ui/theme/tokens.dart';
import '../../../ui/widgets/app_toast.dart';
import '../../debts/debt_actions.dart';
import '../../debts/debt_service.dart';
import '../../debts/debt_table.dart';
import '../critique_models.dart';
import '../critique_service.dart';
import '../critique_state.dart';
import 'critique_badge.dart' show CritiqueFocusable;

/// O princípio que o risco toca, com o nome quando a crítica o citou:
/// "TS-04 YAGNI"; só o ID quando o nome não veio; null sem princípio.
String? critiqueRiskPrinciple(
  CritiqueRisk risk,
  OptionCritique option, [
  ApproachCritique? critique,
]) {
  final id = risk.principleId;
  if (id == null || id.isEmpty) return null;
  final all = [
    ...option.principles,
    for (final o in critique?.options ?? const <OptionCritique>[])
      ...o.principles,
  ];
  final name = all
      .where((p) => p.id == id && p.name.isNotEmpty)
      .firstOrNull
      ?.name;
  return name == null ? id : '$id $name';
}

/// A origem de um item que nasceu de um risco (R6): "crítica · R3 da
/// SPEC-031 · TS-04 YAGNI". Sem spec ainda (mini planejamento), o gate.
String critiqueRiskOrigin(
  CritiqueRequest request,
  CritiqueRisk risk,
  OptionCritique option, [
  ApproachCritique? critique,
]) {
  final code = request.specCode;
  final where = code == null || code.isEmpty
      ? 'crítica · ${request.itemKey} (${request.gate.label.toLowerCase()})'
      : 'crítica · ${request.itemKey} da $code';
  final principle = critiqueRiskPrinciple(risk, option, critique);
  return principle == null ? where : '$where · $principle';
}

/// O rascunho do diálogo da SPEC-112 para o risco (R6): o texto do risco
/// como título (débito) ou pergunta (decisão), a opção criticada como
/// motivo e a origem com o princípio.
DebtDraft critiqueRiskDraft(
  DebtKind kind,
  CritiqueRequest request,
  OptionCritique option,
  CritiqueRisk risk, [
  ApproachCritique? critique,
]) {
  final summary = option.summary.isEmpty ? '' : ': ${option.summary}';
  final number = critiqueKeyIsLabel(option.key) ? ' ${option.key}' : '';
  return DebtDraft(
    kind: kind,
    title: risk.text,
    reason: kind == DebtKind.debt
        ? 'Risco apontado pela crítica de abordagem na opção'
              '$number$summary'
        : '',
    origin: critiqueRiskOrigin(request, risk, option, critique),
  );
}

/// O que o diálogo grava: o rascunho, o repositório e a spec (para a linha
/// ir para a worktree dela, SPEC-112 R18).
typedef CritiqueRiskRegistration = ({DebtDraft draft, CritiqueRequest request});

/// Abre o diálogo e grava; devolve o ID criado ou null (cancelou/falhou).
typedef CritiqueRiskWriter = Future<String?> Function(
  BuildContext context,
  WidgetRef ref,
  CritiqueRiskRegistration registration,
);

/// O diálogo real da SPEC-112 ([openDebtForm]). Os testes trocam.
final critiqueRiskWriterProvider = Provider<CritiqueRiskWriter>(
  (ref) => _openDebtFormForRisk,
);

Future<String?> _openDebtFormForRisk(
  BuildContext context,
  WidgetRef ref,
  CritiqueRiskRegistration r,
) async {
  final specId = r.request.specId;
  String? writeRoot;
  if (specId != null) {
    try {
      writeRoot = (await ref.read(specsRepoProvider).getById(specId))
          ?.worktreePath;
    } catch (_) {
      writeRoot = null;
    }
  }
  if (!context.mounted) return null;
  final written = await openDebtForm(
    context,
    ref,
    repoRoot: r.request.workspace.path,
    initial: r.draft,
    writeRoot: writeRoot,
    link: DebtLinksCompanion(originSpecId: Value(specId)),
  );
  return written?.code;
}

/// As duas ações de um risco (R6). Some depois de registrado: o ID fica no
/// próprio risco.
class CritiqueRiskActions extends ConsumerStatefulWidget {
  const CritiqueRiskActions({
    super.key,
    required this.state,
    required this.option,
    required this.riskIndex,
    required this.risk,
  });

  /// O estado pronto, com [CritiqueState.request] e [CritiqueState.rowId].
  final CritiqueState state;
  final OptionCritique option;
  final int riskIndex;
  final CritiqueRisk risk;

  /// Há como registrar: crítica pronta, guardada e vinda de um pedido.
  static bool available(CritiqueState state) =>
      state.isReady && state.rowId != null && state.request != null;

  @override
  ConsumerState<CritiqueRiskActions> createState() =>
      _CritiqueRiskActionsState();
}

class _CritiqueRiskActionsState extends ConsumerState<CritiqueRiskActions> {
  bool _busy = false;

  Future<void> _register(DebtKind kind) async {
    final request = widget.state.request;
    final target = widget.state.target;
    if (request == null || target == null || _busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    // Lidos antes: o gate pode fechar enquanto o diálogo está aberto.
    final writer = ref.read(critiqueRiskWriterProvider);
    final controller = ref.read(critiqueControllerProvider(target).notifier);
    try {
      final code = await writer(context, ref, (
        draft: critiqueRiskDraft(
          kind,
          request,
          widget.option,
          widget.risk,
          widget.state.critique,
        ),
        request: request,
      ));
      if (code == null) return;
      try {
        await controller.registerRisk(
          widget.option.key,
          widget.riskIndex,
          code,
        );
      } catch (e) {
        messenger?.showAppToast(
          SnackBar(content: Text('$code gravado, mas não no risco: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.risk.registeredId != null) return const SizedBox.shrink();
    final prefix = 'critique-risk-${widget.option.key}-${widget.riskIndex}';
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        _RiskActionButton(
          key: ValueKey('$prefix-debt'),
          label: 'Registrar como débito',
          color: AppColors.amber,
          onTap: _busy ? null : () => _register(DebtKind.debt),
        ),
        _RiskActionButton(
          key: ValueKey('$prefix-decision'),
          label: 'Registrar como decisão pendente',
          color: AppColors.text,
          onTap: _busy ? null : () => _register(DebtKind.decision),
        ),
      ],
    );
  }
}

class _RiskActionButton extends StatelessWidget {
  const _RiskActionButton({
    super.key,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = enabled ? color : AppColors.textDisabled;
    return CritiqueFocusable(
      onTap: onTap,
      semanticLabel: label,
      child: ExcludeSemantics(
        child: Container(
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: AppColors.surfaceRaisedSolid,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: fg.withValues(alpha: 0.55)),
          ),
          // Sem `alignment` no Container: no Wrap ele tomaria a linha toda.
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
