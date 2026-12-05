// SPEC-115 R11 (armazenamento), R16 · Modo de cada gate e estado da crítica.
//
// As telas dos gates (T3, T4) observam [critiqueControllerProvider] com o
// [CritiqueTarget] do item e chamam [CritiqueController.load] quando as
// opções aparecem. O provider é autoDispose: o gate fechou, a execução em
// andamento é cancelada (R16).
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import 'critique_contract.dart';
import 'critique_models.dart';
import 'critique_service.dart';

/// Modo salvo de [gate] no workspace [workspaceId] (R11); ausente ou
/// inválido = [CritiqueGate.defaultMode].
CritiqueGateMode critiqueGateModeFrom(
  Map<String, String> settings,
  int? workspaceId,
  CritiqueGate gate,
) {
  if (workspaceId == null) return gate.defaultMode;
  return CritiqueGateMode.fromKey(
        settings[AppSettingKeys.critiqueGateMode(workspaceId, gate.key)],
      ) ??
      gate.defaultMode;
}

/// O modo de um gate num workspace (R11).
typedef CritiqueGateRef = ({int workspaceId, CritiqueGate gate});

final critiqueGateModeProvider =
    Provider.family<CritiqueGateMode, CritiqueGateRef>(
      (ref, g) => ref.watch(
        appSettingsProvider.select(
          (s) => critiqueGateModeFrom(s, g.workspaceId, g.gate),
        ),
      ),
    );

/// Grava o modo de [gate] (R11). O modo de fábrica apaga a chave.
Future<void> setCritiqueGateMode(
  AppSettingsController settings,
  int workspaceId,
  CritiqueGate gate,
  CritiqueGateMode mode,
) {
  final key = AppSettingKeys.critiqueGateMode(workspaceId, gate.key);
  return mode == gate.defaultMode
      ? settings.remove(key)
      : settings.set(key, mode.key);
}

/// Fase da crítica de um item (R16).
enum CritiqueStatus {
  /// Modo Botão, ainda sem pedido: o gate mostra "Criticar abordagem".
  idle,

  /// Rodando: esqueleto nos selos.
  generating,
  ready,

  /// "Não consegui criticar: `motivo`" + "Tentar de novo".
  failed,

  /// Gate desligado: nada aparece.
  off,
}

@immutable
class CritiqueState {
  const CritiqueState({
    required this.status,
    this.critique,
    this.failure,
    this.hasProjectBase = true,
    this.reused = false,
    this.estimatedTokens,
    this.rowId,
    this.request,
  });

  const CritiqueState.idle({this.estimatedTokens, this.hasProjectBase = true})
    : status = CritiqueStatus.idle,
      critique = null,
      failure = null,
      reused = false,
      rowId = null,
      request = null;

  static const off = CritiqueState(status: CritiqueStatus.off);

  final CritiqueStatus status;
  final ApproachCritique? critique;

  /// Motivo da falha (R16).
  final String? failure;

  /// Da [KnowledgeContext] usada; falso = "Só a base do app".
  final bool hasProjectBase;

  /// Veio guardada, sem rodar (R5).
  final bool reused;

  /// Estimativa do botão "Criticar abordagem" (R11).
  final int? estimatedTokens;

  /// Linha guardada (R6: gravar o ID de um risco).
  final int? rowId;

  /// O pedido que gerou a crítica pronta (R6, T5): o alvo, o código da spec
  /// e a raiz do workspace para "Registrar como débito/decisão". Null fora
  /// do estado pronto ou num estado montado à mão (sem as ações padrão).
  final CritiqueRequest? request;

  /// O alvo da crítica pronta, quando ela veio de um pedido.
  CritiqueTarget? get target => switch (request) {
    final r? => critiqueTargetOf(r),
    null => null,
  };

  bool get isOff => status == CritiqueStatus.off;
  bool get isGenerating => status == CritiqueStatus.generating;
  bool get isReady => status == CritiqueStatus.ready && critique != null;
  bool get isFailed => status == CritiqueStatus.failed;

  /// R16: aviso discreto "Só a base do app" (nunca com o gate desligado).
  bool get semBaseDoProjeto => !isOff && !hasProjectBase;

  CritiqueState copyWith({
    CritiqueStatus? status,
    ApproachCritique? critique,
    String? failure,
    bool? hasProjectBase,
    bool? reused,
    int? estimatedTokens,
    int? rowId,
    CritiqueRequest? request,
  }) => CritiqueState(
    status: status ?? this.status,
    critique: critique ?? this.critique,
    failure: failure ?? this.failure,
    hasProjectBase: hasProjectBase ?? this.hasProjectBase,
    reused: reused ?? this.reused,
    estimatedTokens: estimatedTokens ?? this.estimatedTokens,
    rowId: rowId ?? this.rowId,
    request: request ?? this.request,
  );
}

/// O item de um gate que tem crítica: o mesmo alvo = o mesmo estado.
typedef CritiqueTarget = ({
  int workspaceId,
  int? specId,
  CritiqueGate gate,
  String itemKey,
});

/// O alvo de [request].
CritiqueTarget critiqueTargetOf(CritiqueRequest request) => (
  workspaceId: request.workspace.id,
  specId: request.specId,
  gate: request.gate,
  itemKey: request.itemKey,
);

/// Estado e ações da crítica de um item (R3, R5, R11, R16). Nunca lança:
/// qualquer erro vira [CritiqueStatus.failed], e o gate segue igual.
class CritiqueController extends Notifier<CritiqueState> {
  CritiqueController(this.target);

  final CritiqueTarget target;

  CritiqueRequest? _request;
  Completer<void>? _cancel;
  int _generation = 0;

  CritiqueGateMode get _mode => ref.read(
    critiqueGateModeProvider((
      workspaceId: target.workspaceId,
      gate: target.gate,
    )),
  );

