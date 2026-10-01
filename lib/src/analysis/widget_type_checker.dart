import 'package:analyzer/dart/element/element2.dart';

const _widgetLibraryUri = 'package:flutter/src/widgets/framework.dart';
const _widgetClassName = 'Widget';

bool isWidgetElement(InterfaceElement2 element) {
  for (final supertype in element.allSupertypes) {
    final supertypeElement = supertype.element3;
    if (supertypeElement.name3 == _widgetClassName &&
        supertypeElement.library2.uri.toString() == _widgetLibraryUri) {
      return true;
    }
  }
  return false;
}
