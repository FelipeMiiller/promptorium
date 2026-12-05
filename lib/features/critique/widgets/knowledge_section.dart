// SPEC-115 R10 · Seção "Crítica de abordagem" de Projeto › Configuração
// (tela 5 do canvas): os temas do app com interruptor, contagem e "Ver"; os
// arquivos da base do projeto com "Abrir no editor"; e "Criar
// `docs/arquitetura/`" quando a pasta não existe.
//
// T5 acrescenta "Quando criticar" (modo por gate, R11) no slot [gateModes].
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/system/worktree_launcher.dart';
import '../../../data/providers.dart';
import '../../../ui/theme/knowledge_tokens.dart';
import '../../../ui/theme/tokens.dart';
import '../../../ui/widgets/app_dialog.dart';
import '../../../ui/widgets/markdown/app_markdown.dart';
import '../../project/project_config.dart';
import '../../sessions/widgets/session_style.dart';
import '../knowledge_base.dart';

class KnowledgeSection extends ConsumerStatefulWidget {
  const KnowledgeSection({super.key, required this.workspace, this.gateModes});

  final Workspace workspace;

  /// SLOT DA T5 (R11): o seletor "Quando criticar" (Automático / Botão /
  /// Desligado por gate) entra aqui, acima da base. Null = nada.
  final Widget? gateModes;

  @override
  ConsumerState<KnowledgeSection> createState() => _KnowledgeSectionState();
}

class _KnowledgeSectionState extends ConsumerState<KnowledgeSection> {
  String? _error;
  bool _creating = false;

  String get _root => widget.workspace.path;

  Future<void> _open(String rel) async {
    setState(() => _error = null);
    try {
      await ref
          .read(worktreeLauncherProvider)
          .editor(
            p.join(_root, rel),
            editor: ProjectConfig.loadSync(_root).editorCommand,
            cwd: _root,
          );
    } catch (e) {
      if (mounted) setState(() => _error = 'Não foi possível abrir $rel: $e');
    }
  }

  Future<void> _createDir() async {
    setState(() {
      _creating = true;
      _error = null;
    });
    try {
      await createProjectKnowledgeDir(
        _root,
        files: ref.read(knowledgeFilesProvider),
      );
      ref.invalidate(projectKnowledgeProvider(_root));
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Não foi possível criar a pasta: $e');
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final themes = ref.watch(knowledgeThemesProvider);
    final disabled = ref.watch(
      disabledKnowledgeThemesProvider(widget.workspace.id),
    );
    final project = ref.watch(projectKnowledgeProvider(_root));
    return Column(
      key: const ValueKey('knowledge-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 28),
        const Divider(height: 1, color: AppColors.border),
        const SizedBox(height: 20),
        Semantics(
          header: true,
          child: const Text(
            'Crítica de abordagem',
            style: KnowledgeTokens.titleStyle,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'A IA critica as opções nos gates de decisão. Só aconselha: nunca '
          'escolhe nem bloqueia.',
          style: KnowledgeTokens.hintStyle,
        ),
        // --- T5 · "Quando criticar" (modo por gate, R11) --------------------
        if (widget.gateModes != null) ...[
          const SizedBox(height: 16),
          widget.gateModes!,
        ],
        // ---------------------------------------------------------------------
        const SizedBox(height: 16),
        const _Group('BASE DO APP', 'resumos próprios, em português'),
        switch (themes) {
          AsyncData(:final value) => _appBase(value, disabled),
          AsyncError(:final error) => Text(
            'Não consegui ler a base do app: $error',
            style: const TextStyle(fontSize: 12, color: AppColors.red),
          ),
          _ => const _Loading(),
        },
        const SizedBox(height: 20),
        const _Group('BASE DO PROJETO', 'o projeto manda quando discorda'),
        switch (project) {
          AsyncData(:final value) => _projectBase(value),
          AsyncError(:final error) => Text(
            'Não consegui ler a base do projeto: $error',
            style: const TextStyle(fontSize: 12, color: AppColors.red),
          ),
          _ => const _Loading(),
        },
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error!,
              key: const ValueKey('knowledge-error'),
              style: const TextStyle(fontSize: 12, color: AppColors.red),
            ),
          ),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _appBase(List<LoadedKnowledgeTheme> themes, Set<String> disabled) {
    final on = themes.where((t) => !disabled.contains(t.theme.id)).length;
    final base = composeAppBase(themes, disabled: disabled);
    final kb = (base.bytes / 1024).ceil();
    const limitKb = knowledgeAppBaseLimitBytes ~/ 1024;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final t in themes)
          _ThemeRow(
            theme: t,
            enabled: !disabled.contains(t.theme.id),
            onChanged: (v) => setKnowledgeThemeEnabled(
              ref.read(appSettingsProvider.notifier),
              widget.workspace.id,
              t.theme.id,
              enabled: v,
            ),
            onView: () => showKnowledgeTheme(context, t),
          ),
        Text(
          '$on de ${themes.length} temas ligados · $kb KB de $limitKb KB',
          key: const ValueKey('knowledge-summary'),
          style: KnowledgeTokens.hintStyle,
        ),
      ],
    );
  }

