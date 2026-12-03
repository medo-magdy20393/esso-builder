import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:esso_builder/domain/approved_targets.dart';
import 'package:esso_builder/domain/approved_targets_wiring.dart';

final approvedTargetsProvider = Provider<ApprovedTargetsRegistry>((ref) {
  // Empty until productionTargetsWired is flipped with real evidence (T12).
  return buildProductionRegistry();
});