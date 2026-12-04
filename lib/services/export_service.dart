import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import '../models/fx.dart';
import '../models/item.dart';
import 'export_settings.dart';
import 'overlay_renderer.dart';

/// 1080p export with FFmpeg.
/// Pass 1: every main-track clip -> normalised segment (all per-clip effects).
/// Pass 2: concat (stream copy).
/// Pass 3 (only if overlays / text / stickers / audio exist): composite.
class ExportService {
  bool cancelled = false;
  String lastLog = '';
  bool _x264 = true;
  bool _interp = true; // real motion interpolation when raising FPS
  int _fps = 30, _crf = 20;
  int outBytes = 0;
  String notes = '';

  static String _s(int ms) => (ms / 1000).toStringAsFixed(3);
  static String _n(double v) => v.toStringAsFixed(4);

  void cancel() {
    cancelled = true;
    FFmpegKit.cancel();
  }

  List<String> _venc() => _x264
      ? ['-c:v', 'libx264', '-preset', 'veryfast', '-crf', '$_crf', '-pix_fmt', 'yuv420p']
      : ['-c:v', 'mpeg4', '-q:v', '3', '-pix_fmt', 'yuv420p'];

  Future<bool> _exec(List<String> args, void Function(int ms)? onTime) async {
    final c = Completer<bool>();
    await FFmpegKit.executeWithArgumentsAsync(args, (session) async {
      final rc = await session.getReturnCode();
      final ok = ReturnCode.isSuccess(rc);
      if (!ok) {
        try {
          lastLog = (await session.getAllLogsAsString()) ?? '';
        } catch (_) {}
      }
      if (!c.isCompleted) c.complete(ok);
    }, null, (stats) {
      if (onTime != null) onTime(stats.getTime().toInt());
    });
    return c.future;
  }

  /// runs the command built by [build]; if it fails with libx264, retry with mpeg4.
  Future<bool> _run(List<String> Function() build, void Function(int ms)? onTime) async {
    var ok = await _exec(build(), onTime);
    if (!ok && !cancelled && _interp && lastLog.contains('minterpolate')) {
      _interp = false; // filter missing in this FFmpeg build -> plain fps
      notes = 'Motion interpolation is not available on this device; frames were duplicated.';
      ok = await _exec(build(), onTime);
    }
    if (!ok && !cancelled && _x264) {
      _x264 = false;
      ok = await _exec(build(), onTime);
    }
    return ok;
  }

  Future<bool> _hasAudio(String path) async {
    try {
      final s = await FFprobeKit.getMediaInformation(path);
      final info = await s.getMediaInformation();
      if (info == null) return false;
      final streams = await info.getStreams();
      return streams.any((e) => e.getType() == 'audio');
    } catch (_) {
      return false;
    }
  }

  Future<double> _srcFps(String path) async {
    try {
      final s = await FFprobeKit.getMediaInformation(path);
      final info = await s.getMediaInformation();
      final streams = (await info?.getStreams()) ?? [];
      for (final e in streams) {
        if (e.getType() == 'video') {
          final r = (e.getAverageFrameRate() ?? '0/1').split('/');
          final n = double.tryParse(r[0]) ?? 0;
          final d = r.length > 1 ? (double.tryParse(r[1]) ?? 1) : 1;
          return d == 0 ? 0 : n / d;
        }
      }
    } catch (_) {}
    return 0;
  }

  // ---- filter chains ------------------------------------------------------
  List<String> _geom(Item it) {
    final g = <String>[];
    if (it.cropL + it.cropT + it.cropR + it.cropB > 0) {
      g.add('crop=iw*${_n(1 - it.cropL - it.cropR)}:ih*${_n(1 - it.cropT - it.cropB)}'
          ':iw*${_n(it.cropL)}:ih*${_n(it.cropT)}');
    }
    switch (it.rot % 4) {
      case 1:
        g.add('transpose=1');
        break;
      case 2:
        g.add('hflip,vflip');
        break;
      case 3:
        g.add('transpose=2');
        break;
    }
    if (it.flipH) g.add('hflip');
    if (it.flipV) g.add('vflip');
    return g;
  }

