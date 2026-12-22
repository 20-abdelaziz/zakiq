import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/errors.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/admin.dart';
import '../../data/providers.dart';
import '../../domain/models.dart';
import '../profile/profile_screen.dart' show imageType;

String? Function(String?) _length(int min, int max) => (v) {
  final n = (v ?? '').trim().length;
  return n < min ? (min == 1 ? 'Required' : 'Use at least $min characters') : n > max ? 'Use at most $max characters' : null;
};

String? Function(String?) _number(int min, int max) => (v) {
  final n = int.tryParse(v ?? '');
  return n == null || n < min || n > max ? 'Enter a number from $min to $max' : null;
};

class _FormPage extends StatelessWidget {
  const _FormPage({required this.title, required this.form, required this.children, required this.onSave, this.saveLabel = 'Save', this.actions});
  final String title, saveLabel;
  final GlobalKey<FormState> form;
  final List<Widget> children;
  final Future<void> Function() onSave;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title), actions: actions),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Constrained(
        maxWidth: 560,
        child: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 14,
            children: [
              ...children,
              AsyncButton(label: saveLabel, onPressed: () async { if (form.currentState!.validate()) await onSave(); }),
            ],
          ),
        ),
      ),
    ),
  );
}

class CategoryEditor extends ConsumerStatefulWidget {
  const CategoryEditor({super.key, this.category});
  final Category? category;

  @override
  ConsumerState<CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends ConsumerState<CategoryEditor> {
  static const _colors = ['#0C6B69', '#2F6FB2', '#7A4FB5', '#B5476B', '#C2562B', '#8A6A12', '#3F7D3A', '#44566C'];
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.category?.name);
  late final _description = TextEditingController(text: widget.category?.description);
  late String _icon = widget.category?.icon ?? categoryIconNames.first;
  late String _color = widget.category?.color ?? _colors.first;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (!await confirm(context, title: 'Delete this category?', body: 'Categories that still hold quizzes cannot be deleted.', action: 'Delete category', danger: true)) return;
    try {
      final ok = await ref.read(adminProvider).deleteCategory(widget.category!.id);
      if (!mounted) return;
      ok ? Navigator.pop(context) : showMessage(context, 'Move or delete its quizzes first.');
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) => _FormPage(
    title: widget.category == null ? 'New category' : 'Edit category', form: _form,
    actions: [if (widget.category != null) IconButton(tooltip: 'Delete category', icon: const Icon(Icons.delete_outline), onPressed: _delete)],
    onSave: () async {
      final next = (ref.read(categoriesProvider).valueOrNull ?? const []).fold(-1, (m, c) => c.order > m ? c.order : m) + 1;
      await ref.read(adminProvider).saveCategory(widget.category?.id, {
        'name': _name.text.trim(), 'description': _description.text.trim(), 'icon': _icon, 'color': _color, 'order': widget.category?.order ?? next,
      });
      if (context.mounted) Navigator.pop(context);
    },
    children: [
      TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'Name'), validator: _length(2, 40)),
      TextFormField(controller: _description, decoration: const InputDecoration(labelText: 'Description'), validator: _length(0, 200)),
      Text('Icon', style: context.text.titleSmall),
      Wrap(
        spacing: 8, runSpacing: 8,
        children: [for (final name in categoryIconNames) ChoiceChip(label: Icon(categoryIcon(name), semanticLabel: name), showCheckmark: false, selected: _icon == name, onSelected: (_) => setState(() => _icon = name))],
      ),
      Text('Colour', style: context.text.titleSmall),
      Wrap(
        spacing: 8, runSpacing: 8,
        children: [
          for (final (i, hex) in {..._colors, _color}.indexed)
            Semantics(
              button: true, selected: hex == _color, label: 'Colour ${i + 1}',
              child: InkWell(
                customBorder: const CircleBorder(), onTap: () => setState(() => _color = hex),
                child: CircleAvatar(radius: 22, backgroundColor: parseHex(hex), child: hex == _color ? const Icon(Icons.check, color: Colors.white) : null),
              ),
            ),
        ],
      ),
    ],
  );
}

