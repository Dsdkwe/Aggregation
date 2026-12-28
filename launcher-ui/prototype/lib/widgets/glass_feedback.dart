import 'package:flutter/material.dart';

import '../glass/glass_widgets.dart';
import '../theme/glass_role.dart';
import '../theme/glass_tokens.dart';

/// Dialog surfaces for ROUND3.
///
/// Hard rule (frozen visual system): **no new BackdropFilter**. Everything here
/// uses [GlassRole.solid], which has `createsBackdrop == false`, so a modal
/// never pushes a page over `GlassLayerBudget.perPageMax` (3).

/// Shared shell for the modal dialogs: opaque glass slab with a scrollable body
/// so the 220 dp-tall compact landscape window cannot overflow.
class _GlassDialogFrame extends StatelessWidget {
  const _GlassDialogFrame({
    required this.title,
    required this.child,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 48, vertical: 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: GlassPanel(
          role: GlassRole.solid,
          padding: const EdgeInsets.all(GlassScale.s4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: GlassScale.s1),
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: GlassScale.s2),
              Flexible(child: SingleChildScrollView(child: child)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Simple "ok" notice. Used for every capability that is **not wired yet**, so
/// the UI can state the truth instead of faking a download or a launch.
Future<void> showGlassNotice(
  BuildContext context, {
  required String title,
  required String message,
  String actionLabel = '知道了',
}) async {
  await showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) {
      return _GlassDialogFrame(
        title: title,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(message, style: const TextStyle(fontSize: 13, height: 1.4)),
            const SizedBox(height: GlassScale.s3),
            Align(
              alignment: Alignment.centerRight,
              child: GlassButton(
                label: actionLabel,
                primary: true,
                onTap: () => Navigator.of(dialogContext).pop(),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Two-button confirmation (destructive actions).
Future<bool> showGlassConfirm(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '删除',
  String cancelLabel = '取消',
}) async {
  final bool? result = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      return _GlassDialogFrame(
        title: title,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(message, style: const TextStyle(fontSize: 13, height: 1.4)),
            const SizedBox(height: GlassScale.s3),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                GlassButton(
                  label: cancelLabel,
                  onTap: () => Navigator.of(dialogContext).pop(false),
                ),
                const SizedBox(width: GlassScale.s2),
                GlassButton(
                  label: confirmLabel,
                  primary: true,
                  onTap: () => Navigator.of(dialogContext).pop(true),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  return result ?? false;
}

/// Single-line text prompt (rename / create). Returns null when cancelled.
Future<String?> showGlassTextPrompt(
  BuildContext context, {
  required String title,
  String initialValue = '',
  String hintText = '',
  String confirmLabel = '确定',
  String? subtitle,
}) {
  return showDialog<String>(
    context: context,
    builder: (BuildContext dialogContext) {
      return _GlassTextPromptDialog(
        title: title,
        subtitle: subtitle,
        initialValue: initialValue,
        hintText: hintText,
        confirmLabel: confirmLabel,
      );
    },
  );
}

class _GlassTextPromptDialog extends StatefulWidget {
  const _GlassTextPromptDialog({
    required this.title,
    required this.initialValue,
    required this.hintText,
    required this.confirmLabel,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final String initialValue;
  final String hintText;
  final String confirmLabel;

  @override
  State<_GlassTextPromptDialog> createState() => _GlassTextPromptDialogState();
}

class _GlassTextPromptDialogState extends State<_GlassTextPromptDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String value = _controller.text.trim();
    if (value.isEmpty) {
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return _GlassDialogFrame(
      title: widget.title,
      subtitle: widget.subtitle,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          TextField(
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(
              hintText: widget.hintText,
              isDense: true,
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: GlassScale.s3),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              GlassButton(
                label: '取消',
                onTap: () => Navigator.of(context).pop(),
              ),
              const SizedBox(width: GlassScale.s2),
              GlassButton(
                label: widget.confirmLabel,
                primary: true,
                onTap: _submit,
              ),
            ],
          ),
        ],
      ),
    );
  }
}