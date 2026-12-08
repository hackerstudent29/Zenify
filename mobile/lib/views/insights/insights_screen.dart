import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../features/replay/presentation/v2/replay_host_adapter.dart';
import '../../features/replay/presentation/v2/replay_pages.dart';
import '../../services/auth_state.dart';
import '../../services/dock_visibility.dart';
import '../../services/player_state.dart';

/// Insights now IS Replay: one experience, one design system.
/// (All Insights & Replay v1 capabilities unified in Zen Replay v2.)
class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> with HideDocksMixin {
  late final AppReplayHost _host = AppReplayHost(
    playerState: context.read<PlayerState>(),
    authState: context.read<AuthState>(),
  );

  @override
  Widget build(BuildContext context) =>
      ReplayExperience(host: _host, prepare: _host.prepare);
}