class QuizEditor extends ConsumerStatefulWidget {
  const QuizEditor({super.key, this.quiz});
  final Quiz? quiz;

  @override
  ConsumerState<QuizEditor> createState() => _QuizEditorState();
}

class _QuizEditorState extends ConsumerState<QuizEditor> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.quiz?.title);
  late final _description = TextEditingController(text: widget.quiz?.description);
  late final _seconds = TextEditingController(text: '${widget.quiz?.secondsPerQuestion ?? 20}');
  late final _perPlay = TextEditingController(text: '${widget.quiz?.questionsPerPlay ?? 10}');
  late String? _category = widget.quiz?.categoryId;
  late Difficulty _difficulty = widget.quiz?.difficulty ?? Difficulty.easy;
  late bool _published = widget.quiz?.published ?? false;

  @override
  void dispose() {
    for (final c in [_title, _description, _seconds, _perPlay]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final empty = (widget.quiz?.questionCount ?? 0) == 0;
    return _FormPage(
      title: widget.quiz == null ? 'New quiz' : 'Edit quiz', form: _form,
      onSave: () async {
        await ref.read(adminProvider).saveQuiz(widget.quiz?.id, {
          'title': _title.text.trim(), 'description': _description.text.trim(), 'categoryId': _category, 'difficulty': _difficulty.name,
          'secondsPerQuestion': int.parse(_seconds.text), 'questionsPerPlay': int.parse(_perPlay.text), 'published': _published && !empty,
        });
        if (context.mounted) Navigator.pop(context);
      },
      children: [
        TextFormField(controller: _title, decoration: const InputDecoration(labelText: 'Title'), validator: _length(3, 80)),
        TextFormField(controller: _description, maxLines: 2, decoration: const InputDecoration(labelText: 'Description'), validator: _length(0, 300)),
        DropdownButtonFormField<String>(
          value: _category, isExpanded: true, decoration: const InputDecoration(labelText: 'Category'), validator: (v) => v == null ? 'Choose a category' : null,
          items: [for (final c in ref.watch(categoriesProvider).valueOrNull ?? const <Category>[]) DropdownMenuItem(value: c.id, child: Text(c.name))], onChanged: (v) => _category = v,
        ),
        SegmentedButton<Difficulty>(segments: [for (final d in Difficulty.values) ButtonSegment(value: d, label: Text(d.label))], selected: {_difficulty}, onSelectionChanged: (s) => setState(() => _difficulty = s.first)),
        TextFormField(controller: _seconds, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Seconds per question'), validator: _number(5, 300)),
        TextFormField(controller: _perPlay, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Questions per game', helperText: 'Picked at random when the quiz has more'), validator: _number(1, 50)),
        SwitchListTile(
          contentPadding: EdgeInsets.zero, title: const Text('Published'), subtitle: Text(empty ? 'Add questions first' : 'Players can find and play it'),
          value: _published && !empty, onChanged: empty ? null : (v) => setState(() => _published = v),
        ),
      ],
    );
  }
}

class _OptionField {
  _OptionField(this.id, [String text = '']) : text = TextEditingController(text: text);
  final String id;
  final TextEditingController text;
}

class QuestionEditor extends ConsumerStatefulWidget {
  const QuestionEditor({super.key, required this.quiz, this.existing});
  final Quiz quiz;
  final AdminQuestion? existing;

  @override
  ConsumerState<QuestionEditor> createState() => _QuestionEditorState();
}

class _QuestionEditorState extends ConsumerState<QuestionEditor> {
  final _form = GlobalKey<FormState>();
  late final String _id = widget.existing?.id ?? ref.read(adminProvider).newId('questions');
  late final _text = TextEditingController(text: widget.existing?.question.text);
  late final _explanation = TextEditingController(text: widget.existing?.explanation);
  late String _type = widget.existing?.question.type ?? 'multiple_choice';
  late String? _imageUrl = widget.existing?.question.imageUrl;
  late final List<_OptionField> _options = _type == 'true_false' ? _blank() : [for (final o in widget.existing?.question.options ?? const <AnswerOption>[]) _OptionField(o.id, o.text)];
  late String? _correct = widget.existing?.correctOptionId;
  bool _uploading = false;

  static List<_OptionField> _blank() => [for (final id in ['a', 'b', 'c', 'd']) _OptionField(id)];

  @override
  void initState() {
    super.initState();
    if (_options.isEmpty) _options.addAll(_blank());
  }

  @override
  void dispose() {
    _text.dispose();
    _explanation.dispose();
    for (final o in _options) {
      o.text.dispose();
    }
    super.dispose();
  }

  Future<void> _pickImage() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1280, imageQuality: 85, requestFullMetadata: false);
    if (file == null) return;
    setState(() => _uploading = true);
    try {
      final url = await ref.read(adminProvider).uploadImage(_id, await file.readAsBytes(), imageType(file.mimeType, file.name));
      if (mounted) setState(() => _imageUrl = url);
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _save() async {
    if (_correct == null) return showMessage(context, 'Mark the correct answer.');
    if (_type == 'image' && _imageUrl == null) return showMessage(context, 'Add an image first.');
    await ref.read(adminProvider).saveQuestion(_id, {
      'quizId': widget.quiz.id, 'categoryId': widget.quiz.categoryId, 'difficulty': widget.quiz.difficulty.name, 'type': _type,
      'text': _text.text.trim(), 'imageUrl': _imageUrl, 'explanation': _explanation.text.trim(), 'correctOptionId': _correct,
      'options': _type == 'true_false'
          ? const [{'id': 'true', 'text': 'True'}, {'id': 'false', 'text': 'False'}]
          : [for (final o in _options) {'id': o.id, 'text': o.text.text.trim()}],
    });
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final boolean = _type == 'true_false';
    return _FormPage(
      title: widget.existing == null ? 'New question' : 'Edit question', form: _form, onSave: _save,
      children: [
        SegmentedButton<String>(
          showSelectedIcon: false, segments: const [ButtonSegment(value: 'multiple_choice', label: Text('Choices')), ButtonSegment(value: 'true_false', label: Text('True or false')), ButtonSegment(value: 'image', label: Text('Image'))],
          selected: {_type},
          onSelectionChanged: (s) => setState(() {
            if ((s.first == 'true_false') != boolean) _correct = null;
            _type = s.first;
          }),
        ),
        TextFormField(controller: _text, maxLines: null, decoration: const InputDecoration(labelText: 'Question'), validator: _length(3, 500)),
        if (_imageUrl != null) ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.network(_imageUrl!, height: 180, fit: BoxFit.contain, semanticLabel: 'Question image', errorBuilder: (_, _, _) => const Text('The image could not be loaded.'))),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(onPressed: _uploading ? null : _pickImage, icon: const Icon(Icons.image_outlined), label: Text(_uploading ? 'Uploading' : _imageUrl == null ? 'Add an image' : 'Change image')),
            if (_imageUrl != null) TextButton(onPressed: () => setState(() => _imageUrl = null), child: const Text('Remove image')),
          ],
        ),
        Text('Answers. Select the correct one.', style: context.text.titleSmall),
        if (boolean)
          for (final (id, label) in const [('true', 'True'), ('false', 'False')])
            RadioListTile<String>(contentPadding: EdgeInsets.zero, value: id, groupValue: _correct, title: Text(label), onChanged: (v) => setState(() => _correct = v))
        else ...[
          for (final (i, o) in _options.indexed)
            Row(
              key: ObjectKey(o), crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(label: 'Answer ${i + 1} is correct', child: Radio<String>(value: o.id, groupValue: _correct, onChanged: (v) => setState(() => _correct = v))),
                Expanded(
                  child: TextFormField(
                    controller: o.text, decoration: InputDecoration(labelText: 'Answer ${i + 1}'),
                    validator: (v) => _length(1, 200)(v) ?? (_options.any((x) => x != o && x.text.text.trim().toLowerCase() == v!.trim().toLowerCase()) ? 'This answer is repeated' : null),
                  ),
                ),
                if (_options.length > 2)
                  IconButton(
                    tooltip: 'Remove answer ${i + 1}', icon: const Icon(Icons.close),
                    onPressed: () => setState(() {
                      if (_correct == o.id) _correct = null;
                      _options.remove(o);
                    }),
                  ),
              ],
            ),
          if (_options.length < 6)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.add), label: const Text('Add answer'),
                onPressed: () => setState(() => _options.add(_OptionField('abcdefgh'.split('').firstWhere((c) => _options.every((o) => o.id != c))))),
              ),
            ),
        ],
        TextFormField(controller: _explanation, maxLines: null, decoration: const InputDecoration(labelText: 'Explanation', helperText: 'Shown after the player answers'), validator: _length(0, 1000)),
      ],
    );
  }
}

