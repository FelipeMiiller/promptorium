// SPEC-115 R11 (tela 5) · "Consumo neste projeto": as execuções de crítica
// do workspace nos últimos 7 dias, lidas do registro de uso (SPEC-081). Toda
// crítica entra no ledger com `usageStep: 'critica'`; a reaproveitada (R5)
// não roda e não aparece aqui.
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';

/// O `step` das críticas no registro de uso.
const critiqueUsageStep = 'critica';

/// A janela do bloco "Consumo neste projeto".
const critiqueUsageWindow = Duration(days: 7);

@immutable
class CritiqueUsage {
  const CritiqueUsage({this.runs = 0, this.tokens = 0, this.fiveHourToday});

  static const empty = CritiqueUsage();

  /// Execuções de crítica (uma por linha do ledger).
  final int runs;

  /// Entrada + escrita de cache + saída, como o custo por spec (SPEC-081).
  final int tokens;

  /// Peso das críticas de hoje na janela de 5 h (0–1); null sem régua.
  final double? fiveHourToday;

  @override
  bool operator ==(Object other) =>
      other is CritiqueUsage &&
      other.runs == runs &&
      other.tokens == tokens &&
      other.fiveHourToday == fiveHourToday;

  @override
  int get hashCode => Object.hash(runs, tokens, fiveHourToday);
}

/// Soma as entradas de crítica de [entries] (as outras ficam de fora).
CritiqueUsage summarizeCritiqueUsage(
  Iterable<UsageEntry> entries, {
  required DateTime now,
}) {
  final today = DateTime(now.year, now.month, now.day);
  var runs = 0, tokens = 0;
  double? five;
  for (final e in entries) {
    if (e.step != critiqueUsageStep) continue;
    runs++;
    tokens += e.tokensIn + e.tokensCacheWrite + e.tokensOut;
    final p = e.fiveHourPct;
    if (p != null && !e.at.isBefore(today)) five = (five ?? 0) + p;
  }
  return CritiqueUsage(runs: runs, tokens: tokens, fiveHourToday: five);
}

/// O consumo da crítica no workspace, nos últimos 7 dias.
final critiqueUsageProvider = StreamProvider.autoDispose
    .family<CritiqueUsage, int>((ref, workspaceId) {
      final now = DateTime.now();
      return ref
          .watch(usageEntriesRepoProvider)
          .byWorkspace(
            [workspaceId],
            since: now.subtract(critiqueUsageWindow),
            withSpec: false,
          )
          .map((l) => summarizeCritiqueUsage(l, now: DateTime.now()));
    });
