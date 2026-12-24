import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/pages/info/info_controller.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/player/ext_external_player.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';
import 'package:kazumi/services/video_source/webview_video_source_service.dart';
import 'package:kazumi/utils/episode_url.dart';
import 'package:kazumi/utils/http_headers.dart';

/// Shows the roads (播放线路) and episodes for one source result. Tapping an
/// episode resolves its media URL in the background and hands it straight to
/// the external player; the built-in video page is never opened.
class ExternalEpisodeSheet extends StatefulWidget {
  const ExternalEpisodeSheet({
    super.key,
    required this.infoController,
    required this.plugin,
    required this.searchItem,
    required this.roads,
  });

  final InfoController infoController;
  final Plugin plugin;
  final SearchItem searchItem;
  final List<Road> roads;

  @override
  State<ExternalEpisodeSheet> createState() => _ExternalEpisodeSheetState();
}

class _ExternalEpisodeSheetState extends State<ExternalEpisodeSheet> {
  late final WebViewVideoSourceService _resolver;

  int _roadIndex = 0;
  int? _busyEpisode;
  int? _lastLaunchedEpisode;
  String? _error;
  String? _status;

  ExtPlayerPrefs _prefs = const ExtPlayerPrefs();
  bool _prefsLoaded = false;
  List<ExtPlayerTarget> _players = const <ExtPlayerTarget>[];

  String get _animeName {
    final item = widget.infoController.bangumiItem;
    if (item.nameCn.trim().isNotEmpty) return item.nameCn.trim();
    return item.name.trim();
  }

  String get _resultName {
    final name = widget.searchItem.name.trim();
    return name.isEmpty ? _animeName : name;
  }

  @override
  void initState() {
    super.initState();
    _resolver = WebViewVideoSourceService();
    unawaited(_loadPlayerState());
  }

  @override
  void dispose() {
    unawaited(_resolver.dispose().catchError((Object _) {}));
    super.dispose();
  }

  Future<void> _loadPlayerState() async {
    try {
      final prefs = await ExtExternalPlayer.getPrefs();
      final players = await ExtExternalPlayer.listPlayers();
      if (!mounted) return;
      setState(() {
        _prefs = prefs;
        _players = players;
        _prefsLoaded = true;
      });
    } catch (e) {
      KazumiLogger().w(
        'ExternalEpisodeSheet: failed to load player state',
        error: e,
      );
      if (!mounted) return;
      setState(() => _prefsLoaded = true);
    }
  }

  String _roadLabel(int index) {
    final name = widget.roads[index].name.trim();
    return name.isEmpty ? '线路 ${index + 1}' : name;
  }

  String _episodeLabel(Road road, int index) {
    final label = index < road.identifier.length
        ? road.identifier[index].trim()
        : '';
    return label.isEmpty ? '第 ${index + 1} 集' : label;
  }

  int _episodeCount(Road road) =>
      math.min(road.data.length, road.identifier.length);

  void _selectRoad(int index) {
    if (_busyEpisode != null || index == _roadIndex) return;
    setState(() {
      _roadIndex = index;
      _lastLaunchedEpisode = null;
      _error = null;
      _status = null;
    });
  }

