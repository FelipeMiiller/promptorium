// SPEC-115 R11 · O slot `gateModes` da seção "Crítica de abordagem" de
// Projeto › Configuração (tela 5 do canvas): "Quando criticar" (Automático /
// Botão / Desligado por gate), "Consumo neste projeto" (as críticas dos
// últimos 7 dias no registro de uso) e "A crítica lê o código" (P11).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../../ui/theme/knowledge_tokens.dart';
import '../../../ui/theme/tokens.dart';
import '../../cost/cost_format.dart';
import '../critique_contract.dart';
import '../critique_service.dart';
import '../critique_state.dart';
import '../critique_usage.dart';
import 'critique_badge.dart' show CritiqueFocusable;

/// "Quando criticar", "Consumo neste projeto" e "A crítica lê o código".
class CritiqueTriggerSettings extends StatelessWidget {
  const CritiqueTriggerSettings({super.key, required this.workspaceId});

  final int workspaceId;

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('critique-trigger-settings'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      CritiqueGateModes(workspaceId: workspaceId),
      const SizedBox(height: 18),
      CritiqueUsageCard(workspaceId: workspaceId),
      const SizedBox(height: 18),
      const CritiqueReadsCode(),
    ],
  );
}

/// R11: um seletor segmentado por gate, gravado por projeto.
class CritiqueGateModes extends ConsumerWidget {
  const CritiqueGateModes({super.key, required this.workspaceId});

  final int workspaceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    key: const ValueKey('critique-gate-modes'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const _Heading('QUANDO CRITICAR'),
      _Box(
        child: Column(
          children: [
            for (final (i, gate) in CritiqueGate.values.indexed) ...[
              if (i > 0) const SizedBox(height: 6),
              _GateRow(
                gate: gate,
                mode: ref.watch(
                  critiqueGateModeProvider((
                    workspaceId: workspaceId,
                    gate: gate,
                  )),
                ),
                onChanged: (m) => setCritiqueGateMode(
                  ref.read(appSettingsProvider.notifier),
                  workspaceId,
                  gate,
                  m,
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 8),
      const Text(
        'Automático roda ao abrir o gate. Botão mostra "Criticar abordagem" '
        'com a estimativa de tokens. Desligado não mostra nada. A mesma '
        'entrada não roda duas vezes.',
        style: KnowledgeTokens.hintStyle,
      ),
    ],
  );
}

class _GateRow extends StatelessWidget {
  const _GateRow({
    required this.gate,
    required this.mode,
    required this.onChanged,
  });

  final CritiqueGate gate;
  final CritiqueGateMode mode;
  final ValueChanged<CritiqueGateMode> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    key: ValueKey('critique-gate-${gate.key}'),
    children: [
      Expanded(
        child: Text(
          gate.label,
          style: const TextStyle(fontSize: 13, color: AppColors.text),
        ),
      ),
      const SizedBox(width: 12),
      Semantics(
        container: true,
        label: 'Quando criticar: ${gate.label}',
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, m) in CritiqueGateMode.values.indexed) ...[
              if (i > 0) const SizedBox(width: 2),
              _Segment(
                key: ValueKey('critique-gate-${gate.key}-${m.key}'),
                label: m.label,
                selected: m == mode,
                first: i == 0,
                last: i == CritiqueGateMode.values.length - 1,
                onTap: () {
                  if (m != mode) onChanged(m);
                },
              ),
            ],
          ],
        ),
      ),
    ],
  );
}

class _Segment extends StatelessWidget {
  const _Segment({
    super.key,
    required this.label,
    required this.selected,
    required this.first,
    required this.last,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool first;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.horizontal(
      left: Radius.circular(first ? 6 : 2),
      right: Radius.circular(last ? 6 : 2),
    );
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: CritiqueFocusable(
        onTap: onTap,
        borderRadius: radius,
        semanticLabel: label,
        child: ExcludeSemantics(
          child: Container(
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? AppColors.amberTint : AppColors.backgroundSolid,
              borderRadius: radius,
              border: Border.all(
                color: selected
                    ? AppColors.amber.withValues(alpha: 0.7)
                    : AppColors.inputBorder,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? AppColors.amber : AppColors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Consumo neste projeto · 7 dias": execuções, tokens e o peso das
/// críticas de hoje na janela de 5 h.
class CritiqueUsageCard extends ConsumerWidget {
  const CritiqueUsageCard({super.key, required this.workspaceId});

  final int workspaceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usage = ref.watch(critiqueUsageProvider(workspaceId));
    return Column(
      key: const ValueKey('critique-usage'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Heading('CONSUMO NESTE PROJETO · 7 DIAS'),
        _Box(
          child: switch (usage) {
            AsyncData(:final value) => _usage(value),
            AsyncError(:final error) => Text(
              'Não consegui ler o consumo: $error',
              style: const TextStyle(fontSize: 12, color: AppColors.red),
            ),
            _ => const SizedBox(
              height: 32,
              child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          },
        ),
      ],
    );
  }

  Widget _usage(CritiqueUsage u) {
    if (u.runs == 0) {
      return const Text(
        'Nenhuma crítica rodou neste projeto nos últimos 7 dias.',
        key: ValueKey('critique-usage-empty'),
        style: KnowledgeTokens.hintStyle,
      );
    }
    final five = u.fiveHourToday;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${u.runs} ${u.runs == 1 ? 'crítica' : 'críticas'}',
                key: const ValueKey('critique-usage-runs'),
                style: const TextStyle(fontSize: 13, color: AppColors.text),
              ),
            ),
            Text(
              '${formatTokenWords(u.tokens)} tokens',
              key: const ValueKey('critique-usage-tokens'),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
              ),
            ),
          ],
        ),
        if (five != null) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: five.clamp(0.0, 1.0),
              minHeight: 5,
              color: AppColors.teal,
              backgroundColor: AppColors.surfaceRaisedSolid,
            ),
          ),
        ],
        const SizedBox(height: 6),
        Text(
          five == null
              ? 'O peso na janela de 5 h aparece quando a régua de uso '
                    'estiver pronta.'
              : five * 100 < 99.5
              ? '${formatQuota(five)} da janela de 5 h nas críticas de hoje'
              : '${formatFiveHour(five)} nas críticas de hoje',
          key: const ValueKey('critique-usage-five-hour'),
          style: KnowledgeTokens.hintStyle,
        ),
      ],
    );
  }
}

/// P11: a crítica lê o repositório, sempre em somente leitura e com
/// orçamento curto. Informativo: não há o que desligar.
class CritiqueReadsCode extends StatelessWidget {
  const CritiqueReadsCode({super.key});

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('critique-reads-code'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const _Heading('A CRÍTICA LÊ O CÓDIGO'),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.lock_outline,
              size: 15,
              color: AppColors.teal,
              semanticLabel: 'Somente leitura',
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Lê o repositório em somente leitura para citar arquivos '
              'reais, com orçamento curto: até $critiqueMaxTurns turnos, '
              '${formatUsd(critiqueMaxBudgetUsd)} e '
              '${critiqueTimeout.inMinutes} minutos por crítica. Nunca '
              'grava nada.',
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: AppColors.text,
              ),
            ),
          ),
        ],
      ),
    ],
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      header: true,
      child: Text(text, style: KnowledgeTokens.groupStyle),
    ),
  );
}

class _Box extends StatelessWidget {
  const _Box({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: KnowledgeTokens.rowBackground,
      borderRadius: BorderRadius.circular(KnowledgeTokens.rowRadius),
      border: Border.all(color: KnowledgeTokens.rowBorder),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
      child: child,
    ),
  );
}
