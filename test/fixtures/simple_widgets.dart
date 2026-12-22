import 'package:flutter/material.dart';

import 'alias_providers.dart' as aliases;

import 'package:flutter_riverpod/flutter_riverpod.dart';

final fooProvider = Provider<int>((ref) => 42);
final barProvider = Provider.family<int, int>((ref, id) => id);

class SampleConsumerWidget extends ConsumerWidget {
  const SampleConsumerWidget({
    super.key,
    required this.title,
    this.count = 0,
    this.rank,
  });

  final String title;
  final int count;
  final int? rank;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(fooProvider);
    final other = ref.watch(barProvider(1));
    ref.listen(fooProvider, (previous, next) {});
    final meta = NotAWidget(value: value + other);
    return Column(
      children: [
        Text(title),
        SampleLeafWidget(value: meta.value),
      ],
    );
  }
}

class SampleLeafWidget extends StatelessWidget {
  const SampleLeafWidget({required this.value});

  final int value;

  @override
  Widget build(BuildContext context) {
    return Text('$value');
  }
}

class SampleRecursiveA extends StatelessWidget {
  const SampleRecursiveA();

  @override
  Widget build(BuildContext context) {
    return const SampleRecursiveB();
  }
}

class SampleRecursiveB extends StatelessWidget {
  const SampleRecursiveB();

  @override
  Widget build(BuildContext context) {
    return const SampleRecursiveA();
  }
}

class NotAWidget {
  const NotAWidget({required this.value});

  final int value;
}

class OnlyNamedConstructor {
  OnlyNamedConstructor.named({required this.value});

  final int value;
}

class SampleStatefulWidget extends StatefulWidget {
  const SampleStatefulWidget({required this.label});

  final String label;

  @override
  State<SampleStatefulWidget> createState() => _SampleStatefulWidgetState();
}

class _SampleStatefulWidgetState extends State<SampleStatefulWidget> {
  @override
  Widget build(BuildContext context) {
    return Text(widget.label);
  }
}

class SampleTwoCallSitesWidget extends StatelessWidget {
  const SampleTwoCallSitesWidget();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [SampleLeafWidget(value: 1), SampleLeafWidget(value: 2)],
    );
  }
}

class SampleTwoExternalLeavesWidget extends StatelessWidget {
  const SampleTwoExternalLeavesWidget();

  @override
  Widget build(BuildContext context) {
    return Column(children: [Text('a'), Text('b')]);
  }
}

class SampleConditionalChildrenWidget extends StatelessWidget {
  const SampleConditionalChildrenWidget();

  @override
  Widget build(BuildContext context) {
    final statementChildren = <Widget>[];
    if (context.mounted) {
      statementChildren.add(const Text('statement then'));
    } else {
      statementChildren.add(const Text('statement else'));
    }

    switch (statementChildren.length) {
      case 0:
        statementChildren.add(const Text('switch statement case'));
      default:
        statementChildren.add(const Text('switch statement default'));
    }

    return Column(
      children: [
        if (context.mounted) ...[
          if (statementChildren.isEmpty)
            const Text('nested if element')
          else ...[
            const Text('spread else'),
          ],
        ] else ...[
          const Text('if element else'),
        ],
        context.mounted
            ? const Text('conditional then')
            : const Text('conditional else'),
        ...switch (statementChildren.length) {
          0 => [const Text('switch expression case')],
          _ => [const Text('switch expression default')],
        },
        ...statementChildren,
      ],
    );
  }
}

class SampleWidgetWithPassedChildAndBranches extends StatelessWidget {
  const SampleWidgetWithPassedChildAndBranches({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (context.mounted) {
      return Column(children: [const Text('build then')]);
    }
    return Row(children: [const Text('build else')]);
  }
}

class SampleCallerOfWidgetWithPassedChild extends StatelessWidget {
  const SampleCallerOfWidgetWithPassedChild();

  @override
  Widget build(BuildContext context) {
    return SampleWidgetWithPassedChildAndBranches(
      child: const Text('passed child'),
    );
  }
}

// Riverpodの実際のNotifier/FutureProvider APIには依存せず、
// `.notifier`/`.future`プロパティアクセスとfamily呼び出しのAST形状
// (PrefixedIdentifier / PropertyAccess / MethodInvocation)だけを
// 再現するための最小限のスタブ。
class _ProviderHandle {
  const _ProviderHandle();

  _ProviderHandle get notifier => this;
  _ProviderHandle get future => this;
  _ProviderHandle call(int id) => this;
}

final fooNotifierProvider = const _ProviderHandle();
final fooFutureProvider = const _ProviderHandle();
final barFamilyNotifierProvider = const _ProviderHandle();

class SampleProviderAccessWidget extends ConsumerWidget {
  const SampleProviderAccessWidget();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(fooProvider);
    ref.watch(fooProvider);
    ref.read(fooNotifierProvider.notifier);
    ref.watch(fooFutureProvider.future);
    ref.read(barFamilyNotifierProvider(1).notifier);
    return const SizedBox();
  }
}

class SampleDotShorthandDefaultsWidget extends StatelessWidget {
  const SampleDotShorthandDefaultsWidget({this.alignment = .center});

  final MainAxisAlignment alignment;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: alignment,
      children: const [Text('dot shorthand default')],
    );
  }
}

class SampleAliasedProviderWidget extends ConsumerWidget {
  SampleAliasedProviderWidget();

  final _valueProvider = aliases.externalAlias;
  final _familyProvider = barProvider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final localAlias = this._valueProvider;
    final selected = localAlias.select((value) => value);
    final familyAlias = _familyProvider(1);
    ref.watch(selected);
    ref.read(localAlias);
    ref.listen(_valueProvider, (previous, next) {});
    ref.watch(familyAlias);
    return const SizedBox();
  }
}

final derivedProvider = Provider<int>((ref) => ref.watch(fooProvider) + 1);

class SampleDerivedProviderWidget extends ConsumerWidget {
  const SampleDerivedProviderWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Text(ref.watch(derivedProvider).toString());
  }
}

class SampleWhenWidget extends ConsumerWidget {
  const SampleWhenWidget();

  bool get hasValue => true;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.read(fooProvider);
    final ready = hasValue && value > 0;
    final result = ready ? AsyncData(value) : const AsyncLoading<int>();
    return result.when(
      data: (data) => Text('$data'),
      loading: () => const CircularProgressIndicator(),
      error: (error, trace) => const Text('error'),
    );
  }
}
