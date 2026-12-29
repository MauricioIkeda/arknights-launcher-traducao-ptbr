enum PreInstallationCheckStatus { passed, warning, failed }

class PreInstallationCheck {
  const PreInstallationCheck({
    required this.id,
    required this.label,
    required this.detail,
    required this.status,
  });

  final String id;
  final String label;
  final String detail;
  final PreInstallationCheckStatus status;
}

class PreInstallationReport {
  const PreInstallationReport({required this.checks});

  final List<PreInstallationCheck> checks;

  int get passedCount =>
      checks.where((c) => c.status == PreInstallationCheckStatus.passed).length;

  int get warningCount => checks
      .where((c) => c.status == PreInstallationCheckStatus.warning)
      .length;

  int get failedCount =>
      checks.where((c) => c.status == PreInstallationCheckStatus.failed).length;

  bool get canProceed => failedCount == 0;
}
