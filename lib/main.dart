// lib/main.dart

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async'; // Added for Timer
import 'package:http/http.dart' as http;
import 'package:html/parser.dart' as html_parser;
import 'package:link_saver_app/widgets/icon_picker.dart';
import 'package:share_plus/share_plus.dart'; 
import 'package:url_launcher/url_launcher.dart';
import 'package:animations/animations.dart';
import 'package:google_fonts/google_fonts.dart';
import 'theme/colors.dart';
import 'theme/typography.dart';
import 'theme/shapes.dart';
import 'services/metadata_service.dart';
import 'services/suggestion_service.dart';
import 'package:clerk_flutter/clerk_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'widgets/user_growth_chart.dart';
import 'package:flutter/services.dart' show MethodChannel, SystemNavigator;
import 'services/classification_service.dart';
import 'utils/error_handler.dart';
import 'utils/validators.dart';
import 'utils/logger.dart';

// ⚙️ Create a global Supabase client for easy access
final supabase = Supabase.instance.client;

// 🔗 Shared Data Manager - Persists shared URLs across auth states
class SharedDataManager {
  static final SharedDataManager _instance = SharedDataManager._internal();
  factory SharedDataManager() => _instance;
  SharedDataManager._internal();

  String? pendingUrl;
  String? pendingCaption;
  bool hasPendingData = false;
  
  (String?, String?)? get pendingData {
    if (!hasPendingData) return null;
    return (pendingUrl, pendingCaption);
  }

  void setSharedData(String url, String? caption) {
    pendingUrl = url;
    pendingCaption = caption;
    hasPendingData = true;
  }

  (String?, String?) consumeSharedData() {
    final url = pendingUrl;
    final caption = pendingCaption;
    pendingUrl = null;
    pendingCaption = null;
    hasPendingData = false;
    return (url, caption);
  }

  void clearSharedData() {
    pendingUrl = null;
    pendingCaption = null;
    hasPendingData = false;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Environment variables are injected at build time via --dart-define-from-file=.env
  // This is more secure than bundling .env as an asset.
  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  if (supabaseUrl.isEmpty || supabaseAnonKey.isEmpty) {
    AppLogger.error('Environment variables not found. Make sure to run with --dart-define-from-file=.env', tag: 'Config');
  }

  // Initialize Supabase
  await Supabase.initialize(
    url: supabaseUrl,
    anonKey: supabaseAnonKey,
  );
  
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  static const MethodChannel _shareChannel = MethodChannel('share_receiver');
  final _sharedDataManager = SharedDataManager();
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _setupShareHandling();
  }

