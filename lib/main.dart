import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const ShootApp());
}

class ShootApp extends StatelessWidget {
  const ShootApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Shoot the Box',
        theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
        builder: (c, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: const GamePage(),
      );
}

enum Phase { menu, playing, paused, over }

class Weapon {
  final String name;
  final double rate, speed, spread, blast, duration, len, thick;
  final int dmg, pellets;
  final bool pierce;
  final Color color;
  const Weapon(
    this.name, {
    required this.rate,
    required this.speed,
    required this.color,
    required this.len,
    required this.thick,
    this.spread = 0.02,
    this.blast = 0,
    this.duration = 0,
    this.dmg = 1,
    this.pellets = 1,
    this.pierce = false,
  });
}

const pistol = Weapon('مسدس',
    rate: 3.2, speed: 900, color: Color(0xFFB0BEC5), len: 40, thick: 12);
const powerWeapons = <Weapon>[
  Weapon('رشاش',
      rate: 14,
      speed: 950,
      spread: 0.07,
      duration: 10,
      color: Color(0xFFFFB300),
      len: 56,
      thick: 14),
  Weapon('بازوكا',
      rate: 1.2,
      speed: 620,
      dmg: 4,
      blast: 85,
      duration: 12,
      color: Color(0xFF66BB6A),
      len: 70,
      thick: 18),
  Weapon('قناص',
      rate: 1.4,
      speed: 1800,
      dmg: 5,
      pierce: true,
      duration: 10,
      color: Color(0xFF42A5F5),
      len: 80,
      thick: 10),
  Weapon('شوتغن',
      rate: 2,
      speed: 800,
      spread: 0.3,
      pellets: 6,
      duration: 10,
      color: Color(0xFFEF5350),
      len: 54,
      thick: 15),
];

class Box {
  double x, y, vx, vy, s, rot = 0, rv;
  int hp;
  final int maxHp;
  final bool power;
  Box(this.x, this.y, this.vx, this.vy, this.s, this.hp, this.power, this.rv)
      : maxHp = hp;
}

class Bullet {
  double x, y, vx, vy, blast, life = 2.5;
  int dmg;
  bool pierce;
  final Set<Box> hit = {};
  Bullet(this.x, this.y, this.vx, this.vy, this.dmg, this.pierce, this.blast);
}

class Particle {
  double x, y, vx, vy, life, max, size;
  Color c;
  Particle(this.x, this.y, this.vx, this.vy, this.life, this.size, this.c)
      : max = life;
}

class FloatText {
  double x, y, life = 1.0;
  String t;
  Color c;
  FloatText(this.x, this.y, this.t, this.c);
}

class Game extends ChangeNotifier {
  final rng = Random();
  final phase = ValueNotifier<Phase>(Phase.menu);
  Size size = const Size(800, 360);
  double get u => size.height / 360;
  Offset get gun => Offset(size.width * 0.1, size.height * 0.5);
  Offset get muzzle =>
      gun + Offset(cos(angle), sin(angle)) * (weapon.len * u);

  final boxes = <Box>[];
  final bullets = <Bullet>[];
  final parts = <Particle>[];
  final texts = <FloatText>[];

  int score = 0, best = 0, lives = 3, streak = 0;
  Weapon weapon = pistol;
  double weaponTime = 0, t = 0, spawnT = 0, powerT = 10, cd = 0;
  double flash = 0, recoil = 0, angle = 0;
  bool touching = false;

  int get mult => min(3, 1 + streak ~/ 6);

  Future<void> loadBest() async {
    try {
      final p = await SharedPreferences.getInstance();
      best = p.getInt('best') ?? 0;
    } catch (_) {}
  }