class AnnouncementEditor extends ConsumerStatefulWidget {
  const AnnouncementEditor({super.key});

  @override
  ConsumerState<AnnouncementEditor> createState() => _AnnouncementEditorState();
}

class _AnnouncementEditorState extends ConsumerState<AnnouncementEditor> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController(), _body = TextEditingController();
  bool _newQuiz = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _FormPage(
    title: 'Send an announcement', form: _form, saveLabel: 'Send to everyone',
    onSave: () async {
      if (!await confirm(context, title: 'Send to every player?', body: _title.text.trim(), action: 'Send')) return;
      await ref.read(backendProvider).call('sendAnnouncement', {'title': _title.text.trim(), 'body': _body.text.trim(), 'newQuiz': _newQuiz});
      if (context.mounted) {
        showMessage(context, 'Announcement sent');
        Navigator.pop(context);
      }
    },
    children: [
      TextFormField(controller: _title, decoration: const InputDecoration(labelText: 'Title'), validator: _length(3, 80)),
      TextFormField(controller: _body, maxLines: 3, decoration: const InputDecoration(labelText: 'Message'), validator: _length(3, 240)),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('This is about a new quiz'), value: _newQuiz, onChanged: (v) => setState(() => _newQuiz = v)),
    ],
  );
}

