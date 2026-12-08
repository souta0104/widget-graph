import 'package:analyzer/dart/element/element.dart';

const _widgetLibraryUri = 'package:flutter/src/widgets/framework.dart';
const _widgetClassName = 'Widget';

bool isWidgetElement(InterfaceElement element) {
  for (final supertype in element.allSupertypes) {
    final supertypeElement = supertype.element;
    if (supertypeElement.name == _widgetClassName &&
        supertypeElement.library.uri.toString() == _widgetLibraryUri) {
      return true;
    }
  }
  return false;
}
