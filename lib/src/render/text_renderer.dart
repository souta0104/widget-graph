import '../models/widget_node.dart';

String renderText(WidgetNode root) {
  final buffer = StringBuffer();
  _writeNodeHeader(buffer, root);
  _writeChildren(buffer, root, '');
  return buffer.toString();
}

void _writeNodeHeader(StringBuffer buffer, WidgetNode node) {
  final params = node.parameters
      .map((p) {
        final requiredPrefix = p.isRequired ? 'required ' : '';
        final optionalSuffix = p.isRequired ? '' : ' (optional)';
        return '$requiredPrefix${p.name}: ${p.typeDisplay}$optionalSuffix';
      })
      .join(', ');
  buffer.write('${node.className}($params)');
}

void _writeChildren(StringBuffer buffer, WidgetNode node, String prefix) {
  final entries = <void Function(StringBuffer, String, String)>[];

  for (final edge in node.children) {
    entries.add((buf, branch, childPrefix) {
      buf.write('\n$branch');
      final child = edge.node;
      if (child.isCircular) {
        buf.write('⟳ ${child.className} (circular reference)');
      } else {
        _writeNodeHeader(buf, child);
        _writeChildren(buf, child, childPrefix);
      }
    });
  }

  if (node.providerNames.isNotEmpty) {
    entries.add((buf, branch, childPrefix) {
      buf.write('\n$branch[providers: ${node.providerNames.join(', ')}]');
    });
  }

  for (var i = 0; i < entries.length; i++) {
    final isLast = i == entries.length - 1;
    final branch = isLast ? '$prefix└─ ' : '$prefix├─ ';
    final childPrefix = isLast ? '$prefix   ' : '$prefix│  ';
    entries[i](buffer, branch, childPrefix);
  }
}
