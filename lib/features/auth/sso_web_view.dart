import 'dart:async';

import 'package:clerk_auth/clerk_auth.dart' as clerk;
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// A full-screen web view for signing in with (or connecting) an OAuth
/// provider. It closes itself when the provider sends the browser back to
/// Clerk's app redirect, and returns that URL; closing it by hand returns
/// null.
class SsoWebView extends StatefulWidget {
  const SsoWebView({super.key, required this.strategy, required this.uri});

  final clerk.Strategy strategy;
  final Uri uri;

  /// Opens the provider's page and waits for the redirect back.
  static Future<String?> open(
    BuildContext context,
    clerk.Strategy strategy,
    Uri uri,
  ) {
    return Navigator.of(context, rootNavigator: true).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => SsoWebView(strategy: strategy, uri: uri),
      ),
    );
  }

  @override
  State<SsoWebView> createState() => _SsoWebViewState();
}

class _SsoWebViewState extends State<SsoWebView> {
  late final WebViewController _controller;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
          onWebResourceError: (error) {
            // Only a failed page counts, not a missing image or script.
            if (error.isForMainFrame ?? true) {
              if (mounted) {
                setState(() => _error = error.description);
              }
            }
          },
          onNavigationRequest: (request) {
            if (request.url.startsWith(clerk.ClerkConstants.oauthRedirect)) {
              scheduleMicrotask(() {
                if (mounted) Navigator.of(context).pop(request.url);
              });
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      );
    unawaited(_load());
  }

  Future<void> _load() async {
    // Google refuses sign-in from embedded browsers unless the user agent
    // is Clerk's; other providers get Clerk's tag added to the usual one.
    if (widget.strategy.provider == clerk.Strategy.oauthGoogle.provider) {
      await _controller.setUserAgent(clerk.ClerkConstants.userAgent);
    } else {
      final agent = await _controller.getUserAgent();
      if (agent != null) {
        await _controller.setUserAgent(
          '$agent ${clerk.ClerkConstants.userAgent}',
        );
      }
    }
    if (mounted) await _controller.loadRequest(widget.uri);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Cancel',
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Sign in'),
      ),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Couldn’t open the sign-in page. Check your connection '
                  'and try again.\n\n$_error',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : Stack(
              children: [
                WebViewWidget(controller: _controller),
                if (_loading) const LinearProgressIndicator(),
              ],
            ),
    );
  }
}
