import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/git/issue_host.dart' show IssueHostKind;
import '../../../data/providers.dart';
import '../../../ui/theme/tokens.dart';
import '../../agents/widgets/agent_style.dart' show ToggleBox;
import '../../project/project_config.dart';
import '../../sessions/widgets/session_style.dart';
import '../issue_availability.dart';
import 'new_spec_issue_option.dart' show IssueLabelChip;

/// SPEC-116 R4, R8–R11 · Configuração › Issues: the detected host, the mode
/// of "Criar issue ao criar a spec", the toggles, the labels and the label
/// per spec type, plus the SPEC-074 toggles. Saved in `config.yml` by the
/// view's "Salvar".
class IssuesConfigSection extends ConsumerStatefulWidget {
  const IssuesConfigSection({
    super.key,
    required this.workspace,
    required this.value,
    required this.onChanged,
  });

  final Workspace workspace;
  final IssuesConfig value;
  final ValueChanged<IssuesConfig> onChanged;

  @override
  ConsumerState<IssuesConfigSection> createState() =>
      _IssuesConfigSectionState();
}

/// What each mode does, below the segmented control (R4, R5).
String issueModeHint(IssueCreateMode mode) => switch (mode) {
  IssueCreateMode.automatic =>
    'Automático cria a issue sem perguntar, logo depois da spec. Vale para '
        'Nova spec, spec de ideia e spec de print.',
  IssueCreateMode.ask =>
    'Perguntar põe a caixa no rodapé da Nova spec, marcada. Vale para Nova '
        'spec, spec de ideia e spec de print.',
  IssueCreateMode.off =>
    'Desligado deixa a Nova spec como hoje. "Criar issue" continua no '
        'cabeçalho da spec.',
};

class _IssuesConfigSectionState extends ConsumerState<IssuesConfigSection> {
  final _label = TextEditingController();
  final _cancelled = TextEditingController();
  final _ruleType = TextEditingController();
  final _ruleLabels = TextEditingController();
  bool _addingLabel = false;
  bool _addingCancelled = false;
  bool _addingRule = false;

  IssuesConfig get _v => widget.value;

  @override
  void dispose() {
    _label.dispose();
    _cancelled.dispose();
    _ruleType.dispose();
    _ruleLabels.dispose();
    super.dispose();
  }

  static List<String> _split(String text) => [
    for (final p in text.split(','))
      if (p.trim().isNotEmpty) p.trim(),
  ];

  void _addLabel() {
    final names = _split(_label.text);
    if (names.isNotEmpty) {
      widget.onChanged(
        _v.copyWith(
          labels: [
            ..._v.labels,
            for (final n in names)
              if (!_v.labels.contains(n)) n,
          ],
        ),
      );
    }
    setState(() {
      _label.clear();
      _addingLabel = false;
    });
  }

  /// R19 · `labels-cancelada`.
  void _addCancelled() {
    final names = _split(_cancelled.text);
    if (names.isNotEmpty) {
      widget.onChanged(
        _v.copyWith(
          cancelledLabels: [
            ..._v.cancelledLabels,
            for (final n in names)
              if (!_v.cancelledLabels.contains(n)) n,
          ],
        ),
      );
    }
    setState(() {
      _cancelled.clear();
      _addingCancelled = false;
    });
  }

  void _addRule() {
    final type = _ruleType.text.trim().toLowerCase();
    final labels = _split(_ruleLabels.text);
    if (type.isNotEmpty && labels.isNotEmpty) {
      widget.onChanged(
        _v.copyWith(labelsByType: {..._v.labelsByType, type: labels}),
      );
    }
    setState(() {
      _ruleType.clear();
      _ruleLabels.clear();
      _addingRule = false;
    });
  }

  Widget _check(
    String key,
    String title,
    InlineSpan detail,
    bool value,
    IssuesConfig Function(bool) set,
  ) => MergeSemantics(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 24,
          height: 24,
          child: Checkbox(
            key: ValueKey('config-issues-$key'),
            value: value,
            activeColor: AppColors.amber,
            checkColor: AppColors.onAmber,
            side: const BorderSide(color: AppColors.inputBorder),
            onChanged: (v) => widget.onChanged(set(v ?? false)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onChanged(set(!value)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  detail,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _switch(
    String key,
    String title,
    String detail,
    bool value,
    IssuesConfig Function(bool) set,
  ) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(
            key: ValueKey('config-issues-$key'),
            value: value,
            activeThumbColor: AppColors.amber,
            onChanged: (v) => widget.onChanged(set(v)),
          ),
        ],
      ),
    ),
  );

