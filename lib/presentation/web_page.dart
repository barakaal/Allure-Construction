import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../platform/page_find.dart';
import 'format.dart';
import 'price_sheet.dart';
import 'widgets.dart';

/// Ouvre une page officielle dans l'application.
Future<void> showWebPage(
  BuildContext context, {
  required String title,
  required Uri uri,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => WebPage(title: title, uri: uri),
  ),
);

/// Page web consultée dans l'application, avec recherche dans le texte.
/// Pages chiffrées seulement; PDF, courriels et téléphones vont aux
/// applications de l'appareil.
class WebPage extends ConsumerStatefulWidget {
  const WebPage({super.key, required this.title, required this.uri});
  final String title;
  final Uri uri;
  @override
  ConsumerState<WebPage> createState() => _WebPageState();
}

class _WebPageState extends ConsumerState<WebPage> {
  WebViewController? _web;
  final _query = TextEditingController();
  late String _host = widget.uri.host;
  int _progress = 0;
  bool _failed = false, _canBack = false;
  String? _found;

  @override
  void initState() {
    super.initState();
    // Plateforme sans vue web : la page s'ouvre dans le navigateur.
    if (WebViewPlatform.instance == null) return;
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: _allow,
          onProgress: (p) => _set(() => _progress = p),
          onPageStarted: (u) => _set(() {
            _failed = false;
            _found = null;
            _host = Uri.tryParse(u)?.host ?? _host;
          }),
          onPageFinished: (_) => _loaded(),
          onUrlChange: (_) => _history(),
          onWebResourceError: (e) {
            if (e.isForMainFrame ?? false) _set(() => _failed = true);
          },
        ),
      )
      ..loadRequest(widget.uri);
  }

  /// Rien de la consultation n'est gardé : témoins, cache et stockage du site.
  static Future<void> _forget(WebViewController web) async {
    try {
      await WebViewCookieManager().clearCookies();
      await web.clearCache();
      await web.clearLocalStorage();
    } on Exception {
      // Vue web déjà fermée par le système : rien d'autre à effacer.
    }
  }

  @override
  void dispose() {
    if (_web case final web?) _forget(web);
    _query.dispose();
    super.dispose();
  }

  void _set(VoidCallback f) {
    if (mounted) setState(f);
  }

  /// La vue web n'affiche ni ne télécharge les PDF.
  static bool _isFile(Uri u) =>
      u.path.toLowerCase().endsWith('.pdf') ||
      (u.host.contains('publications') &&
          RegExp('/(view|voir)/(ft|td|accepted)').hasMatch(u.path));

  NavigationDecision _allow(NavigationRequest r) {
    final u = Uri.tryParse(r.url);
    if (u == null) return NavigationDecision.prevent;
    if (!r.isMainFrame) return NavigationDecision.navigate;
    if (u.scheme == 'https' && !_isFile(u)) return NavigationDecision.navigate;
    if (mounted &&
        const {'https', 'http', 'mailto', 'tel'}.contains(u.scheme)) {
      openLink(context, ref, u);
    }
    return NavigationDecision.prevent;
  }

  Future<void> _history() async {
    final back = await _web!.canGoBack();
    _set(() => _canBack = back);
  }

  Future<void> _loaded() async {
    await _history();
    if (_query.text.trim().isNotEmpty) await _find();
  }

  Future<void> _find([int step = 0]) async {
    if (_query.text.trim().isEmpty) {
      await _web!.runJavaScriptReturningResult(findScript(''));
      return _set(() => _found = null);
    }
    try {
      final r = await _web!.runJavaScriptReturningResult(
        findScript(_query.text, step: step),
      );
      // Android rend la chaîne entre guillemets, iOS sans.
      _set(() => _found = '$r'.replaceAll('"', ''));
    } on Exception {
      _set(() => _found = '0/0');
    }
  }

  Future<void> _browser() async {
    final now = await _web?.currentUrl();
    if (!mounted) return;
    await openLink(context, ref, now == null ? widget.uri : Uri.parse(now));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l, web = _web;
    return PopScope(
      canPop: !_canBack,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) web?.goBack();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: l.close,
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.title, overflow: TextOverflow.ellipsis),
              Text(
                _host,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
          actions: [
            if (web != null)
              IconButton(
                tooltip: l.reload,
                icon: const Icon(Icons.refresh),
                onPressed: web.reload,
              ),
            IconButton(
              tooltip: l.openInBrowser,
              icon: const Icon(Icons.open_in_browser),
              onPressed: _browser,
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: web == null ? _outside(context) : _inside(context, web),
        ),
      ),
    );
  }

  Widget _outside(BuildContext context) => PageBody(
    children: [
      Text('${widget.uri}'),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: _browser,
        icon: const Icon(Icons.open_in_browser),
        label: Text(context.l.openInBrowser),
      ),
    ],
  );

  Widget _inside(BuildContext context, WebViewController web) {
    final l = context.l, found = _found, none = found == '0/0';
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _query,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    labelText: l.findInPage,
                    hintText: l.findHint,
                    prefixIcon: const Icon(Icons.search),
                    suffixText: none ? l.findNone : found,
                  ),
                  onSubmitted: (_) => _find(),
                ),
              ),
              IconButton(
                tooltip: l.findPrevious,
                icon: const Icon(Icons.keyboard_arrow_up),
                onPressed: found == null || none ? null : () => _find(-1),
              ),
              IconButton(
                tooltip: l.findNext,
                icon: const Icon(Icons.keyboard_arrow_down),
                onPressed: found == null || none ? null : () => _find(1),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 3,
          child: _progress < 100
              ? LinearProgressIndicator(value: _progress / 100)
              : null,
        ),
        if (_failed) Notice(l.pageFailed, error: true, icon: Icons.wifi_off),
        Expanded(child: WebViewWidget(controller: web)),
      ],
    );
  }
}
