import 'package:path/path.dart' as p;

class SafePathService {
  const SafePathService();

  /// Valida um caminho relativo e garante que ele nunca saia de [baseDir].
  String resolveWithin(String baseDir, String relativePath) {
    final normalizedRel = relativePath.replaceAll('\\', '/').trim();
    if (normalizedRel.isEmpty) {
      throw const FormatException('Caminho relativo vazio.');
    }
    if (normalizedRel.startsWith('/') ||
        normalizedRel.startsWith('//') ||
        RegExp(r'^[A-Za-z]:').hasMatch(normalizedRel)) {
      throw FormatException('Caminho absoluto rejeitado: $relativePath');
    }
    final segments = normalizedRel.split('/');
    for (final segment in segments) {
      if (segment == '..' || segment == '.' || segment.isEmpty) {
        throw FormatException('Segmento inseguro no caminho: $relativePath');
      }
      if (segment.contains('\u0000')) {
        throw FormatException('Caractere nulo no caminho: $relativePath');
      }
    }

    final canonicalBase = p.normalize(p.absolute(baseDir));
    final resolved = p.normalize(p.joinAll([canonicalBase, ...segments]));
    if (!p.isWithin(canonicalBase, resolved)) {
      throw FormatException(
        'Caminho escapou da pasta permitida: $relativePath',
      );
    }
    return resolved;
  }

  String normalizeRelative(String relativePath) =>
      relativePath.replaceAll('\\', '/').replaceAll(RegExp(r'/+'), '/').trim();
}