class AdminRoleEditor extends ConsumerStatefulWidget {
  const AdminRoleEditor({super.key});

  @override
  ConsumerState<AdminRoleEditor> createState() => _AdminRoleEditorState();
}

class _AdminRoleEditorState extends ConsumerState<AdminRoleEditor> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _grant = true;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _FormPage(
    title: 'Manage admins', form: _form, saveLabel: _grant ? 'Give admin access' : 'Remove admin access',
    onSave: () async {
      final email = _email.text.trim();
      if (!await confirm(context, title: _grant ? 'Give admin access?' : 'Remove admin access?', body: email, action: _grant ? 'Give access' : 'Remove access', danger: !_grant)) return;
      await ref.read(backendProvider).call('setAdminRole', {'email': email, 'admin': _grant});
      if (context.mounted) {
        showMessage(context, 'Done. It applies the next time they sign in, or within an hour.');
        Navigator.pop(context);
      }
    },
    children: [
      const Text('Admins can edit all content, read results and message every player.'),
      TextFormField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Account email'), validator: _length(3, 254)),
      SegmentedButton<bool>(segments: const [ButtonSegment(value: true, label: Text('Give access')), ButtonSegment(value: false, label: Text('Remove access'))], selected: {_grant}, onSelectionChanged: (s) => setState(() => _grant = s.first)),
    ],
  );
}