  @override
  CritiqueState build() {
    ref.onDispose(_cancelRunning);
    // Desligar o gate esconde tudo e cancela o que estiver rodando.
    ref.listen(
      critiqueGateModeProvider((
        workspaceId: target.workspaceId,
        gate: target.gate,
      )),
      (_, mode) {
        if (mode == CritiqueGateMode.off) {
          _cancelRunning();
          state = CritiqueState.off;
        } else if (state.isOff) {
          state = const CritiqueState.idle();
        }
      },
    );
    return _mode == CritiqueGateMode.off
        ? CritiqueState.off
        : const CritiqueState.idle();
  }

  CritiqueService get _service => ref.read(critiqueServiceProvider);

  /// O gate abriu com [request] (R12–R15). Automático: mostra a crítica
  /// guardada ou roda. Botão: mostra a guardada, senão fica em idle com a
  /// estimativa. Desligado: nada.
  Future<void> load(CritiqueRequest request) async {
    _request = request;
    final mode = _mode;
    if (mode == CritiqueGateMode.off) {
      state = CritiqueState.off;
      return;
    }
    final gen = ++_generation;
    try {
      final stored = await _service.stored(request);
      if (!ref.mounted || gen != _generation) return;
      if (stored != null) {
        state = _ready(stored, request);
        return;
      }
      if (mode == CritiqueGateMode.automatic) {
        await _run(request, force: false, gen: gen);
        return;
      }
      final knowledge = await _service.knowledgeFor(request);
      if (!ref.mounted || gen != _generation) return;
      state = CritiqueState.idle(
        estimatedTokens: CritiqueService.estimateTokens(request, knowledge),
        hasProjectBase: knowledge.hasProjectBase,
      );
    } catch (e) {
      if (!ref.mounted || gen != _generation) return;
      state = CritiqueState(status: CritiqueStatus.failed, failure: '$e');
    }
  }

  /// "Criticar abordagem" (modo Botão) e "Tentar de novo": roda, ou mostra
  /// a guardada com a mesma entrada (R5). [request] substitui a entrada.
  Future<void> request([CritiqueRequest? request]) =>
      _start(request, force: false);

  /// "Criticar de novo" (R5): roda mesmo com a mesma entrada.
  Future<void> recritique([CritiqueRequest? request]) =>
      _start(request, force: true);

  /// "Tentar de novo" depois de uma falha.
  Future<void> retry() => _start(null, force: false);

  /// Para a execução em andamento ("Parar"); volta ao idle.
  void cancel() {
    _cancelRunning();
    _generation++;
    if (!state.isOff) {
      state = CritiqueState.idle(hasProjectBase: state.hasProjectBase);
    }
  }

  /// Troca a crítica exibida (T5: ID registrado num risco).
  void replace(ApproachCritique critique) {
    if (state.isReady) state = state.copyWith(critique: critique);
  }

  /// R6: grava [registeredId] (`DT-12`, `DP-04`) no risco [riskIndex] da
  /// opção [optionKey], na linha guardada e na crítica exibida. Sem crítica
  /// pronta guardada, não faz nada.
  Future<void> registerRisk(
    String optionKey,
    int riskIndex,
    String registeredId,
  ) async {
    final rowId = state.rowId;
    final critique = state.critique;
    if (!state.isReady || rowId == null || critique == null) return;
    final next = await _service.registerRisk(
      rowId,
      critique,
      optionKey: optionKey,
      riskIndex: riskIndex,
      registeredId: registeredId,
    );
    // Uma crítica nova no meio (Criticar de novo) não volta a ser a antiga.
    if (!ref.mounted || next == null) return;
    if (identical(state.critique, critique)) replace(next);
  }

  Future<void> _start(CritiqueRequest? request, {required bool force}) async {
    final req = request ?? _request;
    if (req == null) return;
    _request = req;
    if (_mode == CritiqueGateMode.off) {
      state = CritiqueState.off;
      return;
    }
    await _run(req, force: force, gen: ++_generation);
  }

  Future<void> _run(
    CritiqueRequest request, {
    required bool force,
    required int gen,
  }) async {
    _cancelRunning();
    final cancel = _cancel = Completer<void>();
    state = CritiqueState(
      status: CritiqueStatus.generating,
      hasProjectBase: state.hasProjectBase,
      estimatedTokens: state.estimatedTokens,
    );
    try {
      final out = await _service.critique(
        request,
        force: force,
        cancelled: cancel.future,
      );
      if (!ref.mounted || gen != _generation) return;
      state = _ready(out, request);
    } on CritiqueCancelled {
      // R16: o gate fechou ou a pessoa parou; nada a mostrar.
    } catch (e) {
      if (!ref.mounted || gen != _generation) return;
      state = CritiqueState(
        status: CritiqueStatus.failed,
        failure: e is CritiqueFailure ? e.reason : '$e',
        hasProjectBase: state.hasProjectBase,
      );
    } finally {
      if (identical(_cancel, cancel)) _cancel = null;
    }
  }

  CritiqueState _ready(CritiqueOutcome out, CritiqueRequest request) =>
      CritiqueState(
        status: CritiqueStatus.ready,
        critique: out.critique,
        hasProjectBase: out.knowledge.hasProjectBase,
        reused: out.reused,
        rowId: out.rowId,
        request: request,
      );

  void _cancelRunning() {
    final c = _cancel;
    _cancel = null;
    if (c != null && !c.isCompleted) c.complete();
  }
}

/// A crítica de um item de gate (R16). autoDispose: fechar o gate cancela
/// a execução.
final critiqueControllerProvider = NotifierProvider.autoDispose
    .family<CritiqueController, CritiqueState, CritiqueTarget>(
      CritiqueController.new,
    );
