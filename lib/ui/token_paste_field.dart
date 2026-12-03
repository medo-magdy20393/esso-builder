import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:esso_builder/l10n/generated/app_localizations.dart';

/// Paste-and-clear token entry (T07 graft).
///
/// The clipboard path NEVER routes the token through the text controller:
/// tapping Paste reads the clipboard, hands the value straight to
/// [onToken], and immediately overwrites the clipboard with an empty string.
/// Manual typing is supported as a fallback (obscured field; the value is
/// submitted only via the explicit Use button and the field is cleared).
class TokenPasteField extends StatefulWidget {
  final void Function(String token) onToken;

  const TokenPasteField({super.key, required this.onToken});

  @override
  State<TokenPasteField> createState() => _TokenPasteFieldState();
}

class _TokenPasteFieldState extends State<TokenPasteField> {
  final TextEditingController _controller = TextEditingController();
  String? _hint;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pasteFromClipboard() async {
    final l10n = AppLocalizations.of(context)!;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      setState(() => _hint = l10n.clipboardEmpty);
      return;
    }
    widget.onToken(text);
    // Graft: clear the clipboard so the token does not linger in it.
    await Clipboard.setData(const ClipboardData(text: ''));
    if (!mounted) return;
    setState(() => _hint = l10n.tokenFromClipboard);
  }

  void _submitManual() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    widget.onToken(text);
    _controller.clear();
    setState(() => _hint = null);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: l10n.tokenFieldLabel,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: _pasteFromClipboard,
              icon: const Icon(Icons.content_paste),
              label: Text(l10n.pasteToken),
            ),
          ],
        ),
        if (_controller.text.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: _submitManual,
              child: Text(l10n.useToken),
            ),
          ),
        if (_hint != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _hint!,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}
