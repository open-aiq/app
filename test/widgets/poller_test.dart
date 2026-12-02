import 'package:app/widgets/poller.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

class _Polled extends StatefulWidget {
  const _Polled({required this.onTick});

  final VoidCallback onTick;

  @override
  State<_Polled> createState() => _PolledState();
}

class _PolledState extends State<_Polled> {
  late final _poller = Poller(
    interval: const Duration(minutes: 1),
    onTick: widget.onTick,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _poller.watch(context);
  }

  @override
  void dispose() {
    _poller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  testWidgets('ticks while showing, pauses while hidden, catches up after', (
    tester,
  ) async {
    var ticks = 0;
    Widget app({required bool showing}) => TickerMode(
      enabled: showing,
      child: _Polled(onTick: () => ticks++),
    );

    await tester.pumpWidget(app(showing: true));
    expect(ticks, 1, reason: 'the first tick is right away');
    await tester.pump(const Duration(minutes: 1));
    expect(ticks, 2);

    await tester.pumpWidget(app(showing: false));
    await tester.pump(const Duration(minutes: 5));
    expect(ticks, 2, reason: 'a hidden tab does not poll');

    await tester.pumpWidget(app(showing: true));
    expect(ticks, 3, reason: 'showing again after a missed tick catches up');

    await tester.pumpWidget(app(showing: false));
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpWidget(app(showing: true));
    expect(ticks, 3, reason: 'a quick look away does not refetch');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 5));
    expect(ticks, 3, reason: 'nothing runs while the app is away');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(ticks, 4);

    await tester.pumpWidget(const SizedBox());
  });
}
