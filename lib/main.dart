import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'screens/admin_notifications_screen.dart';
import 'screens/admin_overview.dart';
import 'screens/admin_payments_screen.dart';
import 'screens/appointments_screen.dart';
import 'screens/book_appointment_screen.dart';
import 'screens/doctor_account_screen.dart';
import 'screens/doctor_shifts_screen.dart';
import 'screens/news_feed_screen.dart';
import 'screens/patient_profile_screen.dart';
import 'screens/register_patient_screen.dart';
import 'services/api.dart';
import 'services/appointments.dart';
import 'services/offline_store.dart';
import 'services/session.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';
import 'theme/theme_mode_controller.dart';
import 'utils/formatters.dart';
import 'widgets/clinic_widgets.dart';

void main() {
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => Session()..restore()),
        ChangeNotifierProvider(
          create: (_) => ClinicThemeController()..restore(),
        ),
      ],
      child: const DacnApp(),
    ),
  );
}

class DacnApp extends StatelessWidget {
  const DacnApp({super.key});

  @override
  Widget build(BuildContext context) {
    final mode =
        context.watch<ClinicThemeController?>()?.mode ?? ThemeMode.system;
    return MaterialApp(
      title: 'Clinic - Đặt lịch khám',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: mode,
      themeAnimationDuration:
          WidgetsBinding
              .instance
              .platformDispatcher
              .accessibilityFeatures
              .disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 240),
      themeAnimationCurve: Curves.easeInOutCubic,
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    if (session.loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (!session.signedIn) return const SignInScreen();
    return RoleHome(role: session.role ?? 'patient');
  }
}

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _working = false;
  bool _obscurePassword = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await context.read<Session>().login(_email.text.trim(), _password.text);
    } catch (error) {
      if (mounted) setState(() => _error = formatApiError(error));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 840;
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: wide ? 940 : 460),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(child: _brandPanel(context)),
                              const SizedBox(width: 28),
                              SizedBox(width: 420, child: _loginCard(context)),
                            ],
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _mobileHero(context),
                              const SizedBox(height: 20),
                              _loginCard(context),
                            ],
                          ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );

  Widget _mobileHero(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [AppColors.primary, AppColors.primaryDark],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Image.asset(
            'assets/images/clinic_logo.png',
            width: 52,
            height: 52,
            fit: BoxFit.cover,
          ),
        ),
        const SizedBox(width: 14),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Clinic',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              SizedBox(height: 2),
              Text(
                'Đặt lịch khám · BHYT · Hỗ trợ AI',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _brandPanel(BuildContext context) => Container(
    padding: const EdgeInsets.all(32),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [AppColors.primary, AppColors.primaryDark],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.asset(
            'assets/images/clinic_logo.png',
            width: 56,
            height: 56,
            fit: BoxFit.cover,
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'Clinic',
          style: TextStyle(
            color: Colors.white,
            fontSize: 28,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Nền tảng quản lý khám chữa bệnh toàn diện dành cho bệnh nhân, bác sĩ và quản trị phòng khám.',
          style: TextStyle(color: Colors.white70, fontSize: 15, height: 1.5),
        ),
        const SizedBox(height: 24),
        const _BrandFeature(
          icon: Icons.event_available_outlined,
          title: 'Đặt lịch & đổi lịch linh hoạt',
          subtitle: 'Tra cứu khung giờ trống theo ca trực bác sĩ.',
        ),
        const SizedBox(height: 12),
        const _BrandFeature(
          icon: Icons.smart_toy_outlined,
          title: 'Báo cáo AI tiền chẩn đoán',
          subtitle: 'Phân tích hình ảnh, triệu chứng và xuất báo cáo PDF.',
        ),
        const SizedBox(height: 12),
        const _BrandFeature(
          icon: Icons.qr_code_2_outlined,
          title: 'Thanh toán BHYT & VietQR',
          subtitle: 'Tự động tính mức hưởng BHYT và xác nhận chuyển khoản.',
        ),
      ],
    ),
  );

  Widget _loginCard(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    'Đặt lịch khám',
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                const _LoginAppearanceMenu(),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Đăng nhập bằng tài khoản của bạn để tiếp tục',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: AppColors.of(context).textSecondary),
            ),
            const SizedBox(height: 22),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email',
                prefixIcon: Icon(Icons.email_outlined),
              ),
              validator: (value) => value == null || !value.contains('@')
                  ? 'Nhập email hợp lệ'
                  : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _password,
              obscureText: _obscurePassword,
              decoration: InputDecoration(
                labelText: 'Mật khẩu',
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
              validator: (value) =>
                  value == null || value.isEmpty ? 'Nhập mật khẩu' : null,
              onFieldSubmitted: (_) => _login(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 14),
              ClinicBanner(message: _error!, tone: BadgeTone.danger),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _working ? null : _login,
                child: _working
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Đăng nhập'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () async {
                  final created = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const RegisterPatientScreen(),
                    ),
                  );
                  if (created == true && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Đăng ký thành công! Vui lòng đăng nhập.',
                        ),
                      ),
                    );
                  }
                },
                child: const Text('Tạo tài khoản bệnh nhân'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _LoginAppearanceMenu extends StatefulWidget {
  const _LoginAppearanceMenu();

  @override
  State<_LoginAppearanceMenu> createState() => _LoginAppearanceMenuState();
}

class _LoginAppearanceMenuState extends State<_LoginAppearanceMenu> {
  final MenuController _menuController = MenuController();

  @override
  void dispose() {
    _menuController.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mode =
        context.watch<ClinicThemeController?>()?.mode ?? ThemeMode.system;
    final icon = switch (mode) {
      ThemeMode.light => Icons.light_mode_outlined,
      ThemeMode.dark => Icons.dark_mode_outlined,
      ThemeMode.system => Icons.brightness_auto_outlined,
    };
    final tooltip = 'Giao diện: ${themeModeLabel(mode)}';
    final colors = Theme.of(context).colorScheme;
    return MenuAnchor(
      controller: _menuController,
      alignmentOffset: const Offset(-88, 0),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.surfaceContainerHigh),
        elevation: const WidgetStatePropertyAll(3),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        ),
      ),
      menuChildren: [
        ThemeModeSelector(compact: true, onSelected: _menuController.close),
      ],
      builder: (context, controller, child) => IconButton(
        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
        padding: EdgeInsets.zero,
        color: colors.onSurfaceVariant,
        tooltip: tooltip,
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: Icon(icon, size: 19),
      ),
    );
  }
}

