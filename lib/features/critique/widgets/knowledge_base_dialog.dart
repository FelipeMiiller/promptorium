// SPEC-115 R16 · O link de "Só a base do app": abre a seção "Crítica de
// abordagem" de Projeto › Configuração (R10) por cima do gate, sem perder o
// que estava aberto.
import 'package:flutter/material.dart';

import '../../../data/providers.dart';
import '../../../ui/theme/tokens.dart';
import '../../../ui/widgets/app_dialog.dart';
import 'critique_button.dart' show CritiqueActionButton;
import 'knowledge_section.dart';

/// Mostra a seção da base de conhecimento de [workspace] num diálogo.
Future<void> showKnowledgeBaseDialog(
  BuildContext context,
  Workspace workspace,
) => showAppDialog<void>(
  context: context,
  barrierColor: AppColors.scrim,
  builder: (ctx) => Dialog(
    key: const ValueKey('knowledge-base-dialog'),
    backgroundColor: AppColors.panel,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: AppColors.border),
    ),
    child: SizedBox(
      width: 640,
      height: 560,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 0),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Projeto › Configuração',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                CritiqueActionButton(
                  key: const ValueKey('knowledge-base-dialog-close'),
                  label: 'Fechar',
                  onTap: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: KnowledgeSection(workspace: workspace),
            ),
          ),
        ],
      ),
    ),
  ),
);