  Widget _projectBase(ProjectKnowledge project) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (project.files.isEmpty)
        const Padding(
          padding: EdgeInsets.only(bottom: KnowledgeTokens.rowGap),
          child: Text(
            'Nenhum arquivo encontrado: a crítica usa só a base do app.',
            key: ValueKey('knowledge-project-empty'),
            style: KnowledgeTokens.hintStyle,
          ),
        ),
      for (final f in project.files)
        _FileRow(file: f, onOpen: () => _open(f.path)),
      if (!project.dirExists)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _FocusRing(
            child: SmallButton(
              key: const ValueKey('knowledge-create-dir'),
              label: _creating ? 'Criando…' : 'Criar docs/arquitetura/',
              icon: Icons.create_new_folder_outlined,
              onTap: _creating ? null : _createDir,
            ),
          ),
        ),
      const _FormatTip(),
    ],
  );
}

/// "Ver" (R10): o Markdown do tema num diálogo de leitura.
Future<void> showKnowledgeTheme(
  BuildContext context,
  LoadedKnowledgeTheme theme,
) => showAppDialog<void>(
  context: context,
  builder: (ctx) => Dialog(
    key: const ValueKey('knowledge-view-dialog'),
    backgroundColor: AppColors.panelSolid,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: AppColors.border),
    ),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 720,
        maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${theme.theme.title} · ${theme.principles.length} '
                    'princípios',
                    style: KnowledgeTokens.titleStyle,
                  ),
                ),
                _FocusRing(
                  child: SmallButton(
                    key: const ValueKey('knowledge-view-close'),
                    label: 'Fechar',
                    onTap: () => Navigator.of(ctx).pop(),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: AppMarkdown(data: theme.markdown),
            ),
          ),
        ],
      ),
    ),
  ),
);

class _Group extends StatelessWidget {
  const _Group(this.title, this.hint);

  final String title;
  final String hint;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      header: true,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: title, style: KnowledgeTokens.groupStyle),
            TextSpan(text: '   $hint', style: KnowledgeTokens.hintStyle),
          ],
        ),
      ),
    ),
  );
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 8),
    child: SizedBox(
      width: 16,
      height: 16,
      child: CircularProgressIndicator(strokeWidth: 2),
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: KnowledgeTokens.rowGap),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: KnowledgeTokens.rowBackground,
        borderRadius: BorderRadius.circular(KnowledgeTokens.rowRadius),
        border: Border.all(color: KnowledgeTokens.rowBorder),
      ),
      child: Padding(padding: KnowledgeTokens.rowPadding, child: child),
    ),
  );
}

class _ThemeRow extends StatelessWidget {
  const _ThemeRow({
    required this.theme,
    required this.enabled,
    required this.onChanged,
    required this.onView,
  });

  final LoadedKnowledgeTheme theme;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final VoidCallback onView;