  List<String> _color(Item it) {
    final e = eqFilter(it), m = mixFilter(it);
    return [if (e != null) e, if (m != null) m];
  }

  String _mainVf(Item it, int W, int H, {bool interp = false}) {
    final dur = it.durMs / 1000.0;
    final f = <String>[if (!interp) 'fps=$_fps', ..._geom(it), ..._color(it), if (it.effect == 'negative') 'negate'];
    f.add('scale=$W:$H:flags=lanczos:force_original_aspect_ratio=${it.fill ? 'increase' : 'decrease'}:force_divisible_by=2');
    if (it.scale != 1) {
      f.add("scale='trunc(iw*${_n(it.scale)}/2)*2':'trunc(ih*${_n(it.scale)}/2)*2'");
    }
    f.add("crop='min(iw,$W)':'min(ih,$H)'");
    f.add('pad=$W:$H:(ow-iw)/2:(oh-ih)/2:black');
    f.add('setsar=1');
    if (interp) {
      // real in-between frames (not duplicates) so 60/90/120 FPS looks smoother
      f.add('minterpolate=fps=$_fps:mi_mode=mci:mc_mode=aobmc:me_mode=bidir:vsbmc=1');
    }
    // effects
    switch (it.effect) {
      case 'blur':
        f.add('boxblur=${(W / 40).round()}:2');
        break;
      case 'vignette':
        f.add('vignette=PI/4');
        break;
      case 'zoompunch':
        f.add("scale=w='trunc($W*(1+0.1*(0.5+0.5*sin(t*8)))/2)*2':h='trunc($H*(1+0.1*(0.5+0.5*sin(t*8)))/2)*2':eval=frame");
        f.add('crop=$W:$H');
        f.add('setsar=1');
        break;
      case 'flash':
        f.add("eq=brightness='0.6*pow(max(0,sin(t*6)),8)':eval=frame");
        break;
      case 'shake':
        f.add("crop=w=iw*0.92:h=ih*0.92:x='iw*0.04+iw*0.03*sin(t*18)':y='ih*0.04+ih*0.03*cos(t*23)'");
        f.add('scale=$W:$H');
        f.add('setsar=1');
        break;
    }
    // mask (outside = black)
    switch (it.mask) {
      case 'circle':
        const c = 'lte(hypot(X-W/2,Y-H/2),min(W,H)/2)';
        f.add('format=yuv420p');
        f.add("geq=lum='if($c,lum(X,Y),16)':cb='if($c,cb(X,Y),128)':cr='if($c,cr(X,Y),128)'");
        break;
      case 'rect':
        f.add('drawbox=x=0:y=0:w=iw:h=ih*0.12:color=black:t=fill');
        f.add('drawbox=x=0:y=ih*0.88:w=iw:h=ih*0.12:color=black:t=fill');
        f.add('drawbox=x=0:y=0:w=iw*0.12:h=ih:color=black:t=fill');
        f.add('drawbox=x=iw*0.88:y=0:w=iw*0.12:h=ih:color=black:t=fill');
        break;
      case 'cinema':
        f.add('drawbox=x=0:y=0:w=iw:h=ih*0.125:color=black:t=fill');
        f.add('drawbox=x=0:y=ih*0.875:w=iw:h=ih*0.125:color=black:t=fill');
        break;
      case 'tall':
        f.add('drawbox=x=0:y=0:w=iw*0.18:h=ih:color=black:t=fill');
        f.add('drawbox=x=iw*0.82:y=0:w=iw*0.18:h=ih:color=black:t=fill');
        break;
    }
    // animations
    final zin = it.animIn == 'zoom', zout = it.animOut == 'zoom';
    if (zin || zout) {
      final terms = <String>[];
      if (zin) terms.add('max(0,1-t/0.5)');
      if (zout) terms.add('max(0,(t-${_n(dur - 0.5)})/0.5)');
      final z = '(1+0.3*(${terms.join('+')}))';
      f.add("scale=w='trunc($W*$z/2)*2':h='trunc($H*$z/2)*2':eval=frame");
      f.add('crop=$W:$H');
      f.add('setsar=1');
    }
    if (dur > 1.1) {
      if (it.animIn == 'fade') f.add('fade=t=in:st=0:d=0.5');
      if (it.animOut == 'fade') f.add('fade=t=out:st=${_n(dur - 0.5)}:d=0.5');
    }
    f.add('format=yuv420p');
    return f.join(',');
  }