  void _setupShareHandling() {
    // Set up MethodChannel listener for push-based sharing
    _shareChannel.setMethodCallHandler(_handleMethodCall);
    
    // Check for initial shared text (cold start)
    _checkInitialSharedText();
  }

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    if (call.method == 'onSharedTextReceived') {
      final String? text = call.arguments as String?;
      if (text != null) {
        await _processSharedText(text);
      }
      return null;
    }
    throw MissingPluginException();
  }

  Future<void> _checkInitialSharedText() async {
    try {
      AppLogger.debug('Checking initial shared text via MethodChannel', 'Share');
      final String? value = await _shareChannel.invokeMethod<String>('getSharedText');
      AppLogger.debug('Got shared text from native: "$value"', 'Share');
      if (value != null && value.trim().isNotEmpty) {
        await _processSharedText(value);
      } else {
        AppLogger.debug('No shared text found or empty', 'Share');
      }
    } catch (e) {
      AppLogger.error('Error checking shared text', error: e, tag: 'Share');
    }
  }

  Future<void> _processSharedText(String value) async {
    AppLogger.debug('Processing shared text', 'Share');
    // 1️⃣ Store raw or parsed value immediately. Logic is deferred to UI.
    final parsed = _extractUrlAndCaption(value);
    AppLogger.debug('Extracted URL and caption from shared text', 'Share');
    _sharedDataManager.setSharedData(parsed.$1 ?? value, parsed.$2);
    AppLogger.info('Shared data stored in manager', 'Share');

    // 2️⃣ Clear the shared intent on native side so we don't process it again
    try {
      await _shareChannel.invokeMethod('clearSharedText');
      AppLogger.debug('Cleared native SharedPreferences', 'Share');
    } catch (e) {
      AppLogger.error('Error clearing shared text', error: e, tag: 'Share');
    }
  }

  (String?, String?) _extractUrlAndCaption(String text) {
    try {
      final RegExp urlRegex = RegExp(
        r'((https?:\/\/)|(www\.))[^\s]+',
        caseSensitive: false,
      );
      final match = urlRegex.firstMatch(text);
      if (match == null) return (null, null);
      final url = match.group(0);
      if (url == null) return (null, null);
      final caption = (text.replaceFirst(url, '').trim());
      return (url, caption.isEmpty ? null : caption);
    } catch (_) {
      return (null, null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lightScheme = buildColorScheme(Brightness.light);
    final lightTextTheme = AppTypography.textTheme(Brightness.light);

    return ClerkAuth(
      config: ClerkAuthConfig(
        publishableKey: const String.fromEnvironment('CLERK_PUBLISHABLE_KEY'),
      ),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        navigatorKey: navigatorKey,
        routes: {
          '/login': (context) => const AuthGate(),
        },
        title: 'I_Like_It',
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: lightScheme,
          textTheme: lightTextTheme,
          scaffoldBackgroundColor: lightScheme.surface,
          appBarTheme: AppBarTheme(
            backgroundColor: Colors.transparent,
            elevation: 0,
            foregroundColor: lightScheme.onSurface,
          ),
          cardTheme: CardThemeData(
            color: lightScheme.surface,
            elevation: 0,
            shape: AppShapes.cardShape,
            margin: const EdgeInsets.all(0),
          ),
          dialogTheme: DialogThemeData(
            shape: AppShapes.dialogShape,
            backgroundColor: lightScheme.surface,
            surfaceTintColor: lightScheme.surface,
          ),
          elevatedButtonTheme: ElevatedButtonThemeData(
            style: ElevatedButton.styleFrom(
              backgroundColor: lightScheme.primary,
              foregroundColor: Colors.white,
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            ),
          ),
        ),
        home: const AuthGate(),
      ),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  @override
  Widget build(BuildContext context) {
    return ClerkAuthBuilder(
      signedInBuilder: (context, authState) {
        final user = authState.user;
        if (user == null) {
          return const _SignedOutGate();
        }
        
        return _AdminCheckWrapper(
          userId: user.id,
        );
      },
      signedOutBuilder: (context, authState) {
        return const _SignedOutGate();
      },
    );
  }
}

/// Wrapper widget that checks admin status from database before routing
class _AdminCheckWrapper extends StatefulWidget {
  final String userId;
  
  const _AdminCheckWrapper({
    required this.userId,
  });

  @override
  State<_AdminCheckWrapper> createState() => _AdminCheckWrapperState();
}

class _AdminCheckWrapperState extends State<_AdminCheckWrapper> {
  bool _isLoading = true;
  bool _isAdmin = false;

  @override
  void initState() {
    super.initState();
    _checkAdminStatus();
  }

  Future<void> _checkAdminStatus() async {
    try {
      AppLogger.debug('Checking admin status for user', 'Admin');
      
      // Query user_mapping table for admin status with timeout
      final result = await supabase
          .from('user_mapping')
          .select('is_admin')
          .eq('clerk_user_id', widget.userId)
          .maybeSingle()
          .timeout(
            const Duration(seconds: 5),
            onTimeout: () {
              AppLogger.warning('Admin check timed out, defaulting to non-admin', 'Admin');
              return null;
            },
          );
      
      if (result != null) {
        final isAdmin = result['is_admin'] as bool? ?? false;
        AppLogger.debug('Admin status retrieved: $isAdmin', 'Admin');
        
        if (mounted) {
          setState(() {
            _isAdmin = isAdmin;
            _isLoading = false;
          });
        }
      } else {
        AppLogger.debug('User not found in user_mapping, defaulting to non-admin', 'Admin');
        if (mounted) {
          setState(() {
            _isAdmin = false;
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      AppLogger.error('Failed to check admin status', error: e, tag: 'Admin');
      // On error, default to non-admin for security
      if (mounted) {
        setState(() {
          _isAdmin = false;
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const _SplashScreen();
    }

    final Widget destination = _isAdmin ? const AdminDashboard() : const HomePage();
    return _EnsureUserMapping(child: destination);
  }
}

class _EnsureUserMapping extends StatefulWidget {
  final Widget child;
  const _EnsureUserMapping({required this.child});

  @override
  State<_EnsureUserMapping> createState() => _EnsureUserMappingState();
}

class _EnsureUserMappingState extends State<_EnsureUserMapping> {
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _ensure();
  }

  Future<void> _ensure() async {
    // Optimized: Check if user exists first to avoid unnecessary retries
    try {
      final user = ClerkAuth.of(context).user;
      if (user == null) {
        if (mounted) setState(() => _done = true);
        return;
      }
      
      // Check if mapping already exists
      final existing = await supabase
          .from('user_mapping')
          .select('clerk_user_id')
          .eq('clerk_user_id', user.id)
          .maybeSingle();
      
      if (existing != null) {
        // User already exists, skip creation
        if (mounted) setState(() => _done = true);
        return;
      }
      
      // Create new mapping with retry logic
      final email = user.emailAddresses?.isNotEmpty == true
          ? user.emailAddresses!.first.emailAddress
          : null;
      
      for (int attempt = 0; attempt < 3; attempt++) {
        try {
          await supabase
              .from('user_mapping')
              .insert({
                'clerk_user_id': user.id,
                'supabase_user_id': user.id,
                'email': email,
                'is_admin': false,
              });
          break; // Success, exit retry loop
        } catch (e) {
          if (attempt == 2) AppLogger.error('Failed to create user mapping after 3 attempts', error: e, tag: 'Auth');
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }
    } catch (e) {
      AppLogger.error('User mapping check failed', error: e, tag: 'Auth');
    }
    if (mounted) setState(() => _done = true);
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

class _SignedOutGate extends StatefulWidget {
  const _SignedOutGate();

  @override
  State<_SignedOutGate> createState() => _SignedOutGateState();
}

class _SignedOutGateState extends State<_SignedOutGate> {
  bool _showAuth = false;

  @override
  void initState() {
    super.initState();
    // Brief delay to allow for auto-login/session restoration
    // Reduced from 7s to 100ms for better UX
    Future.delayed(const Duration(milliseconds: 100), () {
      if (mounted) {
        setState(() => _showAuth = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_showAuth) {
      return const _SplashScreen();
    }

    final sharedDataManager = SharedDataManager();
    final hasPendingShare = sharedDataManager.hasPendingData;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0),
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.primaryGradient),
        child: SafeArea(
          child: Column(
            children: [
              // Pending share banner
              if (hasPendingShare) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  margin: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.1),
                        blurRadius: 8,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.link, color: Color(0xFF6E8EF5), size: 24),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Link ready to save!',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              sharedDataManager.pendingUrl ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.black54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Card(
                      elevation: 0,
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Welcome to', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.textMuted)),
                              const SizedBox(height: 4),
                              const Text('I_Like_It', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
                              const SizedBox(height: 16),
                              if (hasPendingShare) ...[
                                const Text(
                                  '👆 Sign in to save your link',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF6E8EF5),
                                  ),
                                ),
                                const SizedBox(height: 16),
                              ],
                              const ClerkAuthentication(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(gradient: AppColors.primaryGradient),
      child: const SafeArea(
        child: Center(
          child: SizedBox(
            width: 56,
            height: 56,
            child: CircularProgressIndicator(
              strokeWidth: 4,
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.success),
            ),
          ),
        ),
      ),
    );
  }
}

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key});

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  bool _loading = true;
  int _totalUsers = 0;
  int _totalLinks = 0;
  int _totalFolders = 0;
  int _activeUsersToday = 0;

  List<Map<String, dynamic>> _recentSaves = [];
  List<Map<String, dynamic>> _topSources = [];
  List<Map<String, dynamic>> _popularFolders = [];






  Future<void> _loadAdminData() async {
    try {
      // Load in parallel
      final now = DateTime.now();
      final since24h = now.subtract(const Duration(hours: 24)).toIso8601String();
      final since30d = now.subtract(const Duration(days: 30)).toIso8601String();

      final usersF = supabase.from('user_mapping').select('clerk_user_id, created_at');
      final linksF = supabase.from('saved_links').select('id, url, title, created_at, user_id, folder_id').order('created_at', ascending: false);
      final foldersF = supabase.from('folders').select('id, name, created_at, user_id, system_category');
      final recentLinksF = supabase.from('saved_links').select('id, url, title, created_at, user_id').order('created_at', ascending: false).limit(10);
      final activeLinksF = supabase.from('saved_links').select('user_id, created_at').gte('created_at', since24h);
      final activeFoldersF = supabase.from('folders').select('user_id, created_at').gte('created_at', since24h);

      final results = await Future.wait([
        usersF,
        linksF,
        foldersF,
        recentLinksF,
        activeLinksF,
        activeFoldersF,

      ]).timeout(const Duration(seconds: 15));

      final users = List<Map<String, dynamic>>.from(results[0] as List);
      final links = List<Map<String, dynamic>>.from(results[1] as List);
      final folders = List<Map<String, dynamic>>.from(results[2] as List);
      final recentLinks = List<Map<String, dynamic>>.from(results[3] as List);
      final activeLinks = List<Map<String, dynamic>>.from(results[4] as List);
      final activeFolders = List<Map<String, dynamic>>.from(results[5] as List);
      // final newUsers = List<Map<String, dynamic>>.from(results[6] as List);

      // KPIs
      final totalUsers = users.length;
      final totalLinks = links.length;
      final totalFolders = folders.length;

      final activeSet = <String>{};
      for (final r in activeLinks) {
        final id = (r['user_id'] ?? '').toString();
        if (id.isNotEmpty) activeSet.add(id);
      }
      for (final r in activeFolders) {
        final id = (r['user_id'] ?? '').toString();
        if (id.isNotEmpty) activeSet.add(id);
      }
      final activeUsersToday = activeSet.length;

      // Top sources (by host)
      final hostCounts = <String, int>{};
      for (final l in links) {
        final h = _hostOf(l['url'])
            .replaceFirst('www.', '')
            .toLowerCase();
        if (h.isEmpty) continue;
        hostCounts[h] = (hostCounts[h] ?? 0) + 1;
      }
      final topSources = hostCounts.entries
          .toList()
          ..sort((a, b) => b.value.compareTo(a.value));
      final topSourcesList = topSources.take(7).map((e) => {'label': e.key, 'value': e.value}).toList();

      // Content Insights: System Category Aggregation
      final folderIdToCategory = <int, String>{};
      for (final f in folders) {
        final id = (f['id'] as int);
        // Only use system_category, igore if null
        final cat = f['system_category'] as String?;
        if (cat != null && cat.isNotEmpty) {
          folderIdToCategory[id] = cat;
        }
      }

      final categoryLinkCounts = <String, int>{};
      final categoryUserSets = <String, Set<String>>{};

      for (final l in links) {
        final fid = l['folder_id'];
        if (fid is int && folderIdToCategory.containsKey(fid)) {
          final cat = folderIdToCategory[fid]!;
          
          // Link Count
          categoryLinkCounts[cat] = (categoryLinkCounts[cat] ?? 0) + 1;
          
          // User Count (Unique)
          final uid = (l['user_id'] ?? '').toString();
          if (uid.isNotEmpty) {
            categoryUserSets.putIfAbsent(cat, () => <String>{}).add(uid);
          }
        }
      }

      final sortedCategories = categoryLinkCounts.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));

      // Limit to top 8 + Other if needed, or just show all for the table?
      // User asked for a table, so showing all valid categories is better unless huge.
      // But pie chart needs to be readable. Let's keep top 5 for Chart, but Table shows all (or top 10).
      
      int categorizedSum = 0;
      final insightsList = sortedCategories.map((e) {
        final cat = e.key;
        final count = e.value;
        categorizedSum += count;
        final users = categoryUserSets[cat]?.length ?? 0;
        return {
          'label': cat,
          'value': count,
          'users': users,
        };
      }).toList();

      if (totalLinks > categorizedSum) {
        insightsList.add({
          'label': 'Uncategorized',
          'value': totalLinks - categorizedSum,
          'users': 0,
        });
      }

      // For chart, we might want to aggregate small ones if too many
      // But for now let's pass the full list and let the chart handle/truncate if needed or just show all.
      // _popularFolders will now store this list.
      final popularFoldersList = insightsList;

      // Recent saves
      final recent = recentLinks;





      if (!mounted) return;
      setState(() {
        _totalUsers = totalUsers;
        _totalLinks = totalLinks;
        _totalFolders = totalFolders;
        _activeUsersToday = activeUsersToday;
        _recentSaves = recent;
        _topSources = topSourcesList;
        _popularFolders = popularFoldersList;

        _loading = false;
      });
    } catch (e) {
      AppLogger.error('Load admin data error', error: e, tag: 'Admin');
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load dashboard: $e')),
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _loadAdminData();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _totalUsers == 0) {
       // Only show skeleton if we have no data at all
       return Scaffold(
         body: const _DashboardSkeleton(),
       );
    }
    
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        titleSpacing: 24,
        title: const Text(
          'Admin Dashboard',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [

          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout, color: Colors.white),
            onPressed: () async {
              await ClerkAuth.of(context).signOut();
            },
          ),
        ],
        backgroundColor: Colors.transparent,
        elevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        flexibleSpace: Container(
          decoration: const BoxDecoration(gradient: AppColors.primaryGradient),
          padding: const EdgeInsets.only(top: 16),
        ),
        shape: const Border(
          bottom: BorderSide(color: Colors.white24, width: 0.4),
        ),
      ),
      body: Container(
        color: AppColors.surface,
        child: SafeArea(
          child: _loading
              ? const _DashboardSkeleton()
              : RefreshIndicator(
                  onRefresh: _loadAdminData,
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                    children: [
                      _KpiGrid(
                        cards: [
                          _KpiCardData(
                            title: 'Total Users',
                            value: _totalUsers.toString(),
                            icon: Icons.people,
                          ),
                          _KpiCardData(
                            title: 'Total Links Saved',
                            value: _totalLinks.toString(),
                            icon: Icons.link,
                          ),
                          _KpiCardData(
                            title: 'Total Folders',
                            value: _totalFolders.toString(),
                            icon: Icons.folder,
                          ),
                          _KpiCardData(
                            title: 'Active Users (24h)',
                            value: _activeUsersToday.toString(),
                            icon: Icons.insights,
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      _SectionCard(
                        title: 'Content Insights',
                        subtitle: 'How your community is saving content',
                        child: _ContentInsightsSection(
                          popularFolders: _popularFolders,
                          topSources: _topSources,
                          recentSaves: _recentSaves,
                          totalLinks: _totalLinks,
                          totalUsers: _totalUsers,
                        ),
                      ),
                      const SizedBox(height: 20),
                      const SizedBox(height: 20),
                      const UserGrowthChart(),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

class _KpiCardData {
  final String title;
  final String value;
  final IconData icon;
  const _KpiCardData({
    required this.title,
    required this.value,
    required this.icon,
  });
}

class _KpiGrid extends StatelessWidget {
  final List<_KpiCardData> cards;
  const _KpiGrid({required this.cards});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isTablet = constraints.maxWidth >= 720;
        final columnCount = isTablet ? 4 : 2;
        final spacing = 12.0;
        final cardWidth = (constraints.maxWidth - spacing * (columnCount - 1)) / columnCount;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: cards
              .map(
                (card) => SizedBox(
                  width: cardWidth,
                  height: 100, // Fixed height for consistency
                  child: _KpiCard(card: card),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

class _KpiCard extends StatelessWidget {
  final _KpiCardData card;
  const _KpiCard({required this.card});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      elevation: 0,
      borderRadius: AppShapes.cardRadius,
      child: InkWell(
        borderRadius: AppShapes.cardRadius,
        onTap: () {},
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                height: 48,
                width: 48,
                decoration: BoxDecoration(
                  color: AppColors.iconSurface,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(card.icon, color: AppColors.textPrimary, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        card.title,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.textMuted,
                              fontSize: 12,
                            ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        card.value,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                              fontSize: 20,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;
  const _SectionCard({required this.title, this.subtitle, required this.child});

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: AppColors.card,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textMuted,
                    ),
              ),
            ],
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }
}

class _DashboardSkeleton extends StatelessWidget {
  const _DashboardSkeleton();

  @override
  Widget build(BuildContext context) {
    Widget skeleton({double height = 80, double radius = 16}) {
      return Container(
        height: height,
        decoration: BoxDecoration(
          color: AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      children: [
        Row(
          children: [
            Expanded(child: skeleton(height: 84)),
            const SizedBox(width: 12),
            Expanded(child: skeleton(height: 84)),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: skeleton(height: 84)),
            const SizedBox(width: 12),
            Expanded(child: skeleton(height: 84)),
          ],
        ),
        const SizedBox(height: 20),
        skeleton(height: 320, radius: 20),
        const SizedBox(height: 20),
        skeleton(height: 220, radius: 20),
      ],
    );
  }
}

class _ContentInsightsSection extends StatelessWidget {
  final List<Map<String, dynamic>> popularFolders;
  final List<Map<String, dynamic>> topSources;
  final List<Map<String, dynamic>> recentSaves;
  final int totalLinks;
  final int totalUsers;

  const _ContentInsightsSection({
    required this.popularFolders,
    required this.topSources,
    required this.recentSaves,
    required this.totalLinks,
    required this.totalUsers,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Chart (Donut) with Legend
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 500),
          child: _PieChart(items: popularFolders, showLegend: true),
        ),
        const SizedBox(height: 24),
        
        // 2. Analytics Table
        _InsightsTable(
          items: popularFolders,
          totalLinks: totalLinks,
          totalUsers: totalUsers,
        ),
      ],
    );
  }
}


class _TopSourcesChart extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  const _TopSourcesChart({required this.items});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return _EmptyMetricState(message: 'No top sources yet.');
    }

    final max = items.map((e) => (e['value'] as int)).fold<int>(0, (prev, val) => val > prev ? val : prev);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Top Saved Sources',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        ...items.map((item) {
          final value = (item['value'] as int);
          final ratio = max == 0 ? 0.0 : (value / max).clamp(0.0, 1.0).toDouble();
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: Stack(
                          children: [
                            Container(
                              height: 14,
                              color: const Color(0xFFEAF1F8),
                            ),
                            LayoutBuilder(
                              builder: (context, constraints) {
                                return TweenAnimationBuilder<double>(
                                  duration: const Duration(milliseconds: 400),
                                  curve: Curves.easeOutCubic,
                                  tween: Tween<double>(begin: 0.0, end: ratio),
                                  builder: (context, animated, child) {
                                    return Container(
                                      height: 14,
                                      width: constraints.maxWidth * animated,
                                      decoration: const BoxDecoration(
                                        gradient: AppColors.primaryGradient,
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 48,
                      child: Text(
                        '$value',
                        textAlign: TextAlign.right,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  (item['label'] ?? '').toString(),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

class _RecentSavesList extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  const _RecentSavesList({required this.items});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return _EmptyMetricState(message: 'No recent saves to show.');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Recent Saves',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 400),
          child: ListView.separated(
            shrinkWrap: true,
            physics: const AlwaysScrollableScrollPhysics(),
            itemBuilder: (context, index) {
              final item = items[index];
              final title = (item['title'] ?? item['url'] ?? '').toString();
              final host = _hostOf(item['url']);
              final createdAt = _formatSavedAt(item['created_at'] ?? item['saved_at']);
              return InkWell(
                onTap: () {},
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 36,
                        width: 36,
                        decoration: BoxDecoration(
                          color: AppColors.iconSurface,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.link, size: 20, color: AppColors.textPrimary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    height: 1.3,
                                  ),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (host.isNotEmpty)
                                  Flexible(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: AppColors.iconSurface,
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        host,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                              fontWeight: FontWeight.w500,
                                              color: AppColors.textMuted,
                                            ),
                                      ),
                                    ),
                                  ),
                                if (createdAt.isNotEmpty)
                                  Flexible(
                                    child: Text(
                                      createdAt,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                            color: AppColors.textMuted,
                                          ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.more_horiz, size: 20, color: AppColors.textMuted),
                        tooltip: 'More actions',
                        onPressed: () {},
                        constraints: const BoxConstraints(),
                        padding: EdgeInsets.zero,
                      ),
                    ],
                  ),
                ),
              );
            },
            separatorBuilder: (context, index) => const Divider(
              height: 1,
              indent: 48,
              color: AppColors.divider,
            ),
            itemCount: items.length,
          ),
        ),
      ],
    );
  }
}

class _PieChart extends StatefulWidget {
  final List<Map<String, dynamic>> items;
  final bool showLegend;
  const _PieChart({required this.items, this.showLegend = true});

  @override
  State<_PieChart> createState() => _PieChartState();
}

class _PieChartState extends State<_PieChart> {
  /// Process items to show only top 8 categories and group rest as "Others"
  List<Map<String, dynamic>> _processItems(List<Map<String, dynamic>> items) {
    const maxCategories = 8;
    if (items.length <= maxCategories) return items;
    
    // Sort by value descending
    final sorted = List<Map<String, dynamic>>.from(items)
      ..sort((a, b) => (b['value'] as int).compareTo(a['value'] as int));
    
    // Take top 8
    final topItems = sorted.take(maxCategories).toList();
    
    // Sum remaining as "Others"
    final othersValue = sorted.skip(maxCategories)
        .fold<int>(0, (sum, e) => sum + (e['value'] as int));
    
    final othersUsers = sorted.skip(maxCategories)
        .fold<int>(0, (sum, e) => sum + ((e['users'] ?? 0) as int));
    
    if (othersValue > 0) {
      topItems.add({
        'label': 'Others',
        'value': othersValue,
        'users': othersUsers,
      });
    }
    
    return topItems;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) {
      return const _EmptyMetricState(message: 'No folder distribution data yet.');
    }

    // Process items to limit to top 8 + Others
    final processedItems = _processItems(widget.items);

    // Enhanced color palette with visual hierarchy (8 colors + grey for Others)
    final colors = [
      const Color(0xFF5B6FE6), // Primary - strongest (largest category)
      const Color(0xFF0EA5E9), // Secondary
      const Color(0xFF2DD4BF), // Tertiary
      const Color(0xFF8B5CF6), // Quaternary
      const Color(0xFFFF8F6B), // Quinary
      const Color(0xFFFFC857), // Yellow
      const Color(0xFFEC4899), // Pink
      const Color(0xFF10B981), // Green
      const Color(0xFF9CA3AF), // Neutral grey for "Others"
    ];
    
    final total = processedItems.fold<int>(0, (sum, e) => sum + ((e['value'] ?? 0) as int));
    final semanticsSummary = processedItems
        .map((e) {
          final label = (e['label'] ?? 'Unnamed').toString();
          final value = (e['value'] ?? 0) as int;
          final pct = total == 0 ? 0 : ((value * 100) / total).round();
          return '$label $pct percent';
        })
        .join(', ');

    return Semantics(
      label: 'Popular folder distribution',
      value: semanticsSummary,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth > 520 && widget.showLegend;
          final legend = widget.showLegend ? _buildLegend(processedItems, colors, total, context) : const SizedBox.shrink();
          
          final chartWidget = SizedBox(
            height: 240,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutCubic,
              builder: (context, value, child) {
                return Stack(
                  children: [
                    CustomPaint(
                      painter: _PiePainter(
                        items: processedItems,
                        colors: colors,
                        animationValue: value,
                      ),
                      child: const SizedBox.expand(),
                    ),
                    // Center content showing total saves
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            total.toString(),
                            style: const TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Total Saves',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: AppColors.textMuted,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          );
          
          if (!widget.showLegend) {
            return chartWidget;
          }

          return isWide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: chartWidget),
                    const SizedBox(width: 32),
                    Expanded(
                      flex: 2,
                      child: SingleChildScrollView(
                        child: legend,
                      ),
                    ),
                  ],
                )
              : Column(
                  children: [
                    chartWidget,
                    const SizedBox(height: 16),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        child: legend,
                      ),
                    ),
                  ],
                );
        },
      ),
    );
  }

  Widget _buildLegend(
    List<Map<String, dynamic>> items,
    List<Color> colors,
    int total,
    BuildContext context,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ...List.generate(items.length, (index) {
          final entry = items[index];
          final label = (entry['label'] ?? '').toString();
          final value = (entry['value'] ?? 0) as int;
          final percentage = total == 0 ? 0 : ((value / total) * 100).toStringAsFixed(1);
          final color = colors[index % colors.length];
          
          // Check if this is the "Others" category
          final isOthers = label == 'Others';

          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Color indicator
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(3),
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: 0.3),
                        blurRadius: 3,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Label and percentage
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          label,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: isOthers ? AppColors.textMuted : AppColors.textPrimary,
                                fontWeight: index == 0 ? FontWeight.w600 : FontWeight.w500,
                                fontSize: 13,
                              ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$percentage%',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.textMuted,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}

class _InsightsTable extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  final int totalLinks;
  final int totalUsers;

  const _InsightsTable({
    required this.items,
    required this.totalLinks,
    required this.totalUsers,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Header
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          child: Row(
            children: [
              Expanded(
                flex: 4,
                child: Text('Category', style: _headerStyle),
              ),
              Expanded(
                flex: 3,
                child: Text('Link Share', style: _headerStyle),
              ),
              Expanded(
                flex: 3,
                child: Text('Users', style: _headerStyle, textAlign: TextAlign.end),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: AppColors.divider),
        // Rows
        ...items.map((item) {
          final label = item['label'] as String;
          final linkCount = item['value'] as int;
          final userCount = item['users'] as int;

          final linkSharePct = totalLinks > 0 ? ((linkCount / totalLinks) * 100).round() : 0;
          final userSharePct = totalUsers > 0 ? ((userCount / totalUsers) * 100).round() : 0;

          return Container(
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.divider, width: 0.5)),
            ),
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Text(
                    label, 
                    style: const TextStyle(fontWeight: FontWeight.w500, color: AppColors.textPrimary)
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    '$linkSharePct% ($linkCount)',
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    '$userSharePct% ($userCount)',
                    style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  static const _headerStyle = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: AppColors.textMuted,
    letterSpacing: 0.5,
  );
}


class _PiePainter extends CustomPainter {
  final List<Map<String, dynamic>> items;
  final List<Color> colors;
  final double animationValue;

  _PiePainter({
    required this.items,
    required this.colors,
    required this.animationValue,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final total = items.fold<int>(0, (sum, e) => sum + ((e['value'] ?? 0) as int));
    if (total == 0) return;
    
    final dim = size.shortestSide;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = dim / 2.2;
    const sliceGap = 0.02; // Small gap between slices (in radians)

    double startAngle = -math.pi / 2;
    for (int i = 0; i < items.length; i++) {
      final value = (items[i]['value'] ?? 0) as int;
      final sweep = total == 0 ? 0.0 : (value / total) * 2 * math.pi * animationValue;
      
      // Apply gap between slices (except for very small slices)
      final actualSweep = sweep > sliceGap * 2 ? sweep - sliceGap : sweep;
      
      final paint = Paint()
        ..color = colors[i % colors.length]
        ..style = PaintingStyle.fill;
      
      // Emphasize the largest category (first item) with subtle shadow
      if (i == 0 && animationValue > 0.5) {
        final shadowPaint = Paint()
          ..color = colors[0].withValues(alpha: 0.4)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius + 2),
          startAngle,
          actualSweep,
          true,
          shadowPaint,
        );
      }
      
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        actualSweep,
        true,
        paint,
      );
      startAngle += sweep;
    }

    // Draw transparent hole in center for content visibility
    final holePaint = Paint()
      ..color = AppColors.card // Use card background color
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius * 0.55, holePaint);
  }

  @override
  bool shouldRepaint(covariant _PiePainter oldDelegate) {
    return oldDelegate.items != items || oldDelegate.animationValue != animationValue;
  }
}

class _EmptyMetricState extends StatelessWidget {
  final String message;
  const _EmptyMetricState({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.surfaceAlt,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, color: AppColors.textMuted),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}

String _condensedDate(dynamic dateString) {
  if (dateString == null) return '';
  final String input = dateString.toString();
  if (input.length >= 10) {
    return '${input.substring(5, 7)}/${input.substring(8, 10)}';
  }
  return input;
}


class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  List<Map<String, dynamic>> _folders = [];
  final TextEditingController _textFieldController = TextEditingController();
  String? _sharedUrl;
  bool _isFromShare = false;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  String? _sharedCaption;
  String? _currentFolderFilter; // "all" or specific folder id
  final _sharedDataManager = SharedDataManager();
  bool _hasCheckedPendingShare = false; // Prevents duplicate checks
  int _foldersLoadAttempts = 0;

  // Search State
  List<Map<String, dynamic>> _matchedFolders = [];
  List<Map<String, dynamic>> _matchedLinks = [];
  bool _isSearching = false;
  Timer? _debounce;
  
  Future<String?> _getMappedUserId() async {
    final clerkUser = ClerkAuth.of(context).user;
    if (clerkUser == null) return null;
    try {
      final result = await supabase
          .from('user_mapping')
          .select('supabase_user_id')
          .eq('clerk_user_id', clerkUser.id)
          .maybeSingle();
      final mapped = result != null ? result['supabase_user_id'] as String? : null;
      return mapped ?? clerkUser.id;
    } catch (_) {
      return clerkUser.id;
    }
  }

  Future<List<String>> _getUserIdCandidates() async {
    final clerkUser = ClerkAuth.of(context).user;
    if (clerkUser == null) return [];
    final mapped = await _getMappedUserId();
    final ids = <String>{};
    if (mapped != null) ids.add(mapped);
    ids.add(clerkUser.id); // include clerk id for backward compatibility
    return ids.toList();
  }

  @override
  void initState() {
    super.initState();
    _refreshFolders();
    WidgetsBinding.instance.addObserver(this);
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    
    // Check for pending share AFTER authentication is ready
    // Reduced delay for faster responsiveness
    if (!_hasCheckedPendingShare) {
      _hasCheckedPendingShare = true;
      Future.delayed(const Duration(milliseconds: 150), () {
        if (mounted) {
          _checkForPendingShare();
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.removeListener(_onSearchChanged);
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearchChanged() {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) {
        setState(() {
          _query = _searchController.text.trim();
        });
        _performSearch(_query);
      }
    });
  }

  Future<void> _performSearch(String query) async {
    if (query.isEmpty) {
      if (mounted) setState(() {
        _matchedFolders = [];
        _matchedLinks = [];
        _isSearching = false;
      });
      return;
    }

    if (mounted) setState(() => _isSearching = true);

    try {
      final mappedUserId = await _getMappedUserId();
      if (mappedUserId == null) return;

      // 1. Search Folders (Database-driven)
      final foldersData = await supabase
          .from('folders')
          .select('id, name, created_at, system_category, saved_links!inner(id)')
          .ilike('name', '%$query%')
          .eq('user_id', mappedUserId)
          .limit(20);
      
      // 2. Search Links (Database-driven, global scope)
      final linksData = await supabase
          .from('saved_links')
          .select('id, title, url, folder_id, created_at')
          .ilike('title', '%$query%')
          .eq('user_id', mappedUserId)
          .limit(50);

      if (mounted) {
        setState(() {
          _matchedFolders = List<Map<String, dynamic>>.from(foldersData);
          _matchedLinks = List<Map<String, dynamic>>.from(linksData);
          _isSearching = false;
        });
      }
    } catch (e) {
      AppLogger.error('Search error', error: e, tag: 'Search');
      if (mounted) setState(() => _isSearching = false);
    }
  }

  void _checkForPendingShare() {
    AppLogger.debug('Checking for pending share', 'HomePage');
    final pending = _sharedDataManager.pendingData;
    if (pending != null && mounted) {
      final (url, caption) = pending;
      if (url != null) {
        // Brief delay to ensure UI is ready
        Future.delayed(const Duration(milliseconds: 200), () {
           if (!mounted) return;
           AppLogger.info('Showing Save Dialog from pending share', 'HomePage');
           // Pass data directly to dialog instead of relying on state
           _showSaveLinkDialog(url: url, caption: caption);
           
           // Clear data
           _sharedDataManager.clearSharedData();
           AppLogger.debug('Cleared SharedDataManager', 'HomePage');
        });
      } else {
        AppLogger.debug('URL is null, not showing dialog', 'HomePage');
      }
    } else {
      AppLogger.debug('No pending share data', 'HomePage');
    }
  }

  Future<void> _showSaveLinkDialog({String? url, String? caption}) async {
    AppLogger.debug('Save link dialog requested', 'Dialog');
    
    if (url == null) {
      AppLogger.debug('URL is null, returning without showing dialog', 'Dialog');
      return;
    }
    if (!mounted) {
      AppLogger.debug('Widget not mounted, returning', 'Dialog');
      return;
    }

    _refreshFolders();
    if (!mounted) return;

    await showDialog(
      context: context,
      useRootNavigator: true, 
      barrierDismissible: false,
      barrierColor: Colors.black54,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text(" Save Link"),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(dialogContext).size.height * 0.75,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  url,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              const SizedBox(height: 16),
              if ((caption ?? '').trim().isNotEmpty) ...[
                const Text("Caption:", style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.grey[100],
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    caption!,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              
              const Text("Suggestions:", style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              FutureBuilder<List<FolderSuggestion>>(
                future: () async {
                  if (url == null) return <FolderSuggestion>[];

                  // 1. Fetch AI Suggestions
                  var promptText = caption ?? '';
                  if (promptText.trim().isEmpty) {
                     try {
                        final meta = await MetadataService.fetchMetadata(_ensureHttpScheme(url));
                        promptText = meta.title ?? '';
                     } catch (e) {
                        AppLogger.error('Error fetching metadata for AI fallback', error: e, tag: 'AI');
                     }
                  }

                  if (promptText.trim().isEmpty) return <FolderSuggestion>[];

                  final aiSuggestions = await SuggestionService.fetchAiSuggestions(promptText);
                  
                  final suggestions = <FolderSuggestion>[];
                  for (final name in aiSuggestions) {
                    final normalizedName = name.trim().toLowerCase();
                    final existing = _folders.firstWhere(
                      (f) => (f['name'] as String).trim().toLowerCase() == normalizedName,
                      orElse: () => {},
                    );
                    
                    suggestions.add(FolderSuggestion(
                      name: existing.isNotEmpty ? existing['name'] : name,
                      isExisting: existing.isNotEmpty,
                      reason: existing.isNotEmpty ? 'Deep match' : 'AI Recommendation',
                    ));
                  }
                  return suggestions;
                }(),
                builder: (context, snapshot) {
                   if (!snapshot.hasData || snapshot.data!.isEmpty) {
                     return const SizedBox.shrink(); 
                   }
                   final suggestions = snapshot.data!;

                   AppLogger.debug('Rendering AI suggestions in UI: ${suggestions.map((e) => e.name).toList()}', 'AI');
                   return Column(
                     crossAxisAlignment: CrossAxisAlignment.start,
                     children: [
                       const Text("Recommended:", style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF6E8EF5))),
                       const SizedBox(height: 8),
                       Wrap(
                         spacing: 8,
                         runSpacing: 8,
                         children: suggestions.map((suggestion) {
                           return ActionChip(
                               avatar: Icon(
                                 suggestion.isExisting ? Icons.folder : Icons.auto_awesome,
                                 size: 16,
                                 color: suggestion.isExisting ? const Color(0xFF6EC1FF) : const Color(0xFFFFC107)
                               ),
                               label: Text(suggestion.name),
                               tooltip: suggestion.reason,
                               backgroundColor: Colors.blue.withOpacity(0.05),
                               side: BorderSide.none,
                               onPressed: () async {
                                   int targetFolderId;
                                   if (suggestion.isExisting) {
                                     final normalized = suggestion.name.trim().toLowerCase();
                                     final folder = _folders.firstWhere(
                                       (f) => (f['name'] as String).trim().toLowerCase() == normalized,
                                       orElse: () => <String, dynamic>{},
                                     );
                                     if (folder.isEmpty) return;
                                     targetFolderId = folder['id'];
                                   } else {
                                     final mappedUserId = await _getMappedUserId();
                                     if (mappedUserId == null) return;
                                     try {
                                        final newFolder = await supabase
                                         .from('folders')
                                         .insert({'name': suggestion.name, 'user_id': mappedUserId})
                                         .select()
                                         .single();
                                        targetFolderId = newFolder['id'];
                                     } catch (e) {
                                        AppLogger.error('Error auto-creating suggestion', error: e, tag: 'AI');
                                        return;
                                     }
                                   }
                                   Navigator.pop(context);
                                   _showEditTitleAndSaveDialog(folderId: targetFolderId, url: url, initialCaption: caption);
                               },
                            );
                         }).toList(),
                       ),
                       const SizedBox(height: 16),
                       const Divider(), 
                       const SizedBox(height: 8),
                     ],
                   );
                },
              ),
              
              ListTile(
                leading: const Icon(Icons.create_new_folder, color: Color(0xFF8D6E63)),
                title: const Text("Create New Folder", style: TextStyle(fontWeight: FontWeight.w600)),
                tileColor: Colors.blue.withOpacity(0.05),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                onTap: () {
                  Navigator.pop(context);
                  _showCreateFolderWhileSharingDialog(url: url, caption: caption);
                },
              ),
              const SizedBox(height: 16),
              const Text("All Folders:", style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              FutureBuilder<List<Map<String, dynamic>>>(
                future: () async {
                  try {
                    final mappedUserId = await _getMappedUserId();
                    if (mappedUserId == null) return <Map<String, dynamic>>[];
                    
                    final idCandidates = await _getUserIdCandidates();
                    final data = await supabase
                        .from('folders')
                        .select()
                        .inFilter('user_id', idCandidates);
                        
                    final list = List<Map<String, dynamic>>.from(data);
                    list.sort((a, b) {
                      final at = _parseCreatedAtFlexible(a['created_at']) ?? DateTime.fromMillisecondsSinceEpoch(0);
                      final bt = _parseCreatedAtFlexible(b['created_at']) ?? DateTime.fromMillisecondsSinceEpoch(0);
                      return bt.compareTo(at);
                    });
                    return list;
                  } catch (e) {
                    AppLogger.error('Error fetching folders in dialog', error: e, tag: 'Folders');
                    return <Map<String, dynamic>>[];
                  }
                }(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                     return const Center(child: Padding(padding: EdgeInsets.all(8.0), child: CircularProgressIndicator()));
                  }
                  
                  final folders = snapshot.data ?? [];
                  
                  if (folders.isEmpty) {
                    return Column(
                      children: const [
                        Text("No folders found yet.", style: TextStyle(color: Colors.grey)),
                        SizedBox(height: 8),
                        Text("Tip: Create a folder to save your link into.", style: TextStyle(fontSize: 12, color: Colors.black54)),
                      ],
                    );
                  }

                  return SizedBox(
                    height: 360,
                    child: SingleChildScrollView(
                      child: Column(
                        children: folders.map((folder) {
                          return ListTile(
                            leading: const Icon(Icons.folder, color: Color(0xFF6EC1FF)),
                            title: Text(folder['name']),
                            onTap: () async {
                              Navigator.pop(context);
                              _showEditTitleAndSaveDialog(folderId: folder['id'], url: url, initialCaption: caption);
                            },
                          );
                        }).toList(),
                      ),
                    ),
                  );
                },
              ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              child: const Text("CANCEL"),
              onPressed: () async {
                Navigator.pop(context);
                _sharedUrl = null;
                _sharedCaption = null;
                _isFromShare = false;
                try {
                  const MethodChannel('share_receiver').invokeMethod('clearSharedText');
                } catch (_) {}
              },
            ),
          ],
        );
      },
    );
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshFolders(); // Refresh folders when app resumes
      _checkForPendingShare(); // Check for pending shares on resume
    }
  }



  Future<void> _refreshFolders() async {
    try {
      final mappedUserId = await _getMappedUserId();
      if (mappedUserId == null) {
        AppLogger.warning('No Clerk user found when fetching folders', 'Folders');
        _scheduleFoldersRetry();
        return;
      }
      
      final idCandidates = await _getUserIdCandidates();
      AppLogger.debug('Fetching folders for ${idCandidates.length} user id(s)', 'Folders');
      final data = await supabase
          .from('folders')
          .select()
          .inFilter('user_id', idCandidates);
      AppLogger.debug('Folders fetched: ${(data as List).length} items', 'Folders');
      
      if (mounted) {
        setState(() {
          final list = List<Map<String, dynamic>>.from(data);
          list.sort((a, b) {
            final at = _parseCreatedAtFlexible(a['created_at']) ?? DateTime.fromMillisecondsSinceEpoch(0);
            final bt = _parseCreatedAtFlexible(b['created_at']) ?? DateTime.fromMillisecondsSinceEpoch(0);
            return bt.compareTo(at);
          });
          _folders = list;
        });
      }

      if (_folders.isEmpty && _foldersLoadAttempts < 5) {
        // Retry briefly in case auth/session or network lag
        _scheduleFoldersRetry();
      } else {
        _foldersLoadAttempts = 0;
      }
    } catch (e) {
      AppLogger.error('Error fetching folders', error: e, tag: 'Folders');
      _scheduleFoldersRetry();
    }
  }

  void _scheduleFoldersRetry() {
    if (!mounted) return;
    if (_foldersLoadAttempts >= 5) return;
    _foldersLoadAttempts++;
    Future<void>.delayed(Duration(milliseconds: 400 * _foldersLoadAttempts), () {
      if (mounted) _refreshFolders();
    });
  }

  Future<void> _showAddFolderDialog() async {
    _textFieldController.clear();
    String? selectedIconKey;

    return showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('Add a new folder'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                        controller: _textFieldController,
                        decoration: const InputDecoration(hintText: "Folder Name")
                    ),
                    const SizedBox(height: 16),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text("Select Icon", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    ),
                    const SizedBox(height: 8),
                    IconPicker(
                      initialIconKey: selectedIconKey,
                      onIconSelected: (key) {
                        setState(() {
                          selectedIconKey = key;
                        });
                      },
                    ),
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                    child: const Text('CANCEL'),
                    onPressed: () => Navigator.pop(context)),
                TextButton(
                  child: const Text('ADD'),
                  onPressed: () async {
                    final folderName = _textFieldController.text.trim();
                    
                    // Validate folder name
                    final validationError = Validators.validateFolderName(folderName);
                    if (validationError != null) {
                      ErrorHandler.showWarning(context, validationError);
                      return;
                    }
                    
                    final mappedUserId = await _getMappedUserId();
                    if (mappedUserId == null) {
                      ErrorHandler.handleError(context, null, customMessage: 'User not logged in');
                      return;
                    }

                    try {
                      AppLogger.info('Creating folder: $folderName', 'Folder');
                      await supabase
                          .from('folders')
                          .insert({
                            'name': folderName, 
                            'user_id': mappedUserId,
                            'icon_key': selectedIconKey,
                          });
                      
                      if (!context.mounted) return;
                      Navigator.pop(context);
                      ErrorHandler.showSuccess(context, 'Folder "$folderName" created');
                      _refreshFolders();
                    } catch (e) {
                      AppLogger.error('Failed to create folder', error: e, tag: 'Folder');
                      if (!context.mounted) return;
                      ErrorHandler.handleError(context, e, customMessage: 'Failed to create folder');
                    }
                  },
                ),
              ],
            );
          }
        );
      },
    );
  }

  Future<void> _showEditFolderDialog(Map<String, dynamic> folder) async {
    _textFieldController.text = folder['name'] ?? '';
    String? selectedIconKey = folder['icon_key'] as String?;

    return showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('Edit Folder', style: TextStyle(fontWeight: FontWeight.bold)),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                     TextField(
                        controller: _textFieldController,
                        decoration: const InputDecoration(
                          hintText: "Folder Name",
                          labelText: "Name",
                          border: OutlineInputBorder(),
                        )
                    ),
                    const SizedBox(height: 16),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text("Select Icon", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    ),
                    const SizedBox(height: 8),
                    IconPicker(
                      initialIconKey: selectedIconKey,
                      onIconSelected: (key) {
                        setState(() {
                          selectedIconKey = key;
                        });
                      },
                    ),
                  ],
                ),
              ),
              actions: <Widget>[
                TextButton(
                    child: const Text('CANCEL'),
                    onPressed: () => Navigator.pop(context)),
                TextButton(
                  child: const Text('SAVE'),
                  onPressed: () async {
                    final folderName = _textFieldController.text.trim();
                    
                    // Validate folder name
                    final validationError = Validators.validateFolderName(folderName);
                    if (validationError != null) {
                      ErrorHandler.showWarning(context, validationError);
                      return;
                    }
                    
                    try {
                      AppLogger.info('Updating folder: ${folder['id']}', 'Folder');
                      await supabase
                          .from('folders')
                          .update({
                            'name': folderName, 
                            'icon_key': selectedIconKey,
                          })
                          .eq('id', folder['id']); 
                      
                      if (!context.mounted) return;
                      Navigator.pop(context);
                      ErrorHandler.showSuccess(context, 'Folder updated');
                      _refreshFolders();
                    } catch (e) {
                      AppLogger.error('Failed to update folder', error: e, tag: 'Folder');
                      if (!context.mounted) return;
                      ErrorHandler.handleError(context, e, customMessage: 'Failed to update folder');
                    }
                  },
                ),
              ],
            );
          }
        );
      },
    );
  }

  Future<void> _showAddLinkDialog() async {
    final TextEditingController urlController = TextEditingController();
    final TextEditingController folderController = TextEditingController();
    
    return showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Add a new link'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: urlController,
                decoration: const InputDecoration(
                  hintText: "Enter URL",
                  labelText: "URL",
                ),
                keyboardType: TextInputType.url,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: folderController,
                decoration: const InputDecoration(
                  hintText: "Enter folder name",
                  labelText: "Folder Name",
                ),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
                child: const Text('CANCEL'),
                onPressed: () => Navigator.pop(context)),
            TextButton(
              child: const Text('ADD'),
              onPressed: () async {
                final url = urlController.text.trim();
                final folderName = folderController.text.trim();
                final mappedUserId = await _getMappedUserId();

                if (url.isNotEmpty && folderName.isNotEmpty && mappedUserId != null) {
                  try {
                    // First, find or create the folder
                    var folderResult = await supabase
                        .from('folders')
                        .select('id')
                        .eq('name', folderName)
                        .eq('user_id', mappedUserId)
                        .maybeSingle();
                    
                    int folderId;
                    if (folderResult == null) {
                      // Create new folder
                      final newFolder = await supabase
                          .from('folders')
                          .insert({'name': folderName, 'user_id': mappedUserId})
                          .select()
                          .single();
                      folderId = newFolder['id'];
                    } else {
                      folderId = folderResult['id'];
                    }
                    
                    // Save the link
                    await _saveLinkToFolder(folderId, url);
                    Navigator.pop(context);
                    _refreshFolders();
                  } catch (e) {
                    AppLogger.error('Error adding link', error: e, tag: 'Links');
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Error adding link: $e')),
                    );
                  }
                }
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _saveLinkToFolder(int folderId, String url, {String? overrideTitle}) async {
    try {
      final mappedUserId = await _getMappedUserId();
      if (mappedUserId == null) return;

      final formattedUrl = _ensureHttpScheme(url);
      final metadata = await _fetchUrlMetadata(formattedUrl);
      final resolvedTitle = (overrideTitle != null && overrideTitle.trim().isNotEmpty)
          ? overrideTitle.trim()
          : metadata['title'];

      AppLogger.info('Saving link to folder $folderId', 'Links');
      await supabase.from('saved_links').insert({
        'user_id': mappedUserId,
        'url': formattedUrl,
        'title': resolvedTitle,
        'folder_id': folderId,
      });

      if (mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          useRootNavigator: true,
          builder: (BuildContext dialogContext) {
            return Center(
              child: Material(
                type: MaterialType.transparency,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
                  margin: const EdgeInsets.symmetric(horizontal: 40),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.85),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.check_circle_outline, color: Colors.greenAccent, size: 56),
                      const SizedBox(height: 16),
                      const Text(
                        'Your video has been saved successfully!',
                        style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
        
        await Future.delayed(const Duration(milliseconds: 1500));
        
        if (mounted) {
          Navigator.of(context, rootNavigator: true).pop();
        }
      }
    } catch (e) {
      AppLogger.error('Error saving link', error: e, tag: 'Links');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Error saving link')),
      );
    }
  }

  Future<void> _showDeleteFolderDialog(int folderId, String folderName) async {
    return showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Delete Folder'),
          content: Text(
              'Are you sure you want to delete "$folderName"? This will also delete all links inside it.'),
          actions: [
            TextButton(
                child: const Text('CANCEL'),
                onPressed: () => Navigator.pop(context)),
            TextButton(
              child: const Text('DELETE', style: TextStyle(color: Colors.red)),
              onPressed: () async {
                try {
                  await supabase.from('folders').delete().eq('id', folderId);
                  Navigator.pop(context);
                  _refreshFolders();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text('Folder deleted!'),
                          duration: Duration(seconds: 2)),
                    );
                  }
                } catch (e) {
                  AppLogger.error('Error deleting folder', error: e, tag: 'Folders');
                }
              },
            ),
          ],
        );
      },
    );
  }


  void _closeApp() {
    SystemNavigator.pop();
  }

  Future<void> _showCreateFolderWhileSharingDialog({required String url, String? caption}) async {
    final TextEditingController folderNameController = TextEditingController();

    return showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Create New Folder'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
              TextField(
                controller: folderNameController,
                decoration: const InputDecoration(
                  hintText: "Folder Name",
                  border: OutlineInputBorder(),
                ),
                autofocus: true,
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.grey[100],
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Link to save: $url',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              ],
            ),
          ),
          actions: [
            TextButton(
              child: const Text('CANCEL'),
              onPressed: () {
                Navigator.pop(context);
                _showSaveLinkDialog(url: url, caption: caption); // Return to previous dialog
              },
            ),
            TextButton(
              child: const Text('CREATE & CONTINUE'),
              onPressed: () async {
                final folderName = folderNameController.text.trim();
                final mappedUserId = await _getMappedUserId();
                if (folderName.isNotEmpty && mappedUserId != null) {
                  try {
                    final newFolder = await supabase
                        .from('folders')
                        .insert({'name': folderName, 'user_id': mappedUserId})
                        .select()
                        .single();

                    final newFolderId = newFolder['id'];

                    Navigator.pop(context);
                    _showEditTitleAndSaveDialog(folderId: newFolderId, url: url, initialCaption: caption);
                  } catch (e) {
                    AppLogger.error('Error creating folder', error: e, tag: 'Folders');
                  }
                }
              },
            ),
          ],
        );
      },
    );
  }

  Future<void> _showEditTitleAndSaveDialog({
    required int folderId,
    required String url,
    required String? initialCaption,
  }) async {
    final TextEditingController titleController = TextEditingController(text: initialCaption ?? '');
    bool isLoadingMetadata = true;

    await showDialog(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
            if (isLoadingMetadata) {
              isLoadingMetadata = false;
              _fetchUrlMetadata(_ensureHttpScheme(url)).then((metadata) {
                if (context.mounted) {
                  setState(() {
                    if (titleController.text.isEmpty || titleController.text == (initialCaption ?? '')) {
                      titleController.text = metadata['title'] ?? titleController.text;
                    }
                  });
                }
              }).catchError((_) {});
            }

            return AlertDialog(
              title: const Text('Edit Title', style: TextStyle(fontWeight: FontWeight.bold)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                   Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.grey[100],
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(url, style: const TextStyle(fontSize: 12, color: Colors.black54), maxLines: 2, overflow: TextOverflow.ellipsis),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: titleController,
                    decoration: const InputDecoration(
                      labelText: 'Title',
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 3,
                    minLines: 1,
                    autofocus: true,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    _sharedUrl = null;
                    _sharedCaption = null;
                    _isFromShare = false;
                    try { const MethodChannel('share_receiver').invokeMethod('clearSharedText'); } catch (_) {}
                    SystemNavigator.pop();
                  },
                  child: const Text('CANCEL'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    Navigator.pop(dialogContext);
                    await _saveLinkToFolder(folderId, url, overrideTitle: titleController.text.trim());
                    _sharedUrl = null;
                    _sharedCaption = null;
                    _isFromShare = false;
                    try { const MethodChannel('share_receiver').invokeMethod('clearSharedText'); } catch (_) {}
                    SystemNavigator.pop();
                  },
                  child: const Text('SAVE'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _ensureHttpScheme(String url) {
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    if (url.startsWith('www.')) return 'https://$url';
    return 'https://$url';
  }

  /// Extracts the first URL from the text and treats the rest as caption.
  /// Returns a Dart record (url, caption).
  (String?, String?) _extractUrlAndCaption(String text) {
    try {
      // Regex to find URLs, including those starting with www.
      final RegExp urlRegex = RegExp(
        r'((https?:\/\/)|(www\.))[^\s]+',
        caseSensitive: false,
      );
      final match = urlRegex.firstMatch(text);
      if (match == null) return (null, null);
      final url = match.group(0);
      if (url == null) return (null, null);
      final caption = (text.replaceFirst(url, '').trim());
      return (url, caption.isEmpty ? null : caption);
    } catch (_) {
      return (null, null);
    }
  }

  Future<Map<String, String?>> _fetchUrlMetadata(String url) async {
    try {
      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final document = html_parser.parse(response.body);
        final titleTag = document.querySelector('title');
        final ogTitle = document
            .querySelector('meta[property="og:title"]')
            ?.attributes['content'];
        final metaTitle = document
            .querySelector('meta[name="title"]')
            ?.attributes['content'];
        final resolvedTitle =
        (ogTitle ?? metaTitle ?? titleTag?.text ?? '').trim();

        String? favicon = document
            .querySelector('link[rel~="shortcut"][rel~="icon"]')
            ?.attributes['href'] ??
            document.querySelector('link[rel~="icon"]')?.attributes['href'] ??
            '/favicon.ico';

        favicon = _resolveUrl(url, favicon);

        return {
          'title': resolvedTitle.isEmpty ? null : resolvedTitle,
          'favicon': favicon,
        };
      }
    } catch (_) {}
    final uri = Uri.tryParse(url);
    final hostTitle = uri?.host ?? url;
    final favicon = _resolveUrl(url, '/favicon.ico');
    return {'title': hostTitle, 'favicon': favicon};
  }

  String _resolveUrl(String baseUrl, String? href) {
    if (href == null || href.isEmpty) return baseUrl;
    try {
      final base = Uri.parse(baseUrl);
      final resolved = Uri.parse(href);
      final uri = resolved.hasScheme ? resolved : base.resolveUri(resolved);
      return uri.toString();
    } catch (_) {
      return href;
    }
  }

  Future<String?> _getClerkToken() async {
    try {
      final auth = ClerkAuth.of(context);
      final session = auth.session;
      if (session == null) return null;
      
      // Use the user ID directly since we can't access the token
      // We'll pass the user ID to a simpler approach
      return auth.user?.id;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isFromShare && _sharedUrl != null) {
      return Scaffold(
        backgroundColor: Colors.black.withOpacity(0.5),
        body: const Center(
          child: SizedBox(
            width: 48,
            height: 48,
            child: CircularProgressIndicator(),
          ),
        ),
      );
    }

      if (_query.isNotEmpty) {
      return Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          toolbarHeight: 0, // Hide default AppBar space since we have custom header
          systemOverlayStyle: SystemUiOverlayStyle.light,
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: AppColors.primaryGradient,
          ),
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                // Custom AppBar / Search Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Row(
                    children: [
                      // Search Bar
                      Expanded(
                        child: Container(
                          height: 48,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(24),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.1),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: TextField(
                            controller: _searchController,
                            style: const TextStyle(color: Colors.black87),
                            decoration: InputDecoration(
                              hintText: 'Search...',
                              hintStyle: const TextStyle(color: Colors.black38),
                              prefixIcon: const Icon(Icons.search, color: Colors.black38),
                              suffixIcon: IconButton(
                                icon: const Icon(Icons.close, color: Colors.black38),
                                onPressed: () {
                                  _searchController.clear();
                                  FocusScope.of(context).unfocus();
                                },
                              ),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                
                // Results Body
                Expanded(
                  child: _isSearching
                      ? const Center(child: CircularProgressIndicator(color: Colors.white))
                      : Container(
                          width: double.infinity,
                          decoration: const BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.only(
                              topLeft: Radius.circular(24),
                              topRight: Radius.circular(24),
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(24),
                              topRight: Radius.circular(24),
                            ),
                            child: ListView(
                              padding: const EdgeInsets.all(16),
                              children: [
                                // 1. FOLDERS SECTION
                                if (_matchedFolders.isNotEmpty) ...[
                                  const Padding(
                                    padding: EdgeInsets.only(bottom: 12),
                                    child: Text('FOLDERS', style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.textMuted,
                                      fontSize: 12,
                                      letterSpacing: 1.0,
                                    )),
                                  ),
                                  ..._matchedFolders.map((folder) => Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Material(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(12),
                                      child: ListTile(
                                        leading: const Icon(Icons.folder, color: Color(0xFF6E8EF5), size: 28),
                                        title: Text(folder['name'], style: const TextStyle(fontWeight: FontWeight.w600)),
                                        trailing: const Icon(Icons.chevron_right, color: Colors.black26),
                                        dense: true,
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                        onTap: () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => FolderViewPage(
                                                folderId: folder['id'],
                                                folderName: folder['name'],
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  )),
                                  const SizedBox(height: 24),
                                ],

                                // 2. LINKS SECTION
                                if (_matchedLinks.isNotEmpty) ...[
                                  const Padding(
                                    padding: EdgeInsets.only(bottom: 12),
                                    child: Text('SAVED LINKS', style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.textMuted,
                                      fontSize: 12,
                                      letterSpacing: 1.0,
                                    )),
                                  ),
                                  ..._matchedLinks.map((link) => Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Material(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(12),
                                      child: ListTile(
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                                        leading: Container(
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: Colors.grey[100],
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: const Icon(Icons.link, color: Colors.black45), 
                                        ),
                                        title: Text(
                                          link['title'] ?? link['url'],
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w500,
                                            height: 1.2,
                                          ),
                                        ),
                                        dense: true,
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                        onTap: () async {
                                          try {
                                            final uri = Uri.parse(link['url']);
                                            if (await canLaunchUrl(uri)) {
                                              await launchUrl(uri, mode: LaunchMode.externalApplication);
                                            }
                                          } catch (e) {
                                            AppLogger.error('Error launching URL', error: e, tag: 'Links');
                                          }
                                        },
                                      ),
                                    ),
                                  )),
                                ] else if (_matchedFolders.isEmpty) ...[
                                  // No results state
                                  const Padding(
                                    padding: EdgeInsets.only(top: 48),
                                    child: Center(
                                      child: Column(
                                        children: [
                                          Icon(Icons.search_off, size: 48, color: Colors.black26),
                                          SizedBox(height: 16),
                                          Text('No results found', 
                                            style: TextStyle(color: Colors.black45, fontWeight: FontWeight.w500)
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                ],
                              ],
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    
    // Default Home View (Grid)
    
  final filtered = _folders; // No local filtering
  
  return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('My Saved Folders', style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white)),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout, color: Colors.white),
            onPressed: () async {
              await ClerkAuth.of(context).signOut();
            },
          ),
        ],
        backgroundColor: Colors.transparent,
        flexibleSpace: Container(decoration: const BoxDecoration(gradient: AppColors.primaryGradient)),
      ),
      body: Container(
        color: AppColors.surface,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _query = v.trim()),
                  decoration: InputDecoration(
                    hintText: 'Search folders...',
                    filled: true,
                    fillColor: Colors.white,
                    prefixIcon: const Icon(Icons.search, color: Colors.black54),
                    hintStyle: const TextStyle(color: Colors.black54),
                    contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: const BorderSide(color: Colors.black12),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: const BorderSide(color: Colors.black12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: BorderSide(color: buildColorScheme(Brightness.light).primary),
                    ),
                  ),
                  style: const TextStyle(color: AppColors.textPrimary),
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? const _EmptyState()
                    : GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                        childAspectRatio: 1.0,
                  ),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final folder = filtered[index];
                    return OpenContainer(
                      openColor: Colors.white,
                      closedColor: Colors.white,
                      closedElevation: 0,
                      openElevation: 0,
                      transitionType: ContainerTransitionType.fadeThrough,
                      closedBuilder: (context, open) {
                    return _FolderCard(
                          name: folder['name'],
                          iconKey: folder['icon_key'] as String?,
                          onEdit: () => _showEditFolderDialog(folder),
                          onDelete: () => _showDeleteFolderDialog(
                              folder['id'], folder['name']),
                          onOpen: open,
                        );
                      },
                      openBuilder: (context, _) => FolderViewPage(
                        folderId: folder['id'],
                        folderName: folder['name'],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          FloatingActionButton.extended(
            onPressed: _showAddLinkDialog,
            label: const Text('Add Link'),
            icon: const Icon(Icons.link),
            backgroundColor: const Color(0xFF4CAF50),
            foregroundColor: Colors.white,
          ),
          const SizedBox(height: 16),
          FloatingActionButton.extended(
            onPressed: _showAddFolderDialog,
            label: const Text('Add Folder'),
            icon: const Icon(Icons.add),
            backgroundColor: const Color(0xFF6E8EF5),
            foregroundColor: Colors.white,
          ),
        ],
      ),
    );
  }
}

class _FolderCard extends StatelessWidget {
  final String name;
  final String? iconKey;
  final VoidCallback onDelete;
  final VoidCallback onEdit;
  final VoidCallback onOpen;

  const _FolderCard(
      {required this.name, this.iconKey, required this.onDelete, required this.onEdit, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    // Resolve icon
    final iconData = (iconKey != null && kFolderIcons.containsKey(iconKey)) 
        ? kFolderIcons[iconKey]! 
        : Icons.folder_open;

    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(16),
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: AppColors.card,
          boxShadow: AppColors.softShadow,
        ),
        child: Padding(
          padding: const EdgeInsets.all(14.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.all(10),
                    child: Icon(iconData, color: Colors.white),
                  ),
                  const Spacer(),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert, color: Colors.black38),
                    onSelected: (value) {
                      if (value == 'edit') onEdit();
                      if (value == 'delete') onDelete();
                    },
                    itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                      const PopupMenuItem<String>(
                        value: 'edit',
                        child: Row(
                          children: [
                            Icon(Icons.edit, size: 20, color: Colors.black54),
                            SizedBox(width: 8),
                            Text('Edit'),
                          ],
                        ),
                      ),
                      const PopupMenuItem<String>(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(Icons.delete, size: 20, color: Colors.redAccent),
                            SizedBox(width: 8),
                            Text('Delete', style: TextStyle(color: Colors.redAccent)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              const Text(
                'Tap to open',
                style: TextStyle(color: Colors.black45, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: const [
            Icon(Icons.folder_off, size: 64, color: Colors.black38),
            SizedBox(height: 16),
            Text('No folders yet',
                style: TextStyle(
                    color: Color(0xFF1F1F1F),
                    fontSize: 18,
                    fontWeight: FontWeight.w600)),
            SizedBox(height: 6),
            Text('Create your first folder to start saving links',
                style: TextStyle(color: Colors.black54)),
          ],
        ),
      ),
    );
  }
}

class FolderViewPage extends StatefulWidget {
  final int folderId;
  final String folderName;

  const FolderViewPage({
    super.key,
    required this.folderId,
    required this.folderName,
  });

  @override
  State<FolderViewPage> createState() => _FolderViewPageState();
}

class _FolderViewPageState extends State<FolderViewPage> {
  List<Map<String, dynamic>> _links = [];
  Timer? _relativeTimeTicker;

  Future<String?> _getMappedUserId() async {
    final clerkUser = ClerkAuth.of(context).user;
    if (clerkUser == null) return null;
    try {
      final result = await supabase
          .from('user_mapping')
          .select('supabase_user_id')
          .eq('clerk_user_id', clerkUser.id)
          .maybeSingle();
      final mapped = result != null ? result['supabase_user_id'] as String? : null;
      return mapped ?? clerkUser.id;
    } catch (_) {
      return clerkUser.id;
    }
  }

  @override
  void initState() {
    super.initState();
    _loadLinks();
    _relativeTimeTicker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Ensure we refresh when returning to this page
    _loadLinks();
  }

  Future<void> _loadLinks() async {
    try {
      final mappedUserId = await _getMappedUserId();
      if (mappedUserId == null) return;
      
      AppLogger.debug('Loading links for folder ${widget.folderId}', 'Links');
      final data = await supabase
          .from('saved_links')
          .select()
          .eq('folder_id', widget.folderId)
          ;
      AppLogger.debug('Links fetched: ${(data as List).length} items', 'Links');
      if (mounted) {
        setState(() {
          final list = List<Map<String, dynamic>>.from(data);
          list.sort((a, b) {
            final aTime = _parseCreatedAtFlexible(a['created_at'] ?? a['saved_at']) ?? DateTime.fromMillisecondsSinceEpoch(0);
            final bTime = _parseCreatedAtFlexible(b['created_at'] ?? b['saved_at']) ?? DateTime.fromMillisecondsSinceEpoch(0);
            return bTime.compareTo(aTime);
          });
          _links = list;
        });
      }
    } catch (e) {
      AppLogger.error('Error loading links', error: e, tag: 'Links');
    }
  }

  @override
  void dispose() {
    _relativeTimeTicker?.cancel();
    super.dispose();
  }

  Future<void> _showEditLinkDialog(Map<String, dynamic> link) async {
    final titleController = TextEditingController(text: link['title']);
    final urlController = TextEditingController(text: link['url']);
    bool isLoading = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: const Text('Edit Link'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(labelText: 'Title'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: urlController,
                  decoration: const InputDecoration(labelText: 'URL'),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: isLoading ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: isLoading
                    ? null
                    : () async {
                        if (urlController.text.trim().isEmpty) return;
                        setDialogState(() => isLoading = true);
                        try {
                          await supabase.from('saved_links').update({
                            'title': titleController.text.trim(),
                            'url': urlController.text.trim(),
                          }).eq('id', link['id']);
                          if (mounted) Navigator.pop(ctx);
                          _loadLinks();
                        } catch (e) {
                          AppLogger.error('Failed to update link', error: e, tag: 'Links');
                        }
                        setDialogState(() => isLoading = false);
                      },
                child: isLoading
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _launchUrl(String url) async {
    try {
      String formattedUrl = url;
      if (!url.startsWith('http://') && !url.startsWith('https://')) {
        formattedUrl = 'https://$url';
      }
      final Uri uri = Uri.parse(formattedUrl);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        throw 'Could not launch $url';
      }
    } catch (e) {
      AppLogger.error('URL launch error', error: e, tag: 'Links');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error opening URL: Could not launch $url'),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(widget.folderName, style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white)),
        elevation: 0,
        flexibleSpace: Container(decoration: const BoxDecoration(gradient: AppColors.primaryGradient)),
      ),
      body: Container(
        color: AppColors.surface,
        child: SafeArea(
          child: _links.isEmpty
              ? const _FolderEmptyState()
              : ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            itemCount: _links.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final link = _links[index];
              return InkWell(
                onTap: () async {
                  final url = link['url'];
                  if (url != null && url.isNotEmpty) {
                    await _launchUrl(url);
                  }
                },
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: AppColors.softShadow,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 76),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 6,
                          decoration: const BoxDecoration(
                            color: AppColors.primaryBlue,
                            borderRadius: BorderRadius.only(
                              topLeft: Radius.circular(16),
                              bottomLeft: Radius.circular(16),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              crossAxisAlignment:
                              CrossAxisAlignment.center,
                              children: [
                                _LinkLeadingIcon(
                                    thumbnailUrl: link['thumbnail_url'],
                                    fallbackUrl: link['url']),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        (link['title'] != null &&
                                            (link['title']
                                            as String)
                                                .trim()
                                                .isNotEmpty)
                                            ? link['title']
                                            : (link['url'] ??
                                            'No URL'),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.textPrimary),
                                      ),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          if (_hostOf(link['url'])
                                              .isNotEmpty)
                                            Container(
                                              padding: const EdgeInsets
                                                  .symmetric(
                                                  horizontal: 8,
                                                  vertical: 4),
                                              decoration: BoxDecoration(
                                                color: AppColors.primaryBlue.withOpacity(0.20),
                                                borderRadius:
                                                BorderRadius
                                                    .circular(999),
                                              ),
                                              child: Text(
                                                _hostOf(link['url']),
                                                maxLines: 1,
                                                overflow: TextOverflow
                                                    .ellipsis,
                                                style: const TextStyle(
                                                    fontSize: 11,
                                                    color: AppColors.textPrimary,
                                                    fontWeight: FontWeight.w600),
                                              ),
                                            ),
                                          Text(
                                            _formatSavedAt(
                                                link['created_at'] ?? link['saved_at']),
                                            style: const TextStyle(
                                                fontSize: 12,
                                                color: Colors.black54),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                PopupMenuButton<String>(
                                  icon: const Icon(Icons.more_vert, color: Colors.black45),
                                  onSelected: (val) async {
                                    if (val == 'edit') {
                                      _showEditLinkDialog(link);
                                    } else if (val == 'delete') {
                                      try {
                                        await supabase
                                            .from('saved_links')
                                            .delete()
                                            .eq('id', link['id']);
                                        _loadLinks();
                                      } catch (e) {
                                        AppLogger.error('Error deleting link', error: e, tag: 'Links');
                                      }
                                    }
                                  },
                                  itemBuilder: (ctx) => [
                                    const PopupMenuItem(
                                      value: 'edit',
                                      child: Row(children: [Icon(Icons.edit, size: 18), SizedBox(width: 8), Text('Edit')]),
                                    ),
                                    const PopupMenuItem(
                                      value: 'delete',
                                      child: Row(children: [Icon(Icons.delete, size: 18, color: Colors.red), SizedBox(width: 8), Text('Delete', style: TextStyle(color: Colors.red))]),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _FolderEmptyState extends StatelessWidget {
  const _FolderEmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: const [
            Icon(Icons.link_off, size: 64, color: Colors.black38),
            SizedBox(height: 16),
            Text('No links saved in this folder yet',
                style: TextStyle(
                    color: Color(0xFF1F1F1F),
                    fontSize: 18,
                    fontWeight: FontWeight.w600)),
            SizedBox(height: 6),
            Text('Save a link from share or add manually',
                style: TextStyle(color: Colors.black54)),
          ],
        ),
      ),
    );
  }
}

class _LinkLeadingIcon extends StatelessWidget {
  final String? thumbnailUrl;
  final String? fallbackUrl;

  const _LinkLeadingIcon(
      {required this.thumbnailUrl, required this.fallbackUrl});

  @override
  Widget build(BuildContext context) {
    final String? imageUrl =
    (thumbnailUrl != null && (thumbnailUrl!.isNotEmpty))
        ? thumbnailUrl
        : null;
    if (imageUrl == null) {
      return const Icon(Icons.link);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Image.network(
        imageUrl,
        width: 32,
        height: 32,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => const Icon(Icons.link),
      ),
    );
  }
}

String _formatSavedAt(dynamic createdAt) {
  try {
    if (createdAt == null) return '';
    final DateTime dt = _parseCreatedAtFlexible(createdAt) ?? DateTime.now();
    final now = DateTime.now();
    final difference = now.difference(dt);
    int diffSeconds = difference.inSeconds;
    if (diffSeconds < 0) diffSeconds = 0;
    
    if (diffSeconds < 60) return 'Saved just now';
    if (diffSeconds < 3600) {
      return 'Saved ${(diffSeconds / 60).floor()} min ago';
    }
    if (diffSeconds < 86400) return 'Saved ${(diffSeconds / 3600).floor()} h ago';
    if (diffSeconds < 604800) return 'Saved ${(diffSeconds / 86400).floor()} d ago';
    return 'Saved on ${dt.year}-${_two(dt.month)}-${_two(dt.day)}';
  } catch (_) {
    return '';
  }
}

String _two(int n) => n < 10 ? '0$n' : '$n';

DateTime? _parseCreatedAtFlexible(dynamic createdAt) {
  try {
    if (createdAt == null) return null;
    if (createdAt is DateTime) return createdAt;
    if (createdAt is int) {
      if (createdAt < 10000000000) return DateTime.fromMillisecondsSinceEpoch(createdAt * 1000).toLocal();
      return DateTime.fromMillisecondsSinceEpoch(createdAt).toLocal();
    }

    String s = createdAt.toString().trim();
    if (s.isEmpty) return null;

    String t = s.contains('T') ? s : s.replaceFirst(' ', 'T');
    
    // Quick fix for +00 without minutes
    if (t.endsWith('+00')) {
      t += ':00';
    }

    DateTime? parsed = DateTime.tryParse(t);
    if (parsed != null) {
      // Force local timezone conversion explicitly
      if (!t.contains('Z') && !t.contains('+') && !t.contains('-') && !t.endsWith('Z')) {
         return DateTime.parse('${t}Z').toLocal();
      }
      return parsed.isUtc ? parsed.toLocal() : parsed;
    }

    // Secondary fix for sub-second precision overflow (excessive fraction length)
    final frac = RegExp(r'(\.\d{7,})').firstMatch(t)?.group(1);
    if (frac != null) {
      t = t.replaceFirst(frac, frac.substring(0, 7));
    }
    
    parsed = DateTime.tryParse(t);
    if (parsed != null) {
      if (!t.contains('Z') && !t.contains('+') && !t.contains('-') && !t.endsWith('Z')) {
         return DateTime.parse('${t}Z').toLocal();
      }
      return parsed.isUtc ? parsed.toLocal() : parsed;
    }

  } catch (e) {
    AppLogger.error('Time parsing error', error: e, tag: 'Time');
  }
  return null;
}

String _hostOf(dynamic url) {
  try {
    final s = (url ?? '').toString();
    if (s.isEmpty) return '';
    final uri = Uri.parse(s.startsWith('http') ? s : 'https://$s');
    return uri.host.replaceFirst('www.', '');
  } catch (_) {
    return '';
  }
}
