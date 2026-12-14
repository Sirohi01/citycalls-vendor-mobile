import 'package:material_ui/material_ui.dart';

class LazyTabStack extends StatefulWidget {
  const LazyTabStack({super.key, required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<LazyTabStack> createState() => _LazyTabStackState();
}

class _LazyTabStackState extends State<LazyTabStack> {
  late final Set<int> _opened = {widget.index};

  @override
  void didUpdateWidget(covariant LazyTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    _opened.removeWhere((index) => index >= widget.children.length);
    _opened.add(widget.index);
  }

  @override
  Widget build(BuildContext context) => IndexedStack(
    index: widget.index,
    children: [
      for (var i = 0; i < widget.children.length; i++)
        if (_opened.contains(i))
          TickerMode(enabled: widget.index == i, child: widget.children[i])
        else
          const SizedBox.shrink(),
    ],
  );
}