  @override
  Widget build(BuildContext context) {
    final t = theme.theme;
    final count = theme.principles.length;
    final detail = ' · $count princípio${count == 1 ? '' : 's'} · ${t.prefix}';
    return _Card(
      key: ValueKey('knowledge-theme-row-${t.id}'),
      child: Row(
        children: [
          _FocusRing(
            radius: 14,
            child: SizedBox(
              height: 28,
              child: FittedBox(
                child: Semantics(
                  label: 'Usar ${t.title} na crítica',
                  child: Switch(
                    key: ValueKey('knowledge-theme-${t.id}'),
                    value: enabled,
                    onChanged: onChanged,
                    activeThumbColor: AppColors.backgroundSolid,
                    activeTrackColor: AppColors.teal,
                    inactiveThumbColor: AppColors.textSecondary,
                    inactiveTrackColor: AppColors.backgroundSolid,
                    trackOutlineColor: const WidgetStatePropertyAll(
                      AppColors.inputBorder,
                    ),
                    focusColor: Colors.transparent,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: t.title, style: KnowledgeTokens.nameStyle),
                  TextSpan(text: detail, style: KnowledgeTokens.hintStyle),
                ],
              ),
              key: ValueKey('knowledge-theme-label-${t.id}'),
            ),
          ),
          _FocusRing(
            child: SmallButton(
              key: ValueKey('knowledge-view-${t.id}'),
              label: 'Ver',
              semanticLabel: 'Ver ${t.title}',
              onTap: onView,
            ),
          ),
        ],
      ),
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({required this.file, required this.onOpen});

  final ProjectKnowledgeFile file;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final range = file.idRange;
    return _Card(
      key: ValueKey('knowledge-file-${file.path}'),
      child: Row(
        children: [
          Expanded(
            child: Text(
              file.path,
              style: KnowledgeTokens.pathStyle,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (range != null)
            _Tag(range, highlighted: true)
          else if (file.isAgents)
            const _Tag('regras gerais'),
          const SizedBox(width: 8),
          _FocusRing(
            child: SmallButton(
              key: ValueKey('knowledge-open-${file.path}'),
              label: 'Abrir no editor',
              semanticLabel: 'Abrir ${file.path} no editor',
              onTap: onOpen,
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.highlighted = false});

  final String text;
  final bool highlighted;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: highlighted ? KnowledgeTokens.idTagBackground : null,
      borderRadius: BorderRadius.circular(4),
      border: Border.all(
        color: highlighted
            ? KnowledgeTokens.idTagBorder
            : AppColors.inputBorder,
      ),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontFamily: highlighted ? AppFonts.mono : null,
        color: highlighted
            ? KnowledgeTokens.idTagText
            : KnowledgeTokens.plainTagText,
      ),
    ),
  );
}

class _FormatTip extends StatelessWidget {
  const _FormatTip();

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('knowledge-format-tip'),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: KnowledgeTokens.tipBackground,
      borderRadius: BorderRadius.circular(KnowledgeTokens.rowRadius),
      border: Border.all(color: KnowledgeTokens.tipBorder),
    ),
    child: const Text.rich(
      TextSpan(
        style: TextStyle(fontSize: 12, color: AppColors.text, height: 1.4),
        children: [
          TextSpan(
            text: 'Princípio do projeto: ',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          TextSpan(text: 'um título com o ID, por exemplo '),
          TextSpan(
            text: '## PRJ-08 · Telas não acessam o banco',
            style: TextStyle(fontFamily: AppFonts.mono),
          ),
          TextSpan(text: ', seguido do texto. A crítica cita o ID.'),
        ],
      ),
    ),
  );
}

/// Anel de foco visível só no foco de teclado (validação do canvas): o
/// controle dentro dele recebe o foco; o anel acompanha.
class _FocusRing extends StatefulWidget {
  const _FocusRing({required this.child, this.radius = 6});

  final Widget child;
  final double radius;

  @override
  State<_FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<_FocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final keyboard =
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (f) => setState(() => _focused = f),
      child: Container(
        foregroundDecoration: _focused && keyboard
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(widget.radius + 2),
                border: Border.all(
                  color: KnowledgeTokens.focusRing,
                  width: KnowledgeTokens.focusRingWidth,
                  strokeAlign: BorderSide.strokeAlignOutside,
                ),
              )
            : null,
        child: widget.child,
      ),
    );
  }
}