  // ---- main entry ---------------------------------------------------------
  /// Returns an error message, or null on success.
  Future<String?> run(Project p, void Function(double) onProgress,
      void Function(String) onStage) async {
    cancelled = false;
    await ExportSettings.load();
    _fps = ExportSettings.fps;
    _crf = ExportSettings.short >= 1440 ? 18 : 20;
    final size = p.canvas(short: ExportSettings.short);
    final W = size.width.toInt(), H = size.height.toInt();
    final mains = p.main.where((e) => e.durMs > 0).toList();
    if (mains.isEmpty) return 'The timeline is empty';
    final total = p.totalMs;
    final extras = p.items
        .where((e) => !e.isMain && e.durMs > 0 && p.startOf(e) < total)
        .toList();
    final tmpBase = await getTemporaryDirectory();
    final ts = DateTime.now().millisecondsSinceEpoch;
    final dir = Directory('${tmpBase.path}/mapli_export_$ts')
      ..createSync(recursive: true);
    final segW = extras.isEmpty ? 0.92 : 0.6;
    try {
      // ---- pass 1: segments
      final segs = <String>[];
      var done = 0;
      for (var i = 0; i < mains.length; i++) {
        if (cancelled) return 'Cancelled';
        onStage('Rendering clip ${i + 1}/${mains.length}');
        final it = mains[i];
        final out = '${dir.path}/seg_$i.mp4';
        final dur = _s(it.durMs);
        final isVid = it.kind == Kind.video;
        final hasAud = isVid && it.volume > 0 && await _hasAudio(it.path);
        final srcFps = isVid ? await _srcFps(it.path) : 0.0;
        final wantInterp = isVid && srcFps > 0 && srcFps < _fps - 0.5;
        final base = done;
        final ok = await _run(() {
          final vf = _mainVf(it, W, H, interp: wantInterp && _interp);
          final a = <String>['-y'];
          if (isVid) {
            a.addAll(['-ss', _s(it.inMs), '-t', dur, '-i', it.path]);
          } else {
            a.addAll(['-loop', '1', '-framerate', '$_fps', '-t', dur, '-i', it.path]);
          }
          if (!hasAud) {
            a.addAll(['-f', 'lavfi', '-t', dur, '-i', 'anullsrc=r=44100:cl=stereo']);
          }
          a.addAll(['-vf', vf, '-map', '0:v:0', '-map', hasAud ? '0:a:0' : '1:a:0']);
          if (hasAud) {
            a.addAll(['-af', 'volume=${_n(it.volume)},aresample=44100']);
          }
          a.addAll(['-t', dur, '-r', '$_fps', ..._venc(), '-c:a', 'aac', '-b:a', '160k',
            '-ar', '44100', '-ac', '2', out]);
          return a;
        }, (ms) => onProgress(segW * math.min(1.0, (base + ms) / total)));
        if (!ok) return cancelled ? 'Cancelled' : 'Clip ${i + 1} failed.\n${_tail()}';
        done += it.durMs;
        onProgress(segW * done / total);
        segs.add(out);
      }
      // ---- pass 2: concat
      onStage('Joining clips');
      final list = File('${dir.path}/list.txt')
        ..writeAsStringSync(segs.map((e) => "file '$e'").join('\n'));
      final joined = '${dir.path}/joined.mp4';
      var ok = await _exec(
          ['-y', '-f', 'concat', '-safe', '0', '-i', list.path, '-c', 'copy', joined],
          null);
      if (!ok) return cancelled ? 'Cancelled' : 'Join failed.\n${_tail()}';
      var finalPath = joined;

      // ---- pass 3: overlays / text / stickers / audio
      if (extras.isNotEmpty) {
        onStage('Adding overlays and audio');
        finalPath = '${dir.path}/final.mp4';
        final inputs = <String>[];
        final fc = <String>[];
        var cur = '0:v';
        final audLabels = <String>[];
        var k = 0;
        for (final it in extras) {
          final s = p.startOf(it);
          final dur = math.min(it.durMs, total - s);
          if (dur < 100) continue;
          final idx = 1 + k;
          final durS = _s(dur);
          final startS = _s(s);
          if (it.kind == Kind.audio) {
            inputs.addAll(['-ss', _s(it.inMs), '-t', durS, '-i', it.path]);
            fc.add('[$idx:a]volume=${_n(it.volume)},aresample=44100,'
                'aformat=channel_layouts=stereo,adelay=$s|$s[a$k]');
            audLabels.add('[a$k]');
            k++;
            continue;
          }
          final chain = <String>[];
          if (it.kind == Kind.text || it.kind == Kind.sticker) {
            final png = await OverlayRenderer.renderPng(
                it, W.toDouble(), '${dir.path}/ov_$k.png');
            inputs.addAll(['-loop', '1', '-framerate', '$_fps', '-t', durS, '-i', png.path]);
          } else {
            if (it.kind == Kind.video) {
              inputs.addAll(['-ss', _s(it.inMs), '-t', durS, '-i', it.path]);
            } else {
              inputs.addAll(['-loop', '1', '-framerate', '$_fps', '-t', durS, '-i', it.path]);
            }
            chain.addAll(['fps=$_fps', ..._geom(it), ..._color(it)]);
            chain.add('scale=trunc(${_n(it.oscale)}*$W/2)*2:-2');
            if (it.keyBlack) chain.add('colorkey=0x000000:0.28:0.22');
          }
          chain.add('format=rgba');
          if (it.opacity < 1) chain.add('colorchannelmixer=aa=${_n(it.opacity)}');
          final d = dur / 1000.0;
          if (d > 0.9) {
            if (it.animIn == 'fade') chain.add('fade=t=in:st=0:d=0.4:alpha=1');
            if (it.animOut == 'fade') chain.add('fade=t=out:st=${_n(d - 0.4)}:d=0.4:alpha=1');
          }
          chain.add('setpts=PTS-STARTPTS+$startS/TB');
          fc.add('[$idx:v]${chain.join(',')}[ov$k]');
          final px = (it.ox * W).toStringAsFixed(1), py = (it.oy * H).toStringAsFixed(1);
          final endS = _s(s + dur);
          fc.add("[$cur][ov$k]overlay=x='$px-w/2':y='$py-h/2':"
              "enable='between(t,$startS,$endS)':eof_action=pass[v$k]");
          cur = 'v$k';
          k++;
        }
        fc.add('[$cur]format=yuv420p[vout]');
        String aMap = '0:a';
        if (audLabels.isNotEmpty) {
          fc.add('[0:a]${audLabels.join()}amix=inputs=${audLabels.length + 1}'
              ':duration=first:normalize=0[aout]');
          aMap = '[aout]';
        }
        ok = await _run(() => [
              '-y', '-i', joined, ...inputs,
              '-filter_complex', fc.join(';'),
              '-map', '[vout]', '-map', aMap,
              '-t', _s(total), ..._venc(),
              '-c:a', 'aac', '-b:a', '192k', '-movflags', '+faststart', finalPath,
            ], (ms) => onProgress(segW + (1 - segW - .05) * math.min(1.0, ms / total)));
        if (!ok) return cancelled ? 'Cancelled' : 'Composite failed.\n${_tail()}';
      }

      try {
        outBytes = File(finalPath).lengthSync();
      } catch (_) {}
      // ---- save to gallery
      onStage('Saving to gallery');
      await PhotoManager.editor.saveVideo(File(finalPath),
          title: 'Mapli_$ts.mp4', relativePath: 'Movies/Mapli');
      onProgress(1);
      return null;
    } catch (e) {
      return 'Export error: $e';
    } finally {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  String _tail() {
    final l = lastLog.trim().split('\n');
    return l.sublist(math.max(0, l.length - 6)).join('\n');
  }
}
