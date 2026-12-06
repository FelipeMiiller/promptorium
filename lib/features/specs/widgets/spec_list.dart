import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/app_database.dart';
import '../../../ui/theme/tokens.dart';
import '../../../ui/widgets/app_pressable.dart';
import '../../board/board_rules.dart';
import '../../sessions/widgets/session_style.dart';
import '../spec_file.dart';
import '../../issues/issue_creation_state.dart';
import '../../issues/issue_filter.dart';
import '../../issues/issue_status_cache.dart';
import '../../issues/widgets/issue_badge.dart';
import 'agent_origin.dart' show AgentCreatedChip;

/// Status colors of the mockup (Aprovada teal, Em revisão amber, …).
Color specStatusColor(SpecStatus s) => switch (s) {
  SpecStatus.approved => AppColors.teal,
  SpecStatus.review => AppColors.amber,
  SpecStatus.draft => AppColors.textSecondary,
  SpecStatus.idea => AppColors.textMuted,
  SpecStatus.done => AppColors.blue,
  SpecStatus.archived => AppColors.textMuted,
};

/// Label and color of [spec] in the list: "Planejada" in yellow while it
/// has a plan and is not approved (SPEC-062 R2), else its status.
({String label, Color color, bool planned}) specListStatus(Spec spec) =>
    specIsPlanned(spec.status, hasPlan: spec.hasPlan)
    ? (label: plannedLabel, color: AppColors.yellow, planned: true)
    : (
        label: specStatusLabel(spec.status),
        color: specStatusColor(spec.status),
        planned: false,
      );

/// "4 etapas · 3 concluídas" / "sem requisitos".
String specStepsMeta(Spec spec, List<SpecStep> rows) {
  final steps = stepsOf(spec, rows);
  if (steps.isEmpty) return 'sem requisitos';
  final (done, total) = progressOf(steps);
  final running = steps.where((s) => s.status == StepStatus.running).length;
  final head = '$total ${total == 1 ? 'etapa' : 'etapas'}';
  if (running > 0) return '$head · $running em execução';
  return '$head · $done ${done == 1 ? 'concluída' : 'concluídas'}';
}

/// Left column of the Specs screen.
class SpecList extends ConsumerStatefulWidget {
  const SpecList({
    super.key,
    required this.specs,
    required this.selectedId,
    required this.stepRows,
    required this.onSelect,
    this.archived = 0,
    this.folder = 'specs',
    this.showArchived = false,
    this.onToggleArchived,
  });

  /// Archived specs of the workspace and whether they are listed.
  final String folder;
  final int archived;
  final bool showArchived;
  final VoidCallback? onToggleArchived;

  final List<Spec> specs;
  final int? selectedId;
  final List<SpecStep> stepRows;
  final ValueChanged<Spec> onSelect;

  @override
  ConsumerState<SpecList> createState() => _SpecListState();
}

class _SpecListState extends ConsumerState<SpecList> {
  /// SPEC-116 R20: the "Issue" filter.
  IssueFilter _issueFilter = IssueFilter.all;

  String get folder => widget.folder;
  int get archived => widget.archived;
  bool get showArchived => widget.showArchived;
  VoidCallback? get onToggleArchived => widget.onToggleArchived;
  int? get selectedId => widget.selectedId;
  List<SpecStep> get stepRows => widget.stepRows;
  ValueChanged<Spec> get onSelect => widget.onSelect;

