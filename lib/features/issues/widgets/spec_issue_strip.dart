import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../../ui/theme/tokens.dart';
import '../../../ui/widgets/app_toast.dart';
import '../../project/project_config.dart';
import '../../specs/spec_service.dart';
import '../issue_divergence.dart';
import '../issue_status_cache.dart';
import '../issue_sync.dart';
import 'issue_badge.dart';

/// SPEC-116 · the issue on the header of a linked spec: the badge with
/// the detailed state (R20) and, without `atualizar-corpo`, "Atualizar a
/// issue" once the spec changed since the last update (R11).
class SpecIssueStrip extends ConsumerStatefulWidget {
  const SpecIssueStrip({super.key, required this.spec});

  final Spec spec;

  @override
  ConsumerState<SpecIssueStrip> createState() => _SpecIssueStripState();
}

class _SpecIssueStripState extends ConsumerState<SpecIssueStrip> {
  bool _updating = false;

  Workspace? get _ws => ref
      .watch(workspacesProvider)
      .value
      ?.where((w) => w.id == widget.spec.workspaceId)
      .firstOrNull;

  Future<void> _update() async {
    setState(() => _updating = true);
    final r = await ref.read(issueSyncProvider).updateNow(widget.spec.id);
    if (!mounted) return;
    setState(() => _updating = false);
    final n = widget.spec.issueNumber;
    ScaffoldMessenger.maybeOf(context)?.showAppToast(
      SnackBar(
        content: Text(
          r.skipped != null
              ? 'Não deu para atualizar a issue #$n: ${r.skipped}'
              : r.bodyEdited || r.comments.isNotEmpty
              ? 'Issue #$n atualizada.'
              : 'A issue #$n já estava em dia.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    if (spec.issueNumber == null) return const SizedBox.shrink();
    final ws = _ws;
    final updateBody = ws == null
        ? true
        : ref.watch(projectConfigProvider(ws.path)).value?.issues.updateBody ??
              true;
    final pending = ref.watch(issueSyncRecordProvider(spec.id)).pending;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IssueBadge(spec: spec),
        if (!updateBody && pending) ...[
          const SizedBox(width: 8),
          SizedBox(
            height: 24,
            child: OutlinedButton(
              key: const ValueKey('spec-issue-update'),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                textStyle: const TextStyle(fontSize: 11.5),
                foregroundColor: AppColors.text,
                side: const BorderSide(color: AppColors.border),
              ),
              onPressed: _updating ? null : _update,
              child: Text(_updating ? 'Atualizando…' : 'Atualizar a issue'),
            ),
          ),
        ],
      ],
    );
  }
}

/// SPEC-116 R21 · the warning on the spec when it and its issue do not
/// match (mock 7): "Arquivar a spec" / "Fechar #N" and "Manter".
class SpecIssueNotice extends ConsumerWidget {
  const SpecIssueNotice({super.key, required this.spec});

  final Spec spec;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (spec.issueNumber == null) return const SizedBox.shrink();
    final cached = ref.watch(issueStatusProvider(spec.id));
    final record = ref.watch(issueSyncRecordProvider(spec.id));
    final d = issueDivergenceOf(
      spec,
      cached,
      now: ref.read(issueSyncClockProvider)(),
      openSinceDone: record.openSinceDone,
    );
    final dismissKey = AppSettingKeys.specIssueWarnDismissed(spec.id);
    final dismissed = ref.watch(
      appSettingsProvider.select((m) => m[dismissKey]),
    );
    if (d == null || dismissed == d.dismissKey) return const SizedBox.shrink();
    final archive =
        d.kind == IssueDivergenceKind.cancelled ||
        d.kind == IssueDivergenceKind.duplicate;
    final close = d.kind == IssueDivergenceKind.notClosedByPr;
    return Container(
      key: ValueKey('spec-issue-notice-${spec.code}'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF241E12),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: const Color(0xFF5C4520)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 16,
            color: AppColors.amber,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: d.title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: ' ${d.detail}'),
                ],
              ),
              style: const TextStyle(
                fontSize: 12,
                height: 1.45,
                color: AppColors.amberLight,
              ),
            ),
          ),
          if (archive) ...[
            const SizedBox(width: 8),
            _button(
              'spec-issue-archive',
              'Arquivar a spec',
              () => unawaited(_archive(context, ref)),
            ),
          ],
          if (close) ...[
            const SizedBox(width: 8),
            _button(
              'spec-issue-close',
              'Fechar #${d.number}',
              () => unawaited(_close(context, ref, d.number)),
            ),
          ],
          const SizedBox(width: 8),
          _button(
            'spec-issue-keep',
            'Manter',
            () => ref
                .read(appSettingsProvider.notifier)
                .set(dismissKey, d.dismissKey),
          ),
        ],
      ),
    );
  }

  Widget _button(String key, String label, VoidCallback onPressed) => SizedBox(
    height: 26,
    child: OutlinedButton(
      key: ValueKey(key),
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        textStyle: const TextStyle(fontSize: 12),
        foregroundColor: AppColors.text,
        side: const BorderSide(color: AppColors.border),
      ),
      onPressed: onPressed,
      child: Text(label),
    ),
  );

  void _toast(BuildContext context, String text) =>
      ScaffoldMessenger.maybeOf(context)
          ?.showAppToast(SnackBar(content: Text(text)));

  Future<Workspace?> _workspace(WidgetRef ref) =>
      ref.read(workspacesRepoProvider).getById(spec.workspaceId);

  /// "Arquivar a spec": `status: arquivada`, even before it concluded (the
  /// issue was cancelled).
  Future<void> _archive(BuildContext context, WidgetRef ref) async {
    final ws = await _workspace(ref);
    if (ws == null) return;
    final service = ref.read(specServiceProvider);
    try {
      final text = await service.read(ws, spec);
      if (text == null) {
        throw SpecException('O arquivo ${spec.path} não existe.');
      }
      await service.save(
        ws,
        spec,
        SpecDocument.parse(text).withMeta(status: SpecStatus.archived),
      );
      if (context.mounted) _toast(context, '${spec.code} arquivada.');
    } catch (e) {
      if (context.mounted) _toast(context, 'Não deu para arquivar: $e');
    }
  }

  /// "Fechar #N": closes the issue as completed, when the client can;
  /// else opens it in the browser.
  Future<void> _close(BuildContext context, WidgetRef ref, int n) async {
    final ws = await _workspace(ref);
    if (ws == null) return;
    final r = await ref.read(issueSyncProvider).closeIssue(ws, n);
    if (!context.mounted) return;
    if (r.closed) {
      _toast(context, 'Issue #$n fechada.');
    } else if (r.unsupported) {
      await openIssue(context, ref, spec.workspaceId, n);
    } else {
      _toast(context, r.error ?? 'Não deu para fechar a issue #$n.');
    }
  }
}
