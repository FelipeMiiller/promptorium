import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../ui/theme/tokens.dart';
import '../../ui/widgets/app_dialog.dart';
import '../issues/widgets/new_spec_issue_option.dart';
import '../project/project_config.dart';
import '../sessions/widgets/session_style.dart';
import 'spec_service.dart';
import 'spec_version.dart';

/// "Criar em branco" (SPEC-039 R2): asks the title and writes
/// `<pasta das specs>/SPEC-NNN-<slug>.md` from the template.
Future<Spec?> showNewSpecDialog(BuildContext context) => showAppDialog<Spec>(
  context: context,
  barrierColor: AppColors.scrim,
  builder: (_) => const NewSpecDialog(),
);

class NewSpecDialog extends ConsumerStatefulWidget {
  const NewSpecDialog({super.key});

  @override
  ConsumerState<NewSpecDialog> createState() => _NewSpecDialogState();
}

class _NewSpecDialogState extends ConsumerState<NewSpecDialog> {
  final _title = TextEditingController();

  /// SPEC-116 (T6): the `versao:` of the spec and the milestone of its
  /// issue, starting at the next minor version of the project.
  final _version = TextEditingController();
  bool _versionTouched = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final ws = ref.read(activeWorkspaceProvider);
    if (ws != null) {
      ref.listenManual(
        suggestedSpecVersionProvider(ws.path),
        (_, next) => _suggest(next.value),
        fireImmediately: true,
      );
    }
  }

  /// The next minor version, until the person types (T6).
  void _suggest(String? v) {
    if (v == null || _versionTouched || _version.text.isNotEmpty) return;
    _version.text = v;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _title.dispose();
    _version.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final ws = ref.read(activeWorkspaceProvider);
    if (ws == null) {
      setState(() => _error = 'Selecione um workspace na barra de título.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final version = _version.text.trim();
      final spec = await ref
          .read(specServiceProvider)
          .create(
            ws,
            title: _title.text,
            render: version.isEmpty
                ? null
                : (code) => withSpecVersion(
                    newSpecMarkdown(code: code, title: _title.text.trim()),
                    version,
                  ),
          );
      if (mounted) Navigator.of(context).pop(spec);
    } on SpecException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(activeWorkspaceProvider);
    final folder = ws == null
        ? ProjectConfig.defaultSpecsDir
        : ref.watch(projectConfigProvider(ws.path)).value?.specsDir ??
              ProjectConfig.loadSync(ws.path).specsDir;
    return Align(
      alignment: const Alignment(0, -0.5),
      child: Material(
        key: const ValueKey('new-spec-dialog'),
        color: AppColors.panel,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: AppColors.border),
          borderRadius: BorderRadius.circular(10),
        ),
        child: SizedBox(
          width: 460,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Criar em branco',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  // The folder of the project's config (`specs:`), not a
                  // fixed `specs/`.
                  'Cria $folder/SPEC-NNN-<titulo>.md com status rascunho.',
                  key: const ValueKey('new-spec-blank-path'),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('new-spec-title'),
                  controller: _title,
                  autofocus: true,
                  onSubmitted: (_) => _submit(),
                  style: const TextStyle(fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Ex.: Kanban de tarefas',
                    isDense: true,
                    filled: true,
                    fillColor: AppColors.background,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(6),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text(
                      'Versão',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 140,
                      child: TextField(
                        key: const ValueKey('new-spec-version'),
                        controller: _version,
                        onChanged: (_) =>
                            setState(() => _versionTouched = true),
                        onSubmitted: (_) => _submit(),
                        style: const TextStyle(
                          fontSize: 13,
                          fontFamily: AppFonts.mono,
                        ),
                        decoration: InputDecoration(
                          hintText: 'ex.: 0.31.0',
                          isDense: true,
                          filled: true,
                          fillColor: AppColors.background,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: const BorderSide(
                              color: AppColors.border,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Vira o versao: da spec e o milestone da issue. '
                        'Vazia, sem milestone.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: const TextStyle(fontSize: 12, color: AppColors.red),
                  ),
                ],
                // SPEC-116 R5: the issue of the spec, by the project's mode.
                if (ref.watch(activeWorkspaceProvider) case final ws?) ...[
                  const SizedBox(height: 14),
                  NewSpecIssueOption(
                    key: const ValueKey('new-spec-blank-issue'),
                    workspace: ws,
                    version: _version.text.trim().isEmpty
                        ? null
                        : _version.text.trim(),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    SmallButton(
                      label: 'Voltar',
                      onTap: _busy ? null : () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(width: 8),
                    AmberButton(
                      key: const ValueKey('new-spec-submit'),
                      label: _busy ? 'Criando…' : 'Criar spec',
                      onTap: _busy ? null : _submit,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