  @override
  Widget build(BuildContext context) {
    final all = widget.specs;
    final kinds = <int, IssueFilter?>{
      for (final s in all)
        s.id: issueFilterOf(
          s,
          ref.watch(issueStatusProvider(s.id)),
          ref.watch(specIssueCreationProvider(s.id)),
        ),
    };
    // Shown once some spec has (or failed to get) an issue.
    final showFilter =
        _issueFilter != IssueFilter.all ||
        kinds.values.any((k) => k != null && k != IssueFilter.none);
    final counts = issueFilterCounts(kinds.values);
    final filter = showFilter ? _issueFilter : IssueFilter.all;
    final specs = filter == IssueFilter.all
        ? all
        : [
            for (final s in all)
              if (kinds[s.id] == filter) s,
          ];
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.panel,
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
            child: Row(
              children: [
                const Expanded(child: Text('SPECS', style: sectionTitleStyle)),
                if (archived > 0 || showArchived)
                  TextButton(
                    key: const ValueKey('specs-archived-toggle'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    onPressed: onToggleArchived,
                    child: Text(
                      showArchived
                          ? 'Ocultar arquivadas'
                          : 'Arquivadas ($archived)',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (showFilter)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: _IssueFilterBar(
                selected: filter,
                counts: counts,
                onSelect: (f) => setState(() => _issueFilter = f),
              ),
            ),
          Expanded(
            child: specs.isEmpty
                ? Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(
                      all.isNotEmpty
                          ? 'Nenhuma spec com a issue ${filter.label.toLowerCase()}.'
                          : 'Nenhuma spec em $folder/. Coloque arquivos nesta pasta ou use "Nova spec".',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                    itemCount: specs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 2),
                    itemBuilder: (_, i) {
                      final s = specs[i];
                      final active = s.id == selectedId;
                      return AppPressable(
                        borderRadius: BorderRadius.circular(8),
                        hoverTint: AppPressable.tint,
                        child: Material(
                          color: active
                              ? SessionColors.selectedBg
                              : Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                            side: BorderSide(
                              color: active
                                  ? SessionColors.selectedBorder
                                  : Colors.transparent,
                            ),
                          ),
                          child: InkWell(
                            key: ValueKey('spec-item-${s.code}'),
                            borderRadius: BorderRadius.circular(8),
                            hoverColor: Colors.transparent,
                            onTap: () => onSelect(s),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      // The code and the badge take the
                                      // free space (no Spacer splitting it
                                      // with them: "SPEC-0…", "#2…").
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                s.code,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontFamily: AppFonts.mono,
                                                  fontSize: 11,
                                                  color:
                                                      AppColors.textSecondary,
                                                ),
                                              ),
                                            ),
                                            // SPEC-074 R1.
                                            if (s.issueNumber != null) ...[
                                              const SizedBox(width: 6),
                                              Flexible(
                                                child: IssueBadge(spec: s),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      // The status is short: it keeps its
                                      // width, the code gives way.
                                      _StatusText(
                                        specListStatus(s),
                                        key: ValueKey(
                                          'spec-item-status-${s.code}',
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    s.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          specStepsMeta(s, stepRows),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ),
                                      // SPEC-052 R6.
                                      if (s.agentSession != null) ...[
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: AgentCreatedChip(
                                            key: ValueKey(
                                              'spec-item-agent-${s.code}',
                                            ),
                                            small: true,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// The status of an item; "Planejada" has a dot before it, so it does not
/// rely on the color alone (SPEC-062 R2).
class _StatusText extends StatelessWidget {
  const _StatusText(this.status, {super.key});

  final ({String label, Color color, bool planned}) status;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (status.planned) ...[
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: status.color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 5),
      ],
      Text(
        status.label,
        maxLines: 1,
        softWrap: false,
        style: TextStyle(fontSize: 11, color: status.color),
      ),
    ],
  );
}

/// The "Issue" filter of the list (SPEC-116 R20, mock 7): one chip per
/// state with its count.
class _IssueFilterBar extends StatelessWidget {
  const _IssueFilterBar({
    required this.selected,
    required this.counts,
    required this.onSelect,
  });

  final IssueFilter selected;
  final Map<IssueFilter, int> counts;
  final ValueChanged<IssueFilter> onSelect;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: 'Filtro da issue',
    child: Wrap(
      key: const ValueKey('issue-filter'),
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Padding(
          padding: EdgeInsets.only(right: 2),
          child: Text(
            'ISSUE',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: .6,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        for (final f in IssueFilter.values)
          _IssueFilterChip(
            filter: f,
            count: counts[f] ?? 0,
            on: f == selected,
            onTap: () => onSelect(f),
          ),
      ],
    ),
  );
}

class _IssueFilterChip extends StatelessWidget {
  const _IssueFilterChip({
    required this.filter,
    required this.count,
    required this.on,
    required this.onTap,
  });

  final IssueFilter filter;
  final int count;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = on ? AppColors.amber : const Color(0xFFC9CED8);
    return Semantics(
      button: true,
      selected: on,
      label: '${filter.label}, $count',
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('issue-filter-${filter.name}'),
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: on ? const Color(0xFF241E12) : const Color(0xFF1A1E26),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: on ? AppColors.amber : const Color(0xFF3A4250),
            ),
          ),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: filter.label),
                TextSpan(
                  text: ' $count',
                  style: const TextStyle(color: Color(0xFFA0A8B6)),
                ),
              ],
            ),
            style: TextStyle(fontSize: 11, color: fg),
          ),
        ),
      ),
    );
  }
}
