import 'package:flutter_riverpod/flutter_riverpod.dart';

/// SPEC-116 R6, R18 · the app-side states of the issue of a spec: being
/// created in the background, or failed (the spec stays without `issue:`).
/// The creation (T2) writes it; the header, the badge and the "Não criada"
/// filter of the Specs list (T4) read it. Kept in memory: a failure is
/// shown in the session where it happened.
enum IssueCreationPhase { idle, creating, failed }

class IssueCreation {
  const IssueCreation(this.phase, {this.error});

  static const idle = IssueCreation(IssueCreationPhase.idle);

  final IssueCreationPhase phase;

  /// The text of the error of [IssueCreationPhase.failed].
  final String? error;

  bool get creating => phase == IssueCreationPhase.creating;
  bool get failed => phase == IssueCreationPhase.failed;
}

class IssueCreationState extends Notifier<IssueCreation> {
  IssueCreationState(this.specId);

  final int specId;

  @override
  IssueCreation build() => IssueCreation.idle;

  void creating() => state = const IssueCreation(IssueCreationPhase.creating);

  void failed(String error) =>
      state = IssueCreation(IssueCreationPhase.failed, error: error);

  void reset() => state = IssueCreation.idle;
}

/// Keyed by the spec id.
final issueCreationProvider =
    NotifierProvider.family<IssueCreationState, IssueCreation, int>(
      IssueCreationState.new,
    );