class _BrandFeature extends StatelessWidget {
  const _BrandFeature({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 20, color: Colors.white),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              subtitle,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ),
      ),
    ],
  );
}

class RoleHome extends StatefulWidget {
  const RoleHome({required this.role, super.key});
  final String role;

  @override
  State<RoleHome> createState() => _RoleHomeState();
}

class _RoleHomeState extends State<RoleHome> with WidgetsBindingObserver {
  int _tab = 0;
  int _patientAppointmentRevision = 0;
  int _patientNewsRevision = 0;
  int _adminUnreadCount = 0;
  Timer? _syncTimer;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    if (widget.role == 'admin') {
      _refreshAdminUnread();
    }
    if (widget.role == 'patient' && OfflineStore.instance.active) {
      WidgetsBinding.instance.addObserver(this);
      unawaited(_prepareOfflineData());
      unawaited(_syncOffline());
      _syncTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (WidgetsBinding.instance.lifecycleState ==
            AppLifecycleState.resumed) {
          unawaited(_syncOffline());
        }
      });
    }
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.role == 'patient') {
      unawaited(_syncOffline());
    }
  }

  Future<void> _prepareOfflineData() async {
    final service = Appointments();
    // Seed the lists without blocking login or the home page.
    try {
      await service.patientList();
    } catch (_) {}
    if (!mounted || !OfflineStore.instance.active) return;
    try {
      await service.doctors();
    } catch (_) {}
  }

  Future<void> _syncOffline() async {
    if (_syncing || !OfflineStore.instance.active) return;
    _syncing = true;
    try {
      final store = OfflineStore.instance;
      final wasOffline = store.offline;
      final changed = await store.sync(Api.instance.client);
      if (wasOffline && !changed && store.offline && mounted && store.active) {
        // Probe using a real, cacheable GET so reconnection refreshes data even with no queued writes.
        await Appointments().patientList();
      }
      if (!mounted || !store.active) return;
      if (changed || (wasOffline && !store.offline)) {
        setState(() {
          _patientAppointmentRevision++;
          if (wasOffline && !store.offline) _patientNewsRevision++;
        });
      }
    } catch (_) {
      // The persisted queue stays available for later retry.
    } finally {
      _syncing = false;
    }
  }

  Future<void> _refreshAdminUnread() async {
    try {
      final response = await Api.instance.client.get<Map<String, dynamic>>(
        '/admin/notifications/unread-count',
      );
      if (mounted) {
        setState(() {
          _adminUnreadCount = (response.data?['count'] as num?)?.toInt() ?? 0;
        });
      }
    } catch (_) {
      // AdminNotificationsScreen handles surfacing unread-count errors directly.
    }
  }

  List<String> get _tabs => switch (widget.role) {
    'doctor' => const ['Lịch khám', 'Ca trực', 'Tài khoản'],
    'admin' => const ['Quản trị', 'Thanh toán', 'Thông báo'],
    _ => const ['Tin tức', 'Lịch hẹn', 'Hồ sơ'],
  };

  String get _roleName => switch (widget.role) {
    'doctor' => 'Bác sĩ',
    'admin' => 'Quản trị',
    _ => 'Bệnh nhân',
  };

  Future<void> _openBookAppointment() async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const BookAppointmentScreen()),
    );
    if (created == true && mounted) {
      setState(() {
        _patientAppointmentRevision++;
        _tab = 1;
      });
    }
  }

  void _selectTab(int index) {
    setState(() => _tab = index);
    if (widget.role == 'admin') {
      _refreshAdminUnread();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = maybeSession(context);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isWide = screenWidth >= 840;
    final extendedRail = screenWidth >= 1120;
    final maxWidth = widget.role == 'admin' ? 1040.0 : 820.0;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            if (!isWide && screenWidth >= 360) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset(
                  'assets/images/clinic_logo.png',
                  width: 32,
                  height: 32,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Flexible(child: Text(_tabs[_tab], overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [
          const ThemeModeSelector(compact: true),
          if (screenWidth >= 480)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: StatusBadge(label: _roleName, tone: BadgeTone.primary),
            ),
          IconButton(
            tooltip: 'Đăng xuất',
            onPressed: session == null ? null : () => session.logout(),
            icon: const Icon(Icons.logout_outlined),
          ),
        ],
      ),
      body: Row(
        children: [
          if (isWide) ...[
            NavigationRail(
              selectedIndex: _tab,
              extended: extendedRail,
              onDestinationSelected: _selectTab,
              leading: Padding(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
                child: extendedRail
                    ? SizedBox(
                        width: 216,
                        child: Row(
                          children: [
                            AppAvatar(
                              imagePath: session?.avatarUrl,
                              name: session?.name ?? _roleName,
                              radius: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    session?.name?.isNotEmpty == true
                                        ? session!.name!
                                        : 'Clinic',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    _roleName,
                                    style: TextStyle(
                                      color: AppColors.of(context)
                                          .textSecondary,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      )
                    : AppAvatar(
                        imagePath: session?.avatarUrl,
                        name: session?.name ?? _roleName,
                        radius: 18,
                      ),
              ),
              destinations: [
                for (final (index, label) in _tabs.indexed)
                  NavigationRailDestination(
                    icon: _tabIcon(index, selected: false),
                    selectedIcon: _tabIcon(index, selected: true),
                    label: Text(label),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
          ],
          Expanded(
            child: Column(
              children: [
                if (widget.role == 'patient' || widget.role == 'doctor')
                  ListenableBuilder(
                    listenable: OfflineStore.instance,
                    builder: (context, _) => OfflineStore.instance.offline
                        ? const Padding(
                            padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                            child: ClinicBanner(
                              message: 'Ngoại tuyến • Dữ liệu đã lưu có thể chưa cập nhật.',
                              tone: BadgeTone.warning,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                Expanded(
                  child: ResponsiveCenter(
                    maxWidth: maxWidth,
                    child: _animatedBody(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: isWide
          ? null
          : Container(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: AppColors.of(context).border),
                ),
              ),
              child: NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: _selectTab,
                destinations: [
                  for (final (index, label) in _tabs.indexed)
                    NavigationDestination(
                      icon: _tabIcon(index, selected: false),
                      selectedIcon: _tabIcon(index, selected: true),
                      label: label,
                    ),
                ],
              ),
            ),
      floatingActionButton: widget.role == 'patient' && _tab == 1
          ? FloatingActionButton.extended(
              onPressed: _openBookAppointment,
              icon: const Icon(Icons.add),
              label: const Text('Đặt lịch'),
            )
          : null,
    );
  }

  Widget _animatedBody(BuildContext context) {
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final duration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 190);
    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) => Stack(
        alignment: Alignment.topCenter,
        children: [
          for (final child in previousChildren)
            IgnorePointer(key: child.key, ignoring: true, child: child),
          if (currentChild != null)
            IgnorePointer(
              key: currentChild.key,
              ignoring: false,
              child: currentChild,
            ),
        ],
      ),
      transitionBuilder: (child, animation) {
        if (reduceMotion) return child;
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.025, 0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        );
      },
      child: KeyedSubtree(
        key: ValueKey('${widget.role}-$_tab'),
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (widget.role == 'patient') {
      return switch (_tab) {
        0 => NewsFeedScreen(
          key: ValueKey(_patientNewsRevision),
          onBookAppointment: _openBookAppointment,
          onOpenAppointments: () => _selectTab(1),
          onOpenProfile: () => _selectTab(2),
        ),
        1 => AppointmentsScreen(
          key: ValueKey(_patientAppointmentRevision),
          doctor: false,
        ),
        _ => const PatientProfileScreen(embedded: true),
      };
    }
    if (widget.role == 'doctor') {
      return switch (_tab) {
        0 => const AppointmentsScreen(doctor: true),
        1 => const DoctorShiftsScreen(),
        _ => const DoctorAccountScreen(),
      };
    }
    return switch (_tab) {
      0 => const AdminOverview(),
      1 => const AdminPaymentsScreen(),
      _ => AdminNotificationsScreen(
        onUnreadChanged: (count) {
          if (mounted && _adminUnreadCount != count) {
            setState(() => _adminUnreadCount = count);
          }
        },
      ),
    };
  }

  Widget _tabIcon(int index, {required bool selected}) {
    final iconData = switch (widget.role) {
      'doctor' => switch (index) {
        0 => selected ? Icons.event_note : Icons.event_note_outlined,
        1 => selected ? Icons.schedule : Icons.schedule_outlined,
        _ => selected ? Icons.person : Icons.person_outline,
      },
      'admin' => switch (index) {
        0 => selected ? Icons.dashboard : Icons.dashboard_outlined,
        1 => selected ? Icons.payments : Icons.payments_outlined,
        _ => selected ? Icons.notifications : Icons.notifications_outlined,
      },
      _ => switch (index) {
        0 => selected ? Icons.newspaper : Icons.newspaper_outlined,
        1 => selected ? Icons.calendar_month : Icons.calendar_month_outlined,
        _ => selected ? Icons.person : Icons.person_outline,
      },
    };

    final icon = Icon(iconData);
    if (widget.role == 'admin' && index == 2 && _adminUnreadCount > 0) {
      return Badge.count(count: _adminUnreadCount, child: icon);
    }
    return icon;
  }
}