  Future<void> _saveBest() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('best', best);
    } catch (_) {}
  }

  void start() {
    boxes.clear();
    bullets.clear();
    parts.clear();
    texts.clear();
    score = 0;
    lives = 3;
    streak = 0;
    weapon = pistol;
    weaponTime = 0;
    t = 0;
    spawnT = 0.5;
    powerT = 14 + rng.nextDouble() * 6;
    cd = 0;
    flash = 0;
    recoil = 0;
    touching = false;
    phase.value = Phase.playing;
  }

  void pause() {
    if (phase.value == Phase.playing) {
      touching = false;
      phase.value = Phase.paused;
    }
  }

  void resume() {
    if (phase.value == Phase.paused) phase.value = Phase.playing;
  }

  void toMenu() {
    touching = false;
    phase.value = Phase.menu;
  }

  void setAim(Offset p) {
    angle = atan2(p.dy - gun.dy, p.dx - gun.dx).clamp(-1.25, 1.25).toDouble();
  }

  void _over() {
    touching = false;
    if (score > best) {
      best = score;
      _saveBest();
    }
    phase.value = Phase.over;
  }

  void _spawn(bool power) {
    final s = (power ? 46 : 28 + rng.nextDouble() * 16) * u;
    final speed = (power
            ? 80
            : min(70 + t * 1.1, 190) * (0.8 + rng.nextDouble() * 0.4)) *
        u;
    int hp = 1;
    if (power) {
      hp = 2;
    } else if (rng.nextDouble() < min(0.6, t / 150)) {
      hp += rng.nextInt(min(4, t ~/ 35) + 1);
    }
    final top = size.height * 0.12, bot = size.height * 0.88;
    boxes.add(Box(
      size.width + s,
      top + rng.nextDouble() * (bot - top),
      -speed,
      (rng.nextDouble() - 0.5) * 50 * u,
      s,
      hp,
      power,
      (rng.nextDouble() - 0.5) * 2,
    ));
  }

  void _sparks(double x, double y, int n, Color c) {
    for (int i = 0; i < n; i++) {
      final a = rng.nextDouble() * pi * 2;
      final v = (60 + rng.nextDouble() * 200) * u;
      parts.add(Particle(x, y, cos(a) * v, sin(a) * v,
          0.3 + rng.nextDouble() * 0.4, (1.5 + rng.nextDouble() * 2.5) * u, c));
    }
  }

  void _explode(double x, double y, double r, int dmg) {
    _sparks(x, y, 30, const Color(0xFFFF9800));
    _sparks(x, y, 14, const Color(0xFFFFEB3B));
    parts.add(Particle(x, y, 0, 0, 0.25, r, const Color(0x66FF7043)));
    for (final b in boxes) {
      if (b.hp > 0 && (Offset(b.x, b.y) - Offset(x, y)).distance < r + b.s / 2) {
        _damage(b, dmg);
      }
    }
  }

  void _damage(Box b, int d) {
    if (b.hp <= 0) return;
    b.hp -= d;
    _sparks(b.x, b.y, 5, const Color(0xFFFFD54F));
    if (b.hp > 0) return;
    _sparks(b.x, b.y, 14, const Color(0xFFB8803F));
    if (b.power) {
      final w = powerWeapons[rng.nextInt(powerWeapons.length)];
      weapon = w;
      weaponTime = w.duration;
      cd = 0;
      score += 50 * mult;
      texts.add(FloatText(b.x, b.y, w.name, const Color(0xFFE040FB)));
      HapticFeedback.mediumImpact();
      return;
    }
    streak++;
    final pts = 10 * b.maxHp * mult;
    score += pts;
    texts.add(FloatText(b.x, b.y - b.s / 2, '+$pts', Colors.white));
    HapticFeedback.selectionClick();
  }

  void _fire() {
    final w = weapon;
    final m = muzzle;
    for (int i = 0; i < w.pellets; i++) {
      final a = angle + (rng.nextDouble() - 0.5) * 2 * w.spread;
      bullets.add(Bullet(m.dx, m.dy, cos(a) * w.speed * u, sin(a) * w.speed * u,
          w.dmg, w.pierce, w.blast));
    }
    recoil = 1;
    _sparks(m.dx, m.dy, 3, const Color(0xFFFFF176));
  }

  void _fx(double dt) {
    for (final p in parts) {
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.vy += 300 * u * dt;
      p.life -= dt;
    }
    parts.removeWhere((p) => p.life <= 0);
    for (final f in texts) {
      f.y -= 30 * u * dt;
      f.life -= dt;
    }
    texts.removeWhere((f) => f.life <= 0);
  }

  void update(double dt) {
    if (phase.value == Phase.paused) return;
    _fx(dt);
    if (phase.value != Phase.playing) {
      notifyListeners();
      return;
    }
    t += dt;
    flash = max(0, flash - dt * 2);
    recoil = max(0, recoil - dt * 8);
    if (weaponTime > 0) {
      weaponTime -= dt;
      if (weaponTime <= 0) {
        weapon = pistol;
        weaponTime = 0;
      }
    }

    cd -= dt;
    if (touching) {
      while (cd <= 0) {
        _fire();
        cd += 1 / weapon.rate;
      }
    } else if (cd < 0) {
      cd = 0;
    }

    spawnT -= dt;
    if (spawnT <= 0) {
      _spawn(false);
      spawnT = max(0.4, 1.5 - t * 0.009) * (0.7 + rng.nextDouble() * 0.6);
    }
    powerT -= dt;
    if (powerT <= 0) {
      _spawn(true);
      powerT = 20 + rng.nextDouble() * 10;
    }

    final top = size.height * 0.1, bot = size.height * 0.9;
    for (final b in boxes) {
      b.x += b.vx * dt;
      b.y += b.vy * dt;
      b.rot += b.rv * dt;
      if (b.y < top + b.s / 2) {
        b.y = top + b.s / 2;
        b.vy = b.vy.abs();
      } else if (b.y > bot - b.s / 2) {
        b.y = bot - b.s / 2;
        b.vy = -b.vy.abs();
      }
    }

    for (final bl in bullets) {
      bl.x += bl.vx * dt;
      bl.y += bl.vy * dt;
      bl.life -= dt;
      for (final b in boxes) {
        if (b.hp <= 0 || bl.hit.contains(b)) continue;
        if ((bl.x - b.x).abs() < b.s / 2 + 3 * u &&
            (bl.y - b.y).abs() < b.s / 2 + 3 * u) {
          bl.hit.add(b);
          if (bl.blast > 0) {
            _explode(bl.x, bl.y, bl.blast * u, bl.dmg);
            bl.life = 0;
            break;
          }
          _damage(b, bl.dmg);
          if (!bl.pierce) {
            bl.life = 0;
            break;
          }
        }
      }
    }
    bullets.removeWhere((b) =>
        b.life <= 0 ||
        b.x > size.width + 50 ||
        b.x < -50 ||
        b.y < -50 ||
        b.y > size.height + 50);
    boxes.removeWhere((b) => b.hp <= 0);

    final escaped = boxes.where((b) => b.x < gun.dx).toList();
    for (final b in escaped) {
      boxes.remove(b);
      if (b.power) continue;
      lives--;
      streak = 0;
      flash = 1;
      HapticFeedback.heavyImpact();
      _sparks(b.x, b.y, 16, const Color(0xFFFF5252));
    }
    if (lives <= 0) _over();
    notifyListeners();
  }
}

