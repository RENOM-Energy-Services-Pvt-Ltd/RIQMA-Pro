import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:lottie/lottie.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';

import '../../core/auth/user_session_provider.dart';
import '../services/activity_log_service.dart';
import '../services/renom_auth_service.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  static const Color _primaryTeal = Color(0xFF0BA1AC);
  static const Color _borderSlate = Color(0xFFCBD5E1);

  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _isObscure = true;
  bool _isButtonPressed = false;
  bool _isButtonHovered = false;
  String _appVersion = '';
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadAppVersion();
  }

  Future<void> _loadAppVersion() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() {
          _appVersion = 'v${packageInfo.version}';
        });
      }
    } catch (_) {
      // Ignore version fetch errors
    }
  }

  static const String _noInternetMessage =
      'No internet or Wifi connect, Please enable first';
  static const String _wrongUsernameMessage =
      'User Name you have entered is wrong, Please check';
  static const String _wrongPasswordMessage =
      'Password you have entered is wrong, Use Valid';
  static const String _wrongBothMessage =
      'User Name and Password typed wrong';

  String _resolveEmail(String usernameOrEmail) {
    final trimmed = usernameOrEmail.trim();
    return trimmed.contains('@') ? trimmed : '$trimmed@renom.com';
  }

  bool _isNetworkError(Object error) {
    if (error is SocketException ||
        error is TimeoutException ||
        error is http.ClientException) {
      return true;
    }
    if (error is FirebaseAuthException &&
        (error.code == 'network-request-failed' ||
            error.code == 'unavailable')) {
      return true;
    }
    final text = error.toString().toLowerCase();
    return text.contains('network-request-failed') ||
        text.contains('network error') ||
        text.contains('socketexception') ||
        text.contains('failed host lookup') ||
        text.contains('unable to resolve host') ||
        text.contains('no address associated with hostname') ||
        text.contains('network is unreachable') ||
        text.contains('connection refused') ||
        text.contains('connection reset') ||
        text.contains('connection closed') ||
        text.contains('software caused connection abort') ||
        text.contains('timed out') ||
        text.contains('timeout');
  }

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    setState(() {
      _errorMessage = message;
    });
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.red[800],
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  /// Checks whether [username] or [email] exists in `users` when Firebase
  /// returns `invalid-credential` (due to Email Enumeration Protection).
  Future<bool?> _userExistsInDirectory({
    required String username,
    required String email,
  }) async {
    try {
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null || currentUser.isAnonymous) {
        return null;
      }

      final db = FirebaseFirestore.instance;
      final byEmail = await db
          .collection('users')
          .where('email', isEqualTo: email)
          .limit(1)
          .get()
          .timeout(const Duration(seconds: 2));
      if (byEmail.docs.isNotEmpty) return true;

      final byEmpId = await db
          .collection('users')
          .where('employee_id', isEqualTo: username)
          .limit(1)
          .get()
          .timeout(const Duration(seconds: 2));
      if (byEmpId.docs.isNotEmpty) return true;

      final byUsername = await db
          .collection('users')
          .where('username', isEqualTo: username)
          .limit(1)
          .get()
          .timeout(const Duration(seconds: 2));
      if (byUsername.docs.isNotEmpty) return true;

      return false;
    } catch (_) {
      return null;
    }
  }

  Future<void> _login() async {
    final username = _usernameController.text.trim();
    final password = _passwordController.text;

    if (username.isEmpty || password.isEmpty) {
      _showErrorSnackBar('Please enter username and password');
      return;
    }

    final sessionProvider = context.read<UserSessionProvider>();

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    sessionProvider.beginLoginAttempt();

    try {
      final email = _resolveEmail(username);

      // 1. Primary: Authenticate with Firebase Authentication
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      ).timeout(const Duration(seconds: 15));

      // Portal sync is optional; don't block Firebase sign-in on another server.
      unawaited(() async {
        try {
          await RenomAuthService.instance
              .login(username: username, password: password)
              .timeout(const Duration(seconds: 8));
        } catch (fallbackErr) {
        if (_isNetworkError(fallbackErr)) {
          _showErrorSnackBar(_noInternetMessage);
          return;
        }
      }
      }());

      // Resolve role & automatically route to role workspace
      final session = await sessionProvider.resolveAndLoadSession();

      // Log successful login
      unawaited(ActivityLogService.instance.logActivity(
        actionType: 'LOGIN',
        description: 'User $username (${session?.roleLabel ?? 'AUDITOR'}) logged in',
        metadata: {
          'loginMethod': 'email',
          'workspaceMode': session?.workspaceMode.name ?? 'auditor',
        },
      ));
    } on UnauthorizedWorkspaceException catch (authzErr) {
      await RenomAuthService.instance.logout();
      try {
        await FirebaseAuth.instance.signOut();
      } catch (fallbackErr) {
        if (_isNetworkError(fallbackErr)) {
          _showErrorSnackBar(_noInternetMessage);
          return;
        }
      }
      await sessionProvider.clearSession();
      _showErrorSnackBar(authzErr.message);
    } on FirebaseAuthException catch (firebaseErr) {
      if (_isNetworkError(firebaseErr)) {
        _showErrorSnackBar(_noInternetMessage);
        return;
      }

      // 2. Fallback to Renom Server Portal Authentication
      var renomSuccess = false;
      try {
        final user = await RenomAuthService.instance.login(
          username: username,
          password: password,
        ).timeout(const Duration(seconds: 10));
        final session = await sessionProvider.resolveAndLoadSession();
        renomSuccess = true;
        unawaited(ActivityLogService.instance.logActivity(
          actionType: 'LOGIN',
          description: 'User ${user.username} (${session?.roleLabel ?? user.role}) logged in via Renom Server',
          metadata: {
            'loginMethod': 'renom_server_api',
            'empCode': user.empCode,
            'workspaceMode': session?.workspaceMode.name ?? 'auditor',
          },
        ));
      } on UnauthorizedWorkspaceException catch (authzErr) {
        await RenomAuthService.instance.logout();
        try {
          await FirebaseAuth.instance.signOut();
        } catch (fallbackErr) {
        if (_isNetworkError(fallbackErr)) {
          _showErrorSnackBar(_noInternetMessage);
          return;
        }
      }
        await sessionProvider.clearSession();
        _showErrorSnackBar(authzErr.message);
        return;
      } catch (fallbackErr) {
        if (_isNetworkError(fallbackErr)) {
          _showErrorSnackBar(_noInternetMessage);
          return;
        }
      }

      if (!renomSuccess && mounted) {
        var msg = _wrongBothMessage;
        if (firebaseErr.code == 'user-not-found' ||
            firebaseErr.code == 'invalid-email') {
          msg = password.length < 6
              ? _wrongBothMessage
              : _wrongUsernameMessage;
        } else if (firebaseErr.code == 'wrong-password') {
          msg = _wrongPasswordMessage;
        } else if (firebaseErr.code == 'invalid-credential') {
          final exists = await _userExistsInDirectory(
            username: username,
            email: _resolveEmail(username),
          );
          if (exists == true) {
            msg = _wrongPasswordMessage;
          } else if (exists == false) {
            msg = password.length < 6
                ? _wrongBothMessage
                : _wrongUsernameMessage;
          } else {
            msg = _wrongBothMessage;
          }
        } else if (firebaseErr.code == 'too-many-requests') {
          msg = 'Too many failed attempts. Please try again later.';
        } else if (firebaseErr.message != null &&
            firebaseErr.message!.isNotEmpty) {
          msg = firebaseErr.message!;
        }

        _showErrorSnackBar(msg);
      }
    } catch (e) {
      if (_isNetworkError(e)) {
        _showErrorSnackBar(_noInternetMessage);
      } else {
        _showErrorSnackBar(e.toString().replaceAll('Exception: ', ''));
      }
    } finally {
      sessionProvider.endLoginAttempt();
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _showForgotPasswordDialog() async {
    final resetController = TextEditingController(
      text: _usernameController.text.trim(),
    );
    var isSending = false;
    String? errorText;

    await showDialog<void>(
      context: context,
      barrierDismissible: !isSending,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final isDark = Theme.of(context).brightness == Brightness.dark;

            Future<void> sendResetLink() async {
              final input = resetController.text.trim();
              if (input.isEmpty) {
                setDialogState(() {
                  errorText = 'Please enter your username or email.';
                });
                return;
              }

              setDialogState(() {
                isSending = true;
                errorText = null;
              });

              try {
                final email = _resolveEmail(input);
                await FirebaseAuth.instance.sendPasswordResetEmail(email: email);

                try {
                  await ActivityLogService.instance.logActivity(
                    actionType: 'PASSWORD_RESET',
                    description: 'Password reset email requested for $email',
                    metadata: {'email': email},
                  );
                } catch (fallbackErr) {
        if (_isNetworkError(fallbackErr)) {
          _showErrorSnackBar(_noInternetMessage);
          return;
        }
      }

                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
                if (mounted) {
                  ScaffoldMessenger.of(this.context).showSnackBar(
                    SnackBar(
                      content: Text('Password reset link sent to $email'),
                      backgroundColor: _primaryTeal,
                    ),
                  );
                }
              } on FirebaseAuthException catch (e) {
                var msg = 'Failed to send reset link. Please try again.';
                if (e.code == 'user-not-found') {
                  msg = 'No account found with this username/email.';
                } else if (e.code == 'invalid-email') {
                  msg = 'Please enter a valid username or email address.';
                } else if (e.code == 'too-many-requests') {
                  msg = 'Too many requests. Please wait and try again.';
                } else if (e.message != null && e.message!.isNotEmpty) {
                  msg = e.message!;
                }
                if (dialogContext.mounted) {
                  setDialogState(() {
                    errorText = msg;
                    isSending = false;
                  });
                }
              } catch (e) {
                if (dialogContext.mounted) {
                  setDialogState(() {
                    errorText = 'Error: ${e.toString().replaceAll('Exception: ', '')}';
                    isSending = false;
                  });
                }
              }
            }

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: const Row(
                children: [
                  Icon(Icons.lock_reset, color: _primaryTeal),
                  SizedBox(width: 10),
                  Text(
                    'Reset Password',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Enter your username or registered email address to receive a password reset link.',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white70 : const Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: resetController,
                    enabled: !isSending,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => isSending ? null : sendResetLink(),
                    decoration: _buildInputDecoration(
                      label: 'Username or Email',
                      prefixIcon: Icons.person_outline,
                      isDark: isDark,
                    ).copyWith(errorText: errorText),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isSending ? null : () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isSending ? null : sendResetLink,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _primaryTeal,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: isSending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'Send Reset Link',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                ),
              ],
            );
          },
        );
      },
    );

    resetController.dispose();
  }

  InputDecoration _buildInputDecoration({
    required String label,
    required IconData prefixIcon,
    required bool isDark,
    Widget? suffixIcon,
  }) {
    final baseBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(
        color: isDark ? Colors.white24 : _borderSlate,
        width: 1.0,
      ),
    );

    return InputDecoration(
      labelText: label,
      floatingLabelBehavior: FloatingLabelBehavior.auto,
      floatingLabelStyle: const TextStyle(
        color: _primaryTeal,
        fontWeight: FontWeight.w600,
      ),
      prefixIcon: Icon(
        prefixIcon,
        color: isDark ? Colors.white70 : const Color(0xFF64748B),
        size: 20,
      ),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: isDark ? Colors.black26 : const Color(0xFFF8FAFC),
      border: baseBorder,
      enabledBorder: baseBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(
          color: _primaryTeal,
          width: 2.0,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: Colors.red.shade400,
          width: 1.2,
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: Colors.red.shade600,
          width: 2.0,
        ),
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 15,
      ),
    );
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      ),
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Background image
            Image.asset(
              'assets/images/LogonImage.jpg',
              fit: BoxFit.cover,
            ),
            // Soft teal/grey gradient overlay for modern balanced contrast
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? [
                          const Color(0xFF0F172A).withValues(alpha: 0.82),
                          const Color(0xFF0BA1AC).withValues(alpha: 0.35),
                          const Color(0xFF0F172A).withValues(alpha: 0.88),
                        ]
                      : [
                          const Color(0xFF0BA1AC).withValues(alpha: 0.25),
                          const Color(0xFFF1F5F9).withValues(alpha: 0.65),
                          const Color(0xFFE2E8F0).withValues(alpha: 0.78),
                        ],
                ),
              ),
            ),
            // Centered login card
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 32.0),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Card(
                          elevation: 10,
                          shadowColor: Colors.black.withValues(alpha: 0.16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                            side: BorderSide(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : Colors.white.withValues(alpha: 0.8),
                              width: 1,
                            ),
                          ),
                          color: isDark
                              ? const Color(0xFF1E293B).withValues(alpha: 0.94)
                              : Colors.white.withValues(alpha: 0.95),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 28.0,
                              vertical: 32.0,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Center(
                                  child: SvgPicture.asset(
                                    'assets/images/renom_logo.svg',
                                    height: 52,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  'Welcome, Login in to your account',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                    color: isDark
                                        ? Colors.white70
                                        : const Color(0xFF475569),
                                  ),
                                ),
                                const SizedBox(height: 22),
                                TextField(
                                  controller: _usernameController,
                                  textInputAction: TextInputAction.next,
                                  onChanged: (_) {
                                    if (_errorMessage != null) {
                                      setState(() => _errorMessage = null);
                                    }
                                  },
                                  decoration: _buildInputDecoration(
                                    label: 'Username',
                                    prefixIcon: Icons.person_outline,
                                    isDark: isDark,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                TextField(
                                  controller: _passwordController,
                                  obscureText: _isObscure,
                                  textInputAction: TextInputAction.done,
                                  onChanged: (_) {
                                    if (_errorMessage != null) {
                                      setState(() => _errorMessage = null);
                                    }
                                  },
                                  onSubmitted: (_) => _isLoading ? null : _login(),
                                  decoration: _buildInputDecoration(
                                    label: 'Password',
                                    prefixIcon: Icons.lock_outline,
                                    isDark: isDark,
                                    suffixIcon: IconButton(
                                      icon: Icon(
                                        _isObscure
                                            ? Icons.visibility_off_outlined
                                            : Icons.visibility_outlined,
                                        color: isDark
                                            ? Colors.white70
                                            : const Color(0xFF64748B),
                                        size: 20,
                                      ),
                                      onPressed: () {
                                        setState(() {
                                          _isObscure = !_isObscure;
                                        });
                                      },
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(
                                    onPressed: _isLoading ? null : _showForgotPasswordDialog,
                                    style: TextButton.styleFrom(
                                      foregroundColor: _primaryTeal,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    child: const Text(
                                      'Forgot Password?',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                if (_errorMessage != null) ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(0xFFEF4444)
                                              .withValues(alpha: 0.16)
                                          : const Color(0xFFFEF2F2),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: isDark
                                            ? const Color(0xFFEF4444)
                                                .withValues(alpha: 0.45)
                                            : const Color(0xFFFECACA),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.error_outline_rounded,
                                          size: 18,
                                          color: isDark
                                              ? const Color(0xFFF87171)
                                              : const Color(0xFFDC2626),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            _errorMessage!,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: isDark
                                                  ? const Color(0xFFFCA5A5)
                                                  : const Color(0xFFB91C1C),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                ],
                                MouseRegion(
                                  onEnter: (_) => setState(() => _isButtonHovered = true),
                                  onExit: (_) => setState(() => _isButtonHovered = false),
                                  child: Listener(
                                    onPointerDown: (_) {
                                      if (!_isLoading) {
                                        setState(() => _isButtonPressed = true);
                                      }
                                    },
                                    onPointerUp: (_) {
                                      if (_isButtonPressed) {
                                        setState(() => _isButtonPressed = false);
                                      }
                                    },
                                    onPointerCancel: (_) {
                                      if (_isButtonPressed) {
                                        setState(() => _isButtonPressed = false);
                                      }
                                    },
                                    child: AnimatedScale(
                                      scale: _isButtonPressed
                                          ? 0.97
                                          : (_isButtonHovered && !_isLoading ? 1.015 : 1.0),
                                      duration: const Duration(milliseconds: 140),
                                      curve: Curves.easeOutCubic,
                                      child: AnimatedContainer(
                                        duration: const Duration(milliseconds: 200),
                                        height: 50,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(10),
                                          boxShadow: [
                                            BoxShadow(
                                              color: _primaryTeal.withValues(
                                                alpha: _isButtonHovered && !_isLoading ? 0.38 : 0.22,
                                              ),
                                              blurRadius: _isButtonHovered && !_isLoading ? 14 : 8,
                                              offset: const Offset(0, 4),
                                            ),
                                          ],
                                        ),
                                        child: ElevatedButton(
                                          onPressed: _isLoading ? null : _login,
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: _primaryTeal,
                                            disabledBackgroundColor:
                                                _primaryTeal.withValues(alpha: 0.85),
                                            foregroundColor: Colors.white,
                                            shape: RoundedRectangleBorder(
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            elevation: 0,
                                          ),
                                          child: AnimatedSwitcher(
                                            duration: const Duration(milliseconds: 200),
                                            child: _isLoading
                                                ? Row(
                                                    key: const ValueKey('loading'),
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      Container(
                                                        height: 34,
                                                        width: 34,
                                                        padding: const EdgeInsets.all(3),
                                                        decoration: const BoxDecoration(
                                                          color: Colors.white,
                                                          shape: BoxShape.circle,
                                                        ),
                                                        child: Lottie.asset(
                                                          'assets/animations/loading.json',
                                                          width: 28,
                                                          height: 28,
                                                          repeat: true,
                                                          fit: BoxFit.contain,
                                                          errorBuilder: (_, __, ___) => const Padding(
                                                            padding: EdgeInsets.all(4),
                                                            child: CircularProgressIndicator(
                                                              strokeWidth: 2.5,
                                                              color: _primaryTeal,
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 10),
                                                      const Text(
                                                        'Signing in...',
                                                        style: TextStyle(
                                                          fontSize: 15,
                                                          fontWeight: FontWeight.w600,
                                                          color: Colors.white,
                                                        ),
                                                      ),
                                                    ],
                                                  )
                                                : const Text(
                                                    'Login',
                                                    key: ValueKey('label'),
                                                    style: TextStyle(
                                                      fontSize: 16,
                                                      fontWeight: FontWeight.w600,
                                                      letterSpacing: 0.3,
                                                    ),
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
                        if (_appVersion.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.black.withValues(alpha: 0.45)
                                  : Colors.white.withValues(alpha: 0.78),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              'App Version $_appVersion',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: isDark
                                    ? Colors.white70
                                    : const Color(0xFF334155),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
