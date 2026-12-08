import 'package:analyzer/dart/element/element.dart';

import '../models/param_info.dart';

List<ParamInfo> extractParams(InterfaceElement element) {
  ConstructorElement? unnamedConstructor;
  for (final constructor in element.constructors) {
    if (constructor.name == 'new' ||
        constructor.name == null ||
        constructor.name == '') {
      unnamedConstructor = constructor;
      break;
    }
  }

  if (unnamedConstructor == null) return const [];

  return [
    for (final param in unnamedConstructor.formalParameters)
      ParamInfo(
        name: param.displayName,
        typeDisplay: param.type.getDisplayString(),
        isRequired: param.isRequiredNamed || param.isRequiredPositional,
      ),
  ];
}
