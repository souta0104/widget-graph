import 'package:analyzer/dart/element/element2.dart';

import '../models/param_info.dart';

List<ParamInfo> extractParams(InterfaceElement2 element) {
  ConstructorElement2? unnamedConstructor;
  for (final constructor in element.constructors2) {
    if (constructor.name3 == 'new' || constructor.name3 == null || constructor.name3 == '') {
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
