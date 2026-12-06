import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../../ui/theme/tokens.dart';
import '../../../ui/widgets/app_dialog.dart';
import '../../sessions/widgets/session_style.dart';
import '../issue_actions.dart' show unlinkIssue;
import '../issue_new_spec.dart';

/// SPEC-116 R6, R17 · the issue rows of the spec header:
/// - "Criando a issue no GitHub…" while the background creation runs;
/// - "Issue não criada" with the error, "Tentar de novo" and "Ver o erro";
/// - two specs with the same `issue: N`: the warning with "Desligar desta
///   spec".
/// Nothing when none applies.
class IssueCreationStatus extends ConsumerWidget {
  const IssueCreationStatus({super.key, required this.spec});

  final Spec spec;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(issueCreationProvider)[spec.id];
    // The spec got its `issue:` (by the creation or by hand): no failure.
    if (s != null && !s.creating && spec.issueNumber != null) {
      return const SizedBox.shrink();
    }
    if (s != null && s.creating) return _Creating(host: s.host);
    if (s != null) return _Failed(spec: spec, state: s);
    final n = spec.issueNumber;
    if (n == null) return const SizedBox.shrink();
    final specs =
        ref.watch(specsProvider(spec.workspaceId)).value ?? const <Spec>[];
    final same = duplicateIssueSpecs(specs)[n];
    if (same == null || !same.any((x) => x.id == spec.id)) {
      return const SizedBox.shrink();
    }
    return _Duplicate(spec: spec, specs: same, issue: n);
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.color,
    required this.background,
    required this.child,
    this.actions = const [],
  });

  final Color color;
  final Color background;
  final Widget child;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 10),
    padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: color.withValues(alpha: .45)),
    ),
    child: Row(
      children: [
        Expanded(child: child),
        for (final a in actions) ...[const SizedBox(width: 8), a],
      ],
    ),
  );
}

class _Creating extends StatelessWidget {
  const _Creating({required this.host});

  final String host;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Semantics(
      liveRegion: true,
      child: Container(
        key: const ValueKey('issue-creating'),
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(
          color: AppColors.amberTint,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: SessionColors.approvalBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 11,
              height: 11,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: AppColors.amber,
              ),
            ),
            const SizedBox(width: 7),
            Text(
              'Criando a issue no $host…',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.amber,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Failed extends ConsumerWidget {
  const _Failed({required this.spec, required this.state});

  final Spec spec;
  final IssueCreationState state;

  Future<void> _retry(WidgetRef ref) async {
    final ws = await ref.read(workspacesRepoProvider).getById(spec.workspaceId);
    if (ws == null) return;
    await ref.read(issueCreationProvider.notifier).start(ws, spec, retry: true);
  }

  void _show(BuildContext context) => unawaited(
    showAppDialog<void>(
      context: context,
      barrierColor: AppColors.scrim,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('issue-create-error-dialog'),
        backgroundColor: AppColors.panel,
        title: Text(
          'A issue de ${spec.code} não foi criada',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        content: SizedBox(
          width: 520,
          child: SelectableText(
            state.error ?? '',
            style: const TextStyle(
              fontSize: 12,
              height: 1.45,
              fontFamily: AppFonts.mono,
            ),
          ),
        ),
        actions: [
          SmallButton(
            label: 'Fechar',
            height: 34,
            onTap: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = (state.error ?? '').split('\n').first;
    return _Row(
      key: const ValueKey('issue-create-failed'),
      color: AppColors.red,
      background: SessionColors.delBg,
      actions: [
        SmallButton(
          key: const ValueKey('issue-create-retry'),
          label: 'Tentar de novo',
          height: 28,
          onTap: () => unawaited(_retry(ref)),
        ),
        SmallButton(
          key: const ValueKey('issue-create-error'),
          label: 'Ver o erro',
          height: 28,
          onTap: () => _show(context),
        ),
      ],
      child: Text.rich(
        TextSpan(
          children: [
            const TextSpan(
              text: 'Issue não criada · ',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.red,
              ),
            ),
            TextSpan(
              text: error,
              style: const TextStyle(
                fontFamily: AppFonts.mono,
                color: AppColors.text,
              ),
            ),
            const TextSpan(text: ' · a spec ficou sem '),
            const TextSpan(
              text: 'issue:',
              style: TextStyle(fontFamily: AppFonts.mono),
            ),
            const TextSpan(text: ', nada se perdeu.'),
          ],
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
      ),
    );
  }
}

class _Duplicate extends ConsumerWidget {
  const _Duplicate({
    required this.spec,
    required this.specs,
    required this.issue,
  });

  final Spec spec;
  final List<Spec> specs;
  final int issue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final codes = [for (final s in specs) s.code];
    final names = codes.length == 2
        ? '${codes[0]} e ${codes[1]}'
        : '${codes.sublist(0, codes.length - 1).join(', ')} e ${codes.last}';
    return _Row(
      key: const ValueKey('issue-duplicate'),
      color: AppColors.amber,
      background: AppColors.amberTint,
      actions: [
        SmallButton(
          key: const ValueKey('issue-duplicate-unlink'),
          label: 'Desligar desta spec',
          height: 28,
          onTap: () => unawaited(unlinkIssue(context, ref, spec)),
        ),
      ],
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$names apontam para a issue #$issue. ',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const TextSpan(
              text: 'A sincronização fica parada até uma delas se desligar.',
            ),
          ],
        ),
        style: const TextStyle(fontSize: 12, color: AppColors.amberLight),
      ),
    );
  }
}
