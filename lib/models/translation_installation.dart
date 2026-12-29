enum TranslationInstallationStatus {
  checking,
  notInstalled,
  installedCurrent,
  installedOutdated,
  incomplete,
  modified,
  incompatibleGameBuild,
  unverifiable,
}

class TranslationVerificationResult {
  const TranslationVerificationResult({
    required this.status,
    this.receiptVersion,
    this.checkedFiles = 0,
    this.totalFiles = 0,
    this.missingFiles = const [],
    this.modifiedFiles = const [],
    this.message = '',
  });

  final TranslationInstallationStatus status;
  final String? receiptVersion;
  final int checkedFiles;
  final int totalFiles;
  final List<String> missingFiles;
  final List<String> modifiedFiles;
  final String message;

  bool get isInstalled =>
      status == TranslationInstallationStatus.installedCurrent ||
      status == TranslationInstallationStatus.installedOutdated ||
      status == TranslationInstallationStatus.incomplete ||
      status == TranslationInstallationStatus.modified ||
      status == TranslationInstallationStatus.incompatibleGameBuild;

  Map<String, Object?> toDiagnosticJson() => {
    'status': status.name,
    'receiptVersion': receiptVersion,
    'checkedFiles': checkedFiles,
    'totalFiles': totalFiles,
    'missingFiles': missingFiles.take(30).toList(),
    'modifiedFiles': modifiedFiles.take(30).toList(),
    'message': message,
  };
}