  static const _mono = TextStyle(fontFamily: AppFonts.mono);

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 6),
    child: Text(
      text,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    ),
  );

  Widget _input(
    Key key,
    TextEditingController c,
    String hint,
    double width,
    VoidCallback onSubmit,
  ) => SizedBox(
    width: width,
    height: 28,
    child: TextField(
      key: key,
      controller: c,
      autofocus: true,
      style: const TextStyle(fontSize: 12, fontFamily: AppFonts.mono),
      decoration: InputDecoration(isDense: true, hintText: hint),
      onSubmitted: (_) => onSubmit(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final a = ref.watch(issueAvailabilityProvider(widget.workspace.path)).value;
    final mode = _v.createOnNewSpec;
    final request = (a?.host ?? IssueHostKind.github).changeRequest;
    final gitlab = a?.host == IssueHostKind.gitlab;
    return Container(
      key: const ValueKey('config-issues-group'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.panel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Issues',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
              if (a != null) IssueHostChip(availability: a),
            ],
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Hospedagem detectada pelo remote '),
                TextSpan(text: a?.remote ?? 'origin', style: _mono),
                const TextSpan(
                  text: ', como no Review. Instância própria do GitLab: ',
                ),
                const TextSpan(text: 'hospedagem:', style: _mono),
                const TextSpan(
                  text: ' no config. Vale para todos que usam o repositório.',
                ),
              ],
            ),
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
          _heading('Criar issue ao criar a spec'),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final m in IssueCreateMode.values)
                IntrinsicWidth(
                  child: ToggleBox(
                    key: ValueKey('config-issues-mode-${m.key}'),
                    on: mode == m,
                    height: 28,
                    onTap: () =>
                        widget.onChanged(_v.copyWith(createOnNewSpec: m)),
                    child: Text(
                      m.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: mode == m ? AppColors.amber : AppColors.text,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            issueModeHint(mode),
            key: const ValueKey('config-issues-mode-hint'),
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth >= 520 ? (c.maxWidth - 16) / 2 : c.maxWidth;
              return Wrap(
                spacing: 16,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: w,
                    child: _check(
                      'milestone',
                      'Milestone da versão',
                      const TextSpan(
                        children: [
                          TextSpan(text: 'usa o '),
                          TextSpan(text: 'versao:', style: _mono),
                          TextSpan(text: '; cria se faltar'),
                        ],
                      ),
                      _v.milestoneFromVersion,
                      (v) => _v.copyWith(milestoneFromVersion: v),
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: _check(
                      'screens',
                      'Telas na issue',
                      const TextSpan(
                        children: [
                          TextSpan(text: 'PNG e HTML de '),
                          TextSpan(
                            text: 'docs/mockups/spec-NNN/',
                            style: _mono,
                          ),
                        ],
                      ),
                      _v.screens,
                      (v) => _v.copyWith(screens: v),
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: _check(
                      'commit-screens',
                      'Commitar as telas geradas',
                      const TextSpan(
                        text:
                            'PNG do HTML e o arquivo da spec, na branch da '
                            'spec (nunca na padrão)',
                      ),
                      _v.commitScreens,
                      (v) => _v.copyWith(commitScreens: v),
                    ),
                  ),
                  SizedBox(
                    width: w,
                    child: _check(
                      'update-body',
                      'Atualizar o corpo quando a spec muda',
                      const TextSpan(
                        text: 'desligado: botão "Atualizar a issue"',
                      ),
                      _v.updateBody,
                      (v) => _v.copyWith(updateBody: v),
                    ),
                  ),
                ],
              );
            },
          ),
          _heading('Labels'),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final l in _v.labels)
                IssueLabelChip(
                  l,
                  key: ValueKey('config-issues-label-$l'),
                  onRemove: () => widget.onChanged(
                    _v.copyWith(labels: [..._v.labels]..remove(l)),
                  ),
                ),
              if (_addingLabel)
                _input(
                  const ValueKey('config-issues-label-input'),
                  _label,
                  'nome, outro',
                  160,
                  _addLabel,
                )
              else
                SmallButton(
                  key: const ValueKey('config-issues-label-add'),
                  label: '+ Label',
                  height: 26,
                  onTap: () => setState(() => _addingLabel = true),
                ),
            ],
          ),
          _heading('Label por tipo de spec'),
          for (final e in _v.labelsByType.entries)
            Padding(
              key: ValueKey('config-issues-rule-${e.key}'),
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  InfoTag(e.key, mono: true),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(
                      Icons.arrow_forward,
                      size: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  for (final l in e.value) ...[
                    IssueLabelChip(l),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      'no lugar de ${_v.labels.isEmpty ? 'nenhuma' : _v.labels.join(', ')}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    key: ValueKey('config-issues-rule-remove-${e.key}'),
                    tooltip: 'Tirar a regra',
                    iconSize: 14,
                    visualDensity: VisualDensity.compact,
                    onPressed: () => widget.onChanged(
                      _v.copyWith(
                        labelsByType: {..._v.labelsByType}..remove(e.key),
                      ),
                    ),
                    icon: const Icon(
                      Icons.close,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          if (_addingRule)
            Row(
              children: [
                _input(
                  const ValueKey('config-issues-rule-type'),
                  _ruleType,
                  'tipo (correcao)',
                  130,
                  _addRule,
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(
                    Icons.arrow_forward,
                    size: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
                _input(
                  const ValueKey('config-issues-rule-labels'),
                  _ruleLabels,
                  'labels (bug)',
                  150,
                  _addRule,
                ),
                const SizedBox(width: 8),
                SmallButton(
                  key: const ValueKey('config-issues-rule-ok'),
                  label: 'Adicionar',
                  height: 26,
                  onTap: _addRule,
                ),
              ],
            )
          else
            Align(
              alignment: Alignment.centerRight,
              child: SmallButton(
                key: const ValueKey('config-issues-rule-add'),
                label: '+ Regra',
                height: 26,
                onTap: () => setState(() => _addingRule = true),
              ),
            ),
          _heading('Labels de cancelada'),
          if (gitlab)
            Wrap(
              key: const ValueKey('config-issues-cancelled'),
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final l in _v.cancelledLabels)
                  IssueLabelChip(
                    l,
                    key: ValueKey('config-issues-cancelled-$l'),
                    onRemove: () => widget.onChanged(
                      _v.copyWith(
                        cancelledLabels: [..._v.cancelledLabels]..remove(l),
                      ),
                    ),
                  ),
                if (_addingCancelled)
                  _input(
                    const ValueKey('config-issues-cancelled-input'),
                    _cancelled,
                    'wontfix, outra',
                    160,
                    _addCancelled,
                  )
                else
                  SmallButton(
                    key: const ValueKey('config-issues-cancelled-add'),
                    label: '+ Label',
                    height: 26,
                    onTap: () => setState(() => _addingCancelled = true),
                  ),
              ],
            ),
          Padding(
            padding: EdgeInsets.only(top: gitlab ? 6 : 0),
            child: Text.rich(
              key: const ValueKey('config-issues-cancelled-hint'),
              TextSpan(
                children: gitlab
                    ? const [
                        TextSpan(
                          text:
                              'O GitLab não guarda o motivo do fechamento: '
                              'uma issue fechada sem MR com uma destas labels '
                              'conta como cancelada.',
                        ),
                      ]
                    : [
                        const TextSpan(
                          text:
                              'Só vale no GitLab. No GitHub, cancelada vem '
                              'do "não planejada" da própria issue. No '
                              'config: ',
                        ),
                        TextSpan(
                          text: _v.cancelledLabels.join(', '),
                          style: _mono,
                        ),
                        const TextSpan(text: '.'),
                      ],
              ),
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          const Divider(height: 24),
          _switch(
            'closes',
            // PR on GitHub, MR on GitLab.
            'Closes #N no $request da spec',
            'O $request de uma spec com issue: N fecha a issue no merge.',
            _v.closesInPr,
            (v) => _v.copyWith(closesInPr: v),
          ),
          _switch(
            'comment',
            'Comentar o andamento nas issues',
            'Um comentário por spec, atualizado a cada nota de andamento do '
                'agente. Quem acompanha a issue vê. Desligado por padrão.',
            _v.commentProgress,
            (v) => _v.copyWith(commentProgress: v),
          ),
          _switch(
            'check',
            'Conferir issues fechadas',
            'A cada 10 minutos com o app aberto, e ao abrir o Quadro.',
            _v.checkClosed,
            (v) => _v.copyWith(checkClosed: v),
          ),
        ],
      ),
    );
  }
}

/// "● GitHub · gh com login" (green) or the problem (amber).
class IssueHostChip extends StatelessWidget {
  const IssueHostChip({super.key, required this.availability});

  final IssueAvailability availability;

  @override
  Widget build(BuildContext context) {
    final a = availability;
    final host = a.host;
    final ok = a.available;
    final color = ok ? AppColors.teal : AppColors.amber;
    final text = ok
        ? '${host?.label ?? 'GitHub'} · ${host?.cli ?? 'gh'} com login'
        : host == null
        ? 'Sem hospedagem'
        : '${host.label} · ${a.title}';
    return Tooltip(
      message: a.reason ?? '',
      child: Container(
        key: const ValueKey('config-issues-host'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: .5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: Text(
                text,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
