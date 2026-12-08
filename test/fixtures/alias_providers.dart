import 'package:flutter_riverpod/flutter_riverpod.dart';

final externalProvider = Provider<int>((ref) => 1);
final externalAlias = externalProvider;
