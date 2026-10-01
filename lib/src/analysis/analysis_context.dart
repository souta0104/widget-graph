import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:path/path.dart' as p;

AnalysisContextCollection createAnalysisContextCollection({
  required List<String> includedPaths,
}) {
  return AnalysisContextCollection(
    includedPaths: includedPaths,
    sdkPath: _sdkPathOverride(),
  );
}

String? _sdkPathOverride() {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot == null) return null;
  return p.join(flutterRoot, 'bin', 'cache', 'dart-sdk');
}