class GamePainter extends CustomPainter {
  final Game g;
  GamePainter(this.g) : super(repaint: g);

  // mode: 0 = top-left, 1 = center horizontally, 2 = center both
  void _t(Canvas c, String s, Offset o, double size, Color col,
      {int mode = 0, double opacity = 1}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          color: col.withOpacity(opacity),
          fontSize: size,
          fontWeight: FontWeight.w800,
          shadows: const [
            Shadow(color: Colors.black54, blurRadius: 4, offset: Offset(0, 1.5))
          ],
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout();
    final dx = mode == 0 ? o.dx : o.dx - tp.width / 2;
    final dy = mode == 2 ? o.dy - tp.height / 2 : o.dy;
    tp.paint(c, Offset(dx, dy));
  }

  void _box(Canvas c, Box b, double u) {
    c.save();
    c.translate(b.x, b.y);
    c.rotate(b.rot);
    final r = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: b.s, height: b.s),
        Radius.circular(4 * u));
    if (b.power) {
      c.drawRRect(
          r,
          Paint()
            ..shader = const RadialGradient(
                    colors: [Color(0xFFE040FB), Color(0xFF7B1FA2)])
                .createShader(r.outerRect));
      c.drawRRect(
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3 * u
            ..color = const Color(0xFFFFD54F));
    } else {
      c.drawRRect(r, Paint()..color = const Color(0xFFB8803F));
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 * u
        ..color = const Color(0xFF6D4420);
      c.drawRRect(r, p);
      p.strokeWidth = 1.5 * u;
      c.drawLine(Offset(-b.s / 2, -b.s / 2), Offset(b.s / 2, b.s / 2), p);
      c.drawLine(Offset(b.s / 2, -b.s / 2), Offset(-b.s / 2, b.s / 2), p);
    }
    c.restore();
    if (b.power) {
      _t(c, '?', Offset(b.x, b.y), 28 * u, Colors.white, mode: 2);
    } else if (b.maxHp > 1) {
      _t(c, '${b.hp}', Offset(b.x, b.y), 16 * u, Colors.white, mode: 2);
    }
  }

  void _gun(Canvas c, double u) {
    final w = g.weapon;
    final len = w.len * u, th = w.thick * u;
    c.save();
    c.translate(g.gun.dx - g.recoil * 5 * u, g.gun.dy);
    c.rotate(g.angle);
    c.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(-16 * u, -th * 0.4, 18 * u, th * 0.8),
            Radius.circular(3 * u)),
        Paint()..color = const Color(0xFF455A64));
    c.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(2 * u, 2 * u + th / 2 - th, 10 * u, 18 * u + th / 2),
            Radius.circular(3 * u)),
        Paint()..color = const Color(0xFF37474F));
    c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, -th / 2, len, th),
            Radius.circular(4 * u)),
        Paint()..color = w.color);
    c.drawRect(Rect.fromLTWH(len - 5 * u, -th / 2 - 1, 5 * u, th + 2),
        Paint()..color = Colors.black38);
    c.restore();
  }

  @override
  void paint(Canvas c, Size s) {
    final u = g.u;
    final rect = Offset.zero & s;
    c.drawRect(
        rect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF0F3D3E), Color(0xFF14746F)],
          ).createShader(rect));
    final gp = Paint()
      ..color = Colors.white.withOpacity(0.05)
      ..strokeWidth = 1;
    final step = 36 * u;
    for (double x = 0; x < s.width; x += step) {
      c.drawLine(Offset(x, 0), Offset(x, s.height), gp);
    }
    for (double y = 0; y < s.height; y += step) {
      c.drawLine(Offset(0, y), Offset(s.width, y), gp);
    }
    c.drawRect(Rect.fromLTWH(0, 0, g.gun.dx, s.height),
        Paint()..color = const Color(0x22FF5252));

    for (final b in g.boxes) {
      _box(c, b, u);
    }

    for (final b in g.bullets) {
      final v = Offset(b.vx, b.vy);
      final d = v / v.distance;
      if (b.blast > 0) {
        c.drawCircle(Offset(b.x, b.y), 5 * u, Paint()..color = const Color(0xFFFF7043));
      } else {
        c.drawLine(
            Offset(b.x, b.y),
            Offset(b.x, b.y) - d * (b.pierce ? 26 : 10) * u,
            Paint()
              ..color = const Color(0xFFFFEE58)
              ..strokeWidth = 3 * u
              ..strokeCap = StrokeCap.round);
      }
    }

    _gun(c, u);

    if (g.touching && g.phase.value == Phase.playing) {
      final dir = Offset(cos(g.angle), sin(g.angle));
      final dp = Paint()..color = Colors.white.withOpacity(0.55);
      for (double d = g.weapon.len * u + 14 * u; d < s.width; d += 18 * u) {
        c.drawCircle(g.gun + dir * d, 1.8 * u, dp);
      }
    }

    for (final p in g.parts) {
      c.drawCircle(Offset(p.x, p.y), p.size,
          Paint()..color = p.c.withOpacity((p.life / p.max).clamp(0.0, 1.0)));
    }
    for (final f in g.texts) {
      _t(c, f.t, Offset(f.x, f.y), 18 * u, f.c,
          mode: 1, opacity: f.life.clamp(0.0, 1.0));
    }

    if (g.flash > 0) {
      c.drawRect(rect, Paint()..color = Colors.red.withOpacity(g.flash * 0.35));
    }

    // HUD
    _t(c, '${g.score}', Offset(s.width / 2, 6 * u), 30 * u, Colors.white, mode: 1);
    for (int i = 0; i < 3; i++) {
      _t(c, '✕', Offset(s.width / 2 + (i - 1) * 26 * u, 44 * u), 20 * u,
          i < g.lives ? Colors.white : Colors.white24,
          mode: 1);
    }
    _t(c, 'الأفضل: ${max(g.best, g.score)}', Offset(12 * u, 8 * u), 14 * u,
        Colors.white70);
    if (g.mult > 1) {
      _t(c, '»  ×${g.mult}', Offset(12 * u, 28 * u), 22 * u,
          const Color(0xFFFFD54F));
    }
    if (g.weapon != pistol) {
      final frac = (g.weaponTime / g.weapon.duration).clamp(0.0, 1.0);
      final bw = 160 * u;
      _t(c, g.weapon.name, Offset(12 * u, s.height - 46 * u), 16 * u,
          Colors.white);
      c.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(12 * u, s.height - 22 * u, bw, 8 * u),
              Radius.circular(4 * u)),
          Paint()..color = Colors.white24);
      c.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(12 * u, s.height - 22 * u, bw * frac, 8 * u),
              Radius.circular(4 * u)),
          Paint()..color = const Color(0xFF69F0AE));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

