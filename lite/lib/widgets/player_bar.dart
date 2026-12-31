import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../models.dart';
import '../playback.dart';

/// A thin bar while a recording plays: the meeting, the time, pause and
/// close. Hidden when nothing plays.
class PlayerBar extends StatelessWidget {
  const PlayerBar({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<PlayingNow?>(
        valueListenable: LinePlayer.i.now,
        builder: (context, p, _) {
          if (p == null) return const SizedBox.shrink();
          return Material(
            elevation: 3,
            child: SafeArea(
              top: false,
              child: ListTile(
                dense: true,
                leading: IconButton(
                  tooltip: p.playing ? t('play.pause') : t('play.play'),
                  icon: Icon(p.playing ? Icons.pause : Icons.play_arrow),
                  onPressed: LinePlayer.i.toggle,
                ),
                title: Text(p.meeting.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(clock(p.seconds)),
                trailing: IconButton(
                  tooltip: t('play.close'),
                  icon: const Icon(Icons.close),
                  onPressed: LinePlayer.i.stop,
                ),
              ),
            ),
          );
        },
      );
}
