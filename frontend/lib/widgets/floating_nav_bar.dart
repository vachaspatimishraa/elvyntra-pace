import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../theme/pace_theme.dart';

/// Exact Instagram-style floating capsule pill bottom nav matching prototype `.bottom-nav`.
class FloatingPillBottomNav extends StatelessWidget {
  const FloatingPillBottomNav({
    super.key,
    required this.activeIndex,
    required this.onSelect,
    required this.user,
  });

  final int activeIndex;
  final ValueChanged<int> onSelect;
  final PaceUser? user;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;

    final capsuleBg = isDark ? const Color(0xF00F1726) : const Color(0xF0FFFFFF);
    final borderColor = isDark ? const Color(0x1FF8FAFC) : const Color(0x14111827);
    final activePill = isDark ? const Color(0x21F8FAFC) : const Color(0xFFF1F5F9);
    final shadowColor = isDark
        ? Colors.black.withValues(alpha: 0.55)
        : const Color(0xFF111827).withValues(alpha: 0.14);

    return SafeArea(
      top: false,
      child: Center(
        heightFactor: 1,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 390),
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          height: 62,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(color: shadowColor, blurRadius: 32, offset: const Offset(0, 12)),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: capsuleBg,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  children: [
                    _Slot(
                      index: 0,
                      active: activeIndex == 0,
                      outline: Icons.check_box_outlined,
                      filled: Icons.check_box_rounded,
                      activePill: activePill,
                      onTap: () => onSelect(0),
                    ),
                    _Slot(
                      index: 1,
                      active: activeIndex == 1,
                      outline: Icons.menu_book_outlined,
                      filled: Icons.menu_book_rounded,
                      activePill: activePill,
                      onTap: () => onSelect(1),
                    ),
                    _Slot(
                      index: 2,
                      active: activeIndex == 2,
                      outline: Icons.hub_outlined,
                      filled: Icons.hub_rounded,
                      activePill: activePill,
                      onTap: () => onSelect(2),
                    ),
                    _AvatarSlot(
                      active: activeIndex == 3,
                      user: user,
                      activePill: activePill,
                      onTap: () => onSelect(3),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Slot extends StatelessWidget {
  const _Slot({
    required this.index,
    required this.active,
    required this.outline,
    required this.filled,
    required this.activePill,
    required this.onTap,
  });

  final int index;
  final bool active;
  final IconData outline;
  final IconData filled;
  final Color activePill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final accent = PaceColors.tabAccent(index, brightness);
    final fg = active
        ? (isDark ? Colors.white : PaceColors.carbon)
        : (isDark ? const Color(0xB8F8FAFC) : PaceColors.slate500);

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          height: double.infinity,
          decoration: BoxDecoration(
            color: active ? activePill : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(active ? filled : outline, size: 22, color: fg),
              if (active)
                Positioned(
                  bottom: 5,
                  child: Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AvatarSlot extends StatelessWidget {
  const _AvatarSlot({
    required this.active,
    required this.user,
    required this.activePill,
    required this.onTap,
  });

  final bool active;
  final PaceUser? user;
  final Color activePill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tk = context.tk;
    final hasPhoto = user?.avatarUrl != null && user!.avatarUrl!.isNotEmpty;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          margin: const EdgeInsets.symmetric(horizontal: 2),
          height: double.infinity,
          decoration: BoxDecoration(
            color: active ? activePill : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Center(
            child: AnimatedScale(
              duration: const Duration(milliseconds: 180),
              scale: active ? 1.06 : 1.0,
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: active ? PaceColors.lime : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: CircleAvatar(
                  backgroundColor: tk.surface2,
                  foregroundColor: tk.textSoft,
                  backgroundImage: hasPhoto ? NetworkImage(user!.avatarUrl!) : null,
                  child: hasPhoto
                      ? null
                      : Text(
                          user?.initials ?? 'U',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
