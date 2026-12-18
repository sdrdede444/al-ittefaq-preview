import "dart:async";

import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";

/// Company image gallery (last in navigation): folders/blocks such as
/// Guests (مہمان) or Company Record, each holding images with title,
/// note and date. View/add/edit/delete follow the gallery ticks.
class GalleryScreen extends StatefulWidget {
  const GalleryScreen({super.key});
  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  late Future<({List<Json> folders, List<Json> images})> _future = _load();

  Future<({List<Json> folders, List<Json> images})> _load() async {
    final folders = await Api.instance.list("galleryfolders");
    final images = await Api.instance.list("gallery");
    return (folders: folders, images: images);
  }

  void _reload() => setState(() => _future = _load());

  Future<void> _newFolder() async {
    final s = AppScope.of(context).s;
    final name = TextEditingController();
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(s.t("newFolder")),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: name,
              decoration: InputDecoration(labelText: s.t("folderName"))),
          TextField(
              controller: note,
              decoration: InputDecoration(labelText: s.t("note"))),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(s.t("cancel"))),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(s.t("save"))),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty || !mounted) return;
    try {
      await Api.instance.create("galleryfolders",
          {"name": name.text.trim(), "note": note.text.trim()});
      if (mounted) {
        showSnack(context, s.t("saved"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Future<void> _deleteFolder(Json folder) async {
    final s = AppScope.of(context).s;
    if (!await confirmDialog(context, s.t("confirmDelete")) || !mounted) {
      return;
    }
    try {
      await Api.instance.remove("galleryfolders", "${folder["id"]}");
      if (mounted) _reload();
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user!;
    return FutureBuilder<({List<Json> folders, List<Json> images})>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Padding(
              padding: const EdgeInsets.all(16),
              child: ErrorRetry(error: snap.error!, onRetry: _reload));
        }
        final folders = snap.data!.folders;
        final images = snap.data!.images;
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Expanded(
                  child: Text(s.t("galleryFolders"), style: urduHeading(21))),
              if (user.can("gallery", "add"))
                NewEntryButton(
                    onPressed: _newFolder, label: s.t("newFolder")),
            ]),
            const SizedBox(height: 12),
            if (folders.isEmpty) const EmptyState(),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate:
                  SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: MediaQuery.of(context).size.width > 1100
                    ? 5
                    : (MediaQuery.of(context).size.width > 700 ? 3 : 2),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.95,
              ),
              itemCount: folders.length,
              itemBuilder: (context, i) {
                final folder = folders[i];
                final mine = images
                    .where((g) => "${g["folderId"]}" == "${folder["id"]}")
                    .toList();
                return Card(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () async {
                      await Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => _FolderPage(folder: folder)));
                      if (mounted) _reload();
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (mine.isNotEmpty)
                              dataUriImage(strOf(mine.first, ["image"]),
                                  height: 84)
                            else
                              const Icon(Icons.photo_library_outlined,
                                  size: 44, color: AppColors.green),
                            const SizedBox(height: 8),
                            Text(strOf(folder, ["name"]),
                                style: const TextStyle(
                                    fontSize: 18, fontWeight: FontWeight.w800),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                            Text("${mine.length} ${s.t("images")}",
                                style:
                                    const TextStyle(color: AppColors.muted)),
                            if (user.can("gallery", "delete"))
                              Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: IconButton(
                                  icon: const Icon(Icons.delete_outline,
                                      color: AppColors.red),
                                  onPressed: () => _deleteFolder(folder),
                                ),
                              ),
                          ]),
                    ),
                  ),
                );
              },
            ),
          ]),
        );
      },
    );
  }
}

class _FolderPage extends StatefulWidget {
  const _FolderPage({required this.folder});
  final Json folder;
  @override
  State<_FolderPage> createState() => _FolderPageState();
}

class _FolderPageState extends State<_FolderPage> {
  late Future<List<Json>> _future = _load();

  Future<List<Json>> _load() async {
    final all = await Api.instance.list("gallery");
    return all
        .where((g) => "${g["folderId"]}" == "${widget.folder["id"]}")
        .toList()
      ..sort((a, b) =>
          strOf(b, ["date"]).compareTo(strOf(a, ["date"])));
  }

  void _reload() => setState(() => _future = _load());