class GamePage extends StatefulWidget {
  const GamePage({super.key});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final game = Game();
  late final Ticker ticker;
  Duration last = Duration.zero;
  int? pid;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ticker = createTicker((d) {
      final dt = ((d - last).inMicroseconds / 1e6).clamp(0.0, 0.05).toDouble();
      last = d;
      game.update(dt);
    })..start();
    game.loadBest().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) game.pause();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ticker.dispose();
    game.dispose();
    super.dispose();
  }

  Widget _panel(List<Widget> children) => Container(
        color: Colors.black.withOpacity(0.65),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: children,
            ),
          ),
        ),
      );

  Widget _btn(String label, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 14)),
          child: Text(label,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        ),
      );

  Widget _overlay(Phase p) {
    switch (p) {
      case Phase.playing:
        return Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: IconButton(
              onPressed: game.pause,
              icon: const Icon(Icons.pause_circle_filled_rounded,
                  size: 36, color: Colors.white70),
            ),
          ),
        );
      case Phase.menu:
        return _panel([
          const Text('اضرب الصندوق',
              style: TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFFFFD54F))),
          const Text('Shoot the Box',
              style: TextStyle(fontSize: 18, color: Colors.white70)),
          const SizedBox(height: 12),
          const Text(
            'اضغط واسحب لتصويب السلاح وإطلاق النار\n'
            'دمّر الصناديق قبل أن تعبر الخط الأحمر\n'
            'اكسر الصندوق البنفسجي للحصول على سلاح مؤقت\n'
            'تتابع الإصابات يرفع المضاعف حتى ×3',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, height: 1.6),
          ),
          const SizedBox(height: 8),
          Text('أفضل نتيجة: ${game.best}',
              style: const TextStyle(fontSize: 16, color: Colors.white70)),
          _btn('ابدأ اللعب', game.start),
        ]);
      case Phase.paused:
        return _panel([
          const Text('متوقف مؤقتًا',
              style: TextStyle(fontSize: 32, fontWeight: FontWeight.w900)),
          _btn('استئناف', game.resume),
          _btn('إعادة البدء', game.start),
        ]);
      case Phase.over:
        return _panel([
          const Text('انتهت اللعبة',
              style: TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFFFF5252))),
          const SizedBox(height: 8),
          Text('النتيجة: ${game.score}', style: const TextStyle(fontSize: 24)),
          Text('أفضل نتيجة: ${game.best}',
              style: const TextStyle(fontSize: 18, color: Colors.white70)),
          _btn('العب مرة أخرى', game.start),
        ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: LayoutBuilder(builder: (context, box) {
        game.size = Size(box.maxWidth, box.maxHeight);
        return Stack(
          children: [
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) {
                  if (pid == null && game.phase.value == Phase.playing) {
                    pid = e.pointer;
                    game.touching = true;
                    game.setAim(e.localPosition);
                  }
                },
                onPointerMove: (e) {
                  if (e.pointer == pid) game.setAim(e.localPosition);
                },
                onPointerUp: (e) {
                  if (e.pointer == pid) {
                    pid = null;
                    game.touching = false;
                  }
                },
                onPointerCancel: (e) {
                  if (e.pointer == pid) {
                    pid = null;
                    game.touching = false;
                  }
                },
                child: CustomPaint(
                  painter: GamePainter(game),
                  size: Size.infinite,
                ),
              ),
            ),
            ValueListenableBuilder<Phase>(
              valueListenable: game.phase,
              builder: (_, p, __) => _overlay(p),
            ),
          ],
        );
      }),
    );
  }
}
