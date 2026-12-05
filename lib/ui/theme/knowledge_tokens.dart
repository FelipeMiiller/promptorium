import 'package:flutter/material.dart';

import 'tokens.dart';

/// Tokens da seção "Crítica de abordagem" de Projeto › Configuração
/// (SPEC-115 R10, tela 5 do canvas). A validação do canvas pediu foco de
/// teclado visível e contraste adequado: textos secundários usam
/// [AppColors.textSecondary] (≈ 7:1 sobre [AppColors.panelSolid]), nunca
/// [AppColors.textMuted], e todo controle ganha [focusRing] no foco.
abstract final class KnowledgeTokens {
  /// Anel do foco de teclado (o mesmo âmbar claro do app, SPEC-055 R3).
  static const focusRing = AppColors.amberLight;
  static const focusRingWidth = 2.0;

  /// Cartão de cada tema e de cada arquivo do projeto.
  static const rowBackground = AppColors.surfaceRaised;
  static const rowBorder = AppColors.border;
  static const rowRadius = 8.0;
  static const rowPadding = EdgeInsets.fromLTRB(12, 8, 10, 8);
  static const rowGap = 8.0;

  /// Título da seção e subtítulos (BASE DO APP, BASE DO PROJETO).
  static const titleStyle = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: AppColors.text,
  );
  static const groupStyle = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.6,
    color: AppColors.textSecondary,
  );
  static const hintStyle = TextStyle(
    fontSize: 12,
    color: AppColors.textSecondary,
  );
  static const nameStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: AppColors.text,
  );
  static const pathStyle = TextStyle(
    fontSize: 12,
    fontFamily: AppFonts.mono,
    color: AppColors.text,
  );

  /// Etiqueta dos IDs do projeto (`PRJ-01…04`): âmbar sobre o tom âmbar
  /// (≈ 8:1), e "regras gerais" em cinza claro.
  static const idTagText = AppColors.amber;
  static const idTagBackground = AppColors.amberTint;
  static const idTagBorder = Color(0xFF6B4E22);
  static const plainTagText = AppColors.textSecondary;

  /// Dica do formato dos princípios do projeto.
  static const tipBackground = AppColors.surfaceRaisedSolid;
  static const tipBorder = AppColors.borderHover;
}