  Future<void> _addImage() async {
    final s = AppScope.of(context).s;
    final uri = await pickImageDataUri(context);
    if (uri == null || !mounted) return;
    final title = TextEditingController();
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(s.t("addImage")),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            dataUriImage(uri, height: 140),
            TextField(
                controller: title,
                decoration: InputDecoration(labelText: s.t("imageTitle"))),
            TextField(
                controller: note,
                decoration: InputDecoration(labelText: s.t("note"))),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(s.t("cancel"))),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(s.t("save"))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await Api.instance.create("gallery", {
        "folderId": widget.folder["id"],
        "title": title.text.trim(),
        "note": note.text.trim(),
        "date": todayIso(),
        "image": uri,
      });
      if (mounted) {
        showSnack(context, s.t("saved"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  void _viewImage(Json img) {
    final s = AppScope.of(context).s;
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(strOf(img, ["title"], s.t("gallery"))),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            dataUriImage(strOf(img, ["image"]), height: 320),
            const SizedBox(height: 10),
            if (strOf(img, ["note"]).isNotEmpty) Text(strOf(img, ["note"])),
            Text(
                "${strOf(img, ["date"])}  •  ${s.t("createdBy")}: ${strOf(img, ["createdBy"])}",
                style: const TextStyle(color: AppColors.muted)),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: Text(s.t("close"))),
        ],
      ),
    );
  }

  Future<void> _deleteImage(Json img) async {
    final s = AppScope.of(context).s;
    if (!await confirmDialog(context, s.t("confirmDelete")) || !mounted) {
      return;
    }
    try {
      await Api.instance.remove("gallery", "${img["id"]}");
      if (mounted) _reload();
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user!;
    return Scaffold(
      appBar: AppBar(title: Text(strOf(widget.folder, ["name"]))),
      body: FutureBuilder<List<Json>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Padding(
                padding: const EdgeInsets.all(16),
                child: ErrorRetry(error: snap.error!, onRetry: _reload));
          }
          final images = snap.data ?? const <Json>[];
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              if (images.isNotEmpty) ...[
                _GlassSlideshow(images: images, onTap: _viewImage),
                const SizedBox(height: 16),
              ],
              if (user.can("gallery", "add"))
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: NewEntryButton(
                      onPressed: _addImage, label: s.t("addImage")),
                ),
              const SizedBox(height: 12),
              if (images.isEmpty) EmptyState(message: s.t("noImages")),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate:
                    SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: MediaQuery.of(context).size.width > 1100 ? 5 : (MediaQuery.of(context).size.width > 700 ? 3 : 2),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.82,
                ),
                itemCount: images.length,
                itemBuilder: (context, i) {
                  final img = images[i];
                  return Card(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: () => _viewImage(img),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              dataUriImage(strOf(img, ["image"]), height: 110),
                              const SizedBox(height: 6),
                              Text(strOf(img, ["title"]),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                              Text(strOf(img, ["date"]),
                                  style: const TextStyle(
                                      color: AppColors.muted, fontSize: 12)),
                              if (user.can("gallery", "delete"))
                                Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: IconButton(
                                    icon: const Icon(Icons.delete_outline,
                                        color: AppColors.red, size: 20),
                                    onPressed: () => _deleteImage(img),
                                  ),
                                ),
                            ]),
                      ),
                    ),
                  );
                },
              ),
            ]),
          );
        },
      ),
    );
  }
}


/// Beautiful auto slideshow: pictures in a 3D glass frame with a gold
/// edge, glass shine and a caption bar. Slides tilt in 3D while moving.
class _GlassSlideshow extends StatefulWidget {
  const _GlassSlideshow({required this.images, required this.onTap});
  final List<Json> images;
  final void Function(Json) onTap;
  @override
  State<_GlassSlideshow> createState() => _GlassSlideshowState();
}

class _GlassSlideshowState extends State<_GlassSlideshow> {
  final _controller = PageController(viewportFraction: 0.88);
  Timer? _timer;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _timer?.cancel();
    if (widget.images.length < 2) return;
    _timer = Timer.periodic(const Duration(milliseconds: 3500), (_) {
      if (!mounted || !_controller.hasClients) return;
      final next = (_page + 1) % widget.images.length;
      _controller.animateToPage(next,
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeInOutCubic);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SizedBox(
        height: 250,
        child: PageView.builder(
          controller: _controller,
          itemCount: widget.images.length,
          onPageChanged: (i) => setState(() => _page = i),
          itemBuilder: (context, i) {
            final img = widget.images[i];
            return AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                double delta = 0;
                if (_controller.hasClients &&
                    _controller.position.haveDimensions) {
                  delta = (_controller.page ?? _page.toDouble()) - i;
                }
                final tilt = (delta.clamp(-1.0, 1.0)) * 0.45;
                final scale = 1 - (delta.abs().clamp(0.0, 1.0) * 0.08);
                return Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0012)
                    ..rotateY(tilt)
                    ..scaleByDouble(scale, scale, 1, 1),
                  child: child,
                );
              },
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: GestureDetector(
                  onTap: () => widget.onTap(img),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(28),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFFFFF6DE),
                          AppColors.gold,
                          Color(0xFF8A6A2F),
                          Color(0xFFFFEFC4),
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.deep.withValues(alpha: 0.35),
                          blurRadius: 22,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.all(3),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(25),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Colors.white.withValues(alpha: 0.85),
                            Colors.white.withValues(alpha: 0.25),
                            AppColors.mint.withValues(alpha: 0.55),
                          ],
                        ),
                      ),
                      padding: const EdgeInsets.all(7),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(19),
                        child: Stack(fit: StackFit.expand, children: [
                          dataUriImage(strOf(img, ["image"]), height: 230),
                          // Glass shine across the picture.
                          IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Colors.white.withValues(alpha: 0.38),
                                    Colors.white.withValues(alpha: 0.0),
                                    Colors.white.withValues(alpha: 0.0),
                                    Colors.white.withValues(alpha: 0.14),
                                  ],
                                  stops: const [0, 0.35, 0.7, 1],
                                ),
                              ),
                            ),
                          ),
                          // Caption glass bar.
                          PositionedDirectional(
                            start: 10,
                            end: 10,
                            bottom: 10,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 8),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                color: AppColors.deep.withValues(alpha: 0.55),
                                border: Border.all(
                                    color:
                                        Colors.white.withValues(alpha: 0.35)),
                              ),
                              child: Row(children: [
                                const Icon(Icons.photo_library_outlined,
                                    color: AppColors.gold, size: 18),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    strOf(img, ["title"]).isEmpty
                                        ? strOf(img, ["date"])
                                        : strOf(img, ["title"]),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800),
                                  ),
                                ),
                                Text("${i + 1}/${widget.images.length}",
                                    style: const TextStyle(
                                        color: Colors.white70, fontSize: 12)),
                              ]),
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 8),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < widget.images.length; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 350),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == _page ? 22 : 8,
              height: 8,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                color: i == _page ? AppColors.gold : AppColors.mint2,
              ),
            ),
        ],
      ),
    ]);
  }
}
