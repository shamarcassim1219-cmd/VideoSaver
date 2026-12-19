import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'christmas.dart';
import 'config.dart';
import 'theme.dart';

/// The round Zanebot logo. When the admin picked a logo in the admin app it shows that picture,
/// otherwise the default chat icon. The version number is asked once per app start (a new logo shows after a restart).
class BrandLogo extends StatefulWidget {
  final double size;
  const BrandLogo({super.key, this.size = 52});

  static int _v = 0;
  static Future<void>? _loading;
  static Future<void> _load() => _loading ??= () async {
        try {
          final r = await http.get(Uri.parse('${Config.botServer}/api/logo/info')).timeout(const Duration(seconds: 10));
          final j = jsonDecode(r.body) as Map<String, dynamic>;
          _v = j['has'] == true ? ((j['v'] as num?) ?? 1).toInt() : 0;
        } catch (_) {
          _loading = null; // try again next time
        }
      }();

  @override
  State<BrandLogo> createState() => _BrandLogoState();
}

class _BrandLogoState extends State<BrandLogo> {
  @override
  void initState() {
    super.initState();
    BrandLogo._load().then((_) {
      if (mounted) setState(() {});
    });
  }

  Widget _fallback() => Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(color: VC.logo, shape: BoxShape.circle),
        child: Icon(Icons.chat_rounded, color: Colors.white, size: widget.size * 0.48),
      );

  @override
  Widget build(BuildContext context) {
    final logo = _logo();
    if (!isChristmasTime) return logo;
    // Santa hat on the top-left of the circle (December only)
    return Stack(clipBehavior: Clip.none, children: [
      logo,
      Positioned(
        left: -widget.size * 0.06,
        top: -widget.size * 0.34,
        child: IgnorePointer(child: Transform.rotate(angle: -0.32, child: SantaHat(width: widget.size * 0.72))),
      ),
    ]);
  }

  Widget _logo() {
    if (BrandLogo._v == 0) return _fallback();
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: ClipOval(
        child: Image.network(
          '${Config.botServer}/api/logo?v=${BrandLogo._v}',
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _fallback(),
        ),
      ),
    );
  }
}
