import 'package:flutter/material.dart';

Future<String?> askText(BuildContext context, String title,
    {String initial = '', String hint = ''}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, c.text.trim()), child: const Text('OK')),
      ],
    ),
  );
}

Future<bool> confirm(BuildContext context, String title, {String? body}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(title),
      content: body == null ? null : Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
      ],
    ),
  );
  return ok == true;
}

/// Small coloured pill: red OPEN / green CLOSED.
class StatusBadge extends StatelessWidget {
  final bool closed;
  final bool small;
  final bool fitout; // PENDING / DONE instead of OPEN / CLOSED
  const StatusBadge({super.key, required this.closed, this.small = true, this.fitout = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: small ? 6 : 10, vertical: small ? 1 : 3),
      decoration: BoxDecoration(
        color: closed ? Colors.green.shade700 : Colors.red.shade700,
        borderRadius: BorderRadius.circular(small ? 4 : 6),
      ),
      child: Text(
        fitout ? (closed ? 'DONE' : 'PENDING') : (closed ? 'CLOSED' : 'OPEN'),
        style: TextStyle(
          color: Colors.white,
          fontSize: small ? 10 : 12,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}