  Future<void> _launchEpisode(int index) async {
    if (_busyEpisode != null) return;
    if (_roadIndex < 0 || _roadIndex >= widget.roads.length) return;
    final road = widget.roads[_roadIndex];
    final count = _episodeCount(road);
    if (index < 0 || index >= count) return;

    final rawPage = road.data[index].trim();
    final pageUrl = normalizeEpisodeUrl(widget.plugin.baseUrl, rawPage);
    if (pageUrl.isEmpty) {
      setState(() => _error = '这一集没有可用的播放页面地址，请换一个线路或选集');
      return;
    }

    final episodeLabel = _episodeLabel(road, index);
    setState(() {
      _busyEpisode = index;
      _lastLaunchedEpisode = null;
      _error = null;
      _status = '正在解析视频地址…';
    });

    try {
      final source = await _resolver.resolve(
        pageUrl,
        useLegacyParser: widget.plugin.useLegacyParser,
      );
      if (!mounted) return;
      if (source.url.trim().isEmpty) {
        setState(() {
          _busyEpisode = null;
          _status = null;
          _error = '解析结果里没有视频地址，请重试或换一个播放源';
        });
        return;
      }

      final plugin = widget.plugin;
      final userAgent = plugin.userAgent.trim().isEmpty
          ? getRandomUA()
          : plugin.userAgent;
      final headers = <String>[
        'User-Agent: $userAgent',
        if (plugin.referer.trim().isNotEmpty)
          'Referer: ${plugin.referer.trim()}',
      ];
      final title = _animeName.isEmpty
          ? episodeLabel
          : '$_animeName - $episodeLabel';

      setState(() => _status = '视频直链已就绪，正在唤起外部播放器…');
      final launched = await ExtExternalPlayer.launch(
        videoUrl: source.url,
        title: title,
        headers: headers,
        targetPackage: _prefs.targetPackage,
      );
      if (!mounted) return;
      if (launched.ok) {
        final playerName = launched.targetLabel.trim().isEmpty
            ? '外部播放器'
            : launched.targetLabel.trim();
        setState(() {
          _busyEpisode = null;
          _lastLaunchedEpisode = index;
          _status = '已唤起 $playerName：$episodeLabel';
        });
      } else {
        final reason = launched.error.trim().isEmpty
            ? '系统未能打开播放器'
            : launched.error.trim();
        setState(() {
          _busyEpisode = null;
          _status = null;
          _error = '唤起失败：$reason';
        });
      }
    } on VideoSourceTimeoutException {
      if (!mounted) return;
      setState(() {
        _busyEpisode = null;
        _status = null;
        _error = '视频解析超时，请重试或换一个播放源';
      });
    } on VideoSourceCancelledException {
      if (!mounted) return;
      setState(() {
        _busyEpisode = null;
        _status = null;
        _error = null;
      });
    } catch (e) {
      KazumiLogger().w(
        'ExternalEpisodeSheet: failed to resolve episode',
        error: e,
      );
      if (!mounted) return;
      setState(() {
        _busyEpisode = null;
        _status = null;
        _error = '视频解析失败，请重试或换一个播放源（$e）';
      });
    }
  }

  String get _playerLabel {
    if (!_prefsLoaded) return '读取外播设置…';
    if (_prefs.targetPackage.isNotEmpty) {
      return _prefs.targetLabel.trim().isEmpty
          ? _prefs.targetPackage
          : _prefs.targetLabel.trim();
    }
    if (_prefs.userPicked) return '每次选择播放器';
    return 'PICO 系统播放器（默认）';
  }

  Future<void> _pickPlayer() async {
    if (_busyEpisode != null || !_prefsLoaded) return;
    const autoValue = '__auto__';
    const chooserValue = '__chooser__';
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        Widget option({
          required String value,
          required IconData icon,
          required String title,
          required String subtitle,
          required bool isSelected,
        }) {
          return SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop(value),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: Row(
              children: [
                Icon(icon, color: theme.colorScheme.primary),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isSelected) ...[
                  const SizedBox(width: 12),
                  Icon(
                    Icons.check_circle_rounded,
                    color: theme.colorScheme.primary,
                  ),
                ],
              ],
            ),
          );
        }

        final autoSelected = _prefs.targetPackage.isEmpty && !_prefs.userPicked;
        final chooserSelected =
            _prefs.targetPackage.isEmpty && _prefs.userPicked;
        return SimpleDialog(
          title: const Text('外播播放器'),
          children: [
            option(
              value: autoValue,
              icon: Icons.auto_awesome_rounded,
              title: 'PICO 系统播放器（默认）',
              subtitle: '直接调用 PICO 自带的视频播放器',
              isSelected: autoSelected,
            ),
            option(
              value: chooserValue,
              icon: Icons.apps_rounded,
              title: '每次选择播放器',
              subtitle: '交给系统弹出播放器选择器',
              isSelected: chooserSelected,
            ),
            for (final player in _players)
              if (player.packageName != 'com.picoxr.videoplayer')
                option(
                  value: player.packageName,
                  icon: Icons.play_circle_outline_rounded,
                  title: player.label.trim().isEmpty
                      ? player.packageName
                      : player.label.trim(),
                  subtitle: player.packageName,
                  isSelected:
                      _prefs.targetPackage.isNotEmpty &&
                      _prefs.targetPackage == player.packageName,
                ),
          ],
        );
      },
    );
    if (selected == null || !mounted) return;

    late final ExtPlayerPrefs updated;
    if (selected == autoValue) {
      updated = const ExtPlayerPrefs(autoLaunch: true);
    } else if (selected == chooserValue) {
      updated = const ExtPlayerPrefs(autoLaunch: true, userPicked: true);
    } else {
      final label = _players
          .where((player) => player.packageName == selected)
          .map((player) => player.label)
          .firstWhere((_) => true, orElse: () => selected);
      updated = ExtPlayerPrefs(
        autoLaunch: true,
        targetPackage: selected,
        targetLabel: label,
        userPicked: true,
      );
    }
    try {
      await ExtExternalPlayer.savePrefs(updated);
      if (!mounted) return;
      setState(() {
        _prefs = updated;
        _error = null;
      });
    } catch (e) {
      KazumiLogger().w(
        'ExternalEpisodeSheet: failed to save player prefs',
        error: e,
      );
      if (!mounted) return;
      setState(() => _error = '保存外播播放器设置失败，请重试');
    }
  }

  Widget _buildHeader(ThemeData theme) {
    final scheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            Icons.open_in_new_rounded,
            color: scheme.onPrimaryContainer,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '选集并外部播放',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${widget.plugin.name} · $_resultName',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '点击下方任意集数，解析完成后直接调用外部播放器。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: OutlinedButton.icon(
            onPressed: (_prefsLoaded && _busyEpisode == null)
                ? _pickPlayer
                : null,
            icon: const Icon(Icons.cast_connected_rounded, size: 18),
            label: Text(
              _playerLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          tooltip: '收起',
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }

  Widget _buildRoadPicker(ThemeData theme) {
    final scheme = theme.colorScheme;
    if (widget.roads.length <= 1) {
      return Row(
        children: [
          Icon(Icons.layers_outlined, size: 18, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '播放线路：${_roadLabel(0)} · ${_episodeCount(widget.roads.first)} 集',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(Icons.layers_outlined, size: 18, color: scheme.primary),
        const SizedBox(width: 8),
        Text(
          '播放线路',
          style: theme.textTheme.titleSmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < widget.roads.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      selected: i == _roadIndex,
                      onSelected: _busyEpisode == null
                          ? (_) => _selectRoad(i)
                          : null,
                      label: Text(
                        '${_roadLabel(i)} · ${_episodeCount(widget.roads[i])} 集',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBanner(ThemeData theme) {
    final scheme = theme.colorScheme;
    final error = _error;
    if (error != null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 20,
              color: scheme.onErrorContainer,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                error,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
          ],
        ),
      );
    }
    final status = _status;
    if (status == null) return const SizedBox.shrink();
    final busy = _busyEpisode != null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: busy ? scheme.surfaceContainerHighest : scheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          if (busy)
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            )
          else
            Icon(
              Icons.check_circle_rounded,
              size: 20,
              color: scheme.onPrimaryContainer,
            ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              status,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: busy
                    ? scheme.onSurfaceVariant
                    : scheme.onPrimaryContainer,
              ),
            ),
          ),
          if (busy)
            TextButton(
              onPressed: () {
                _resolver.cancel();
              },
              child: const Text('取消解析'),
            ),
        ],
      ),
    );
  }

  Widget _buildEpisodeTile(ThemeData theme, Road road, int index) {
    final scheme = theme.colorScheme;
    final busy = _busyEpisode == index;
    final locked = _busyEpisode != null && !busy;
    final launched =
        _lastLaunchedEpisode == index && _busyEpisode == null && _error == null;
    final label = _episodeLabel(road, index);
    final background = busy
        ? scheme.primaryContainer
        : launched
        ? scheme.secondaryContainer
        : scheme.surfaceContainerHighest;
    final foreground = busy
        ? scheme.onPrimaryContainer
        : launched
        ? scheme.onSecondaryContainer
        : scheme.onSurface;

    return Opacity(
      opacity: locked ? 0.5 : 1,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: locked || busy ? null : () => _launchEpisode(index),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                if (busy)
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: foreground,
                    ),
                  )
                else if (launched)
                  Icon(
                    Icons.check_circle_rounded,
                    size: 19,
                    color: scheme.primary,
                  )
                else
                  Icon(
                    Icons.play_circle_outline_rounded,
                    size: 19,
                    color: scheme.primary,
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    busy ? '$label · 解析中…' : label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final road = widget.roads[_roadIndex];
    final count = _episodeCount(road);
    final hasBanner = _error != null || _status != null;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.86,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 16, 0),
            child: _buildHeader(theme),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: _buildRoadPicker(theme),
          ),
          if (hasBanner)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
              child: _buildBanner(theme),
            ),
          Flexible(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 22),
              child: count == 0
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Text(
                          '这个播放线路没有可播放的集数，请换一个线路或播放源',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : GridView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.only(bottom: 4),
                      itemCount: count,
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 240,
                            mainAxisExtent: 54,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                          ),
                      itemBuilder: (context, index) =>
                          _buildEpisodeTile(theme, road, index),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
