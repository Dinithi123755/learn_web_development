import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/firebase_auth_service.dart';
import '../models/quiz_attempt.dart';
import '../models/study_note.dart';
import '../models/topic.dart';
import '../viewmodels/study_controller.dart';

part 'roadmap_screen.dart';
part 'lesson_screen.dart';
part 'quiz_screen.dart';
part 'notes_screen.dart';
part 'progress_screen.dart';

const _violet = Color(0xFF5B35D6);
const _ink = Color(0xFF211A3D);
const _mint = Color(0xFFCEF8E9);

enum _StudyTab { roadmap, lessons, quizzes, notes, progress }

class StudyShell extends StatefulWidget {
  const StudyShell({super.key, this.authService});

  final FirebaseAuthService? authService;

  @override
  State<StudyShell> createState() => _StudyShellState();
}

class _StudyShellState extends State<StudyShell> {
  _StudyTab _tab = _StudyTab.roadmap;
  bool _loggingOut = false;
  String? _lessonId;
  String? _quizId;

  void _openLesson(Topic topic) {
    if (!context.read<StudyController>().canOpenTopic(topic.id)) return;
    setState(() {
      _lessonId = topic.id;
      _tab = _StudyTab.lessons;
    });
  }

  void _openQuiz(Topic topic) {
    if (!context.read<StudyController>().canTakeQuiz(topic.id)) return;
    setState(() {
      _quizId = topic.id;
      _tab = _StudyTab.quizzes;
    });
  }

  Future<void> _showProfile() async {
    final user = widget.authService?.auth.currentUser;
    if (user == null) return;
    final study = context.read<StudyController>();
    final addressController = TextEditingController(
      text: await study.notesApiServerAddress(),
    );
    if (!mounted) {
      addressController.dispose();
      return;
    }

    final displayName = user.displayName?.trim();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Profile'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      child: Text(
                        displayName == null || displayName.isEmpty
                            ? 'L'
                            : displayName.substring(0, 1).toUpperCase(),
                        style: const TextStyle(fontSize: 22),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      displayName == null || displayName.isEmpty
                          ? 'Learner'
                          : displayName,
                      style: Theme.of(context).textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    Text(
                      user.email ?? 'No email address',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
              const Divider(height: 28),
              TextField(
                controller: addressController,
                decoration: const InputDecoration(
                  labelText: 'Notes API server IP',
                  hintText: '192.168.43.120',
                  helperText: 'Phone: use the laptop IPv4. Emulator: use 10.0.2.2. Port 3000 is added automatically.',
                  prefixIcon: Icon(Icons.router_outlined),
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
              ),
              const SizedBox(height: 8),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                leading: const Icon(Icons.badge_outlined),
                title: const Text('Firebase user ID'),
                subtitle: const Text('Tap to view or copy'),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: SelectableText(
                          user.uid,
                          style: const TextStyle(fontFamily: 'monospace'),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy Firebase user ID',
                        onPressed: () => _copyUserId(user.uid),
                        icon: const Icon(Icons.copy_outlined),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () async {
              try {
                await study.saveNotesApiServerAddress(addressController.text);
                if (!mounted || !dialogContext.mounted) return;
                Navigator.pop(dialogContext);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Notes API server IP saved.')),
                );
              } on FormatException catch (error) {
                if (!dialogContext.mounted) return;
                ScaffoldMessenger.of(dialogContext)
                    .showSnackBar(SnackBar(content: Text(error.message)));
              }
            },
            icon: const Icon(Icons.save_outlined),
            label: const Text('Save'),
          ),
        ],
      ),
    );
    addressController.dispose();
  }

  Future<void> _copyUserId(String uid) async {
    await Clipboard.setData(ClipboardData(text: uid));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Firebase user ID copied.')));
  }

  Future<void> _logout() async {
    final authService = widget.authService;
    if (authService == null || _loggingOut) return;
    // Check for unsynced notes before logout.
    final pending = context.read<StudyController>().pendingOnlineChanges;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: Text(
          pending == 0
              ? 'Your learning progress is saved on this device.'
              : 'Pending notes will sync when you sign in again and reconnect.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _loggingOut = true);
    try {
      await authService.signOut();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not log out. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _loggingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final study = context.watch<StudyController>();
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 18,
        actions: [
          if (widget.authService != null)
            PopupMenuButton<String>(
              enabled: !_loggingOut,
              tooltip: 'Account',
              icon: const Icon(Icons.account_circle_outlined),
              onSelected: (value) {
                if (value == 'profile') _showProfile();
                if (value == 'logout') _logout();
              },
              itemBuilder: (context) => [
                PopupMenuItem<String>(
                  enabled: false,
                  child: Text(
                    widget.authService!.auth.currentUser?.email ?? 'Signed in',
                  ),
                ),
                const PopupMenuItem<String>(
                  value: 'profile',
                  child: Row(
                    children: [
                      Icon(Icons.person_outline),
                      SizedBox(width: 12),
                      Text('Profile'),
                    ],
                  ),
                ),
                const PopupMenuItem<String>(
                  value: 'logout',
                  child: Text('Log out'),
                ),
              ],
            ),
        ],
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset('assets/web_logo.png', width: 36, height: 36),
            ),
            const SizedBox(width: 10),
            const Flexible(child: Text('Learn Web Development')),
          ],
        ),
      ),
      body: SafeArea(top: false, child: _body(study)),
      bottomNavigationBar: study.loading || study.loadError != null
          ? null
          : NavigationBar(
              selectedIndex: _tab.index,
              onDestinationSelected: (index) {
                final tab = _StudyTab.values[index];
                setState(() {
                  _tab = tab;
                  if (tab == _StudyTab.quizzes) _quizId = null;
                });
                if (tab == _StudyTab.notes) study.refreshOnlineNotes();
              },
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.route_outlined),
                  label: 'Roadmap',
                ),
                NavigationDestination(
                  icon: Icon(Icons.menu_book_outlined),
                  label: 'Lessons',
                ),
                NavigationDestination(
                  icon: Icon(Icons.fact_check_outlined),
                  label: 'Quizzes',
                ),
                NavigationDestination(
                  icon: Icon(Icons.edit_note_outlined),
                  label: 'Notes',
                ),
                NavigationDestination(
                  icon: Icon(Icons.insights_outlined),
                  label: 'Progress',
                ),
              ],
            ),
    );
  }

  Widget _body(StudyController study) {
    if (study.loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (study.loadError case final String message) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(message),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: study.initialise,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    final topics = study.topics;
    final selectedLesson = topics.indexWhere(
      (topic) => topic.id == _lessonId && study.canOpenTopic(topic.id),
    );
    final lessonIndex = selectedLesson < 0 ? 0 : selectedLesson;
    final selectedQuiz = topics.indexWhere(
      (topic) => topic.id == _quizId && study.canTakeQuiz(topic.id),
    );
    Topic? nextTopic(int index) =>
        index + 1 < topics.length ? topics[index + 1] : null;

    switch (_tab) {
      case _StudyTab.roadmap:
        return _Roadmap(onOpen: _openLesson);
      case _StudyTab.lessons:
        return _LessonScreen(
          key: ValueKey(topics[lessonIndex].id),
          topic: topics[lessonIndex],
          nextTopic: nextTopic(lessonIndex),
          onOpen: _openLesson,
          onQuiz: () => _openQuiz(topics[lessonIndex]),
        );
      case _StudyTab.quizzes:
        return selectedQuiz < 0
            ? _QuizList(onOpen: _openQuiz)
            : _QuizScreen(
                key: ValueKey(topics[selectedQuiz].id),
                topic: topics[selectedQuiz],
                nextTopic: nextTopic(selectedQuiz),
                onOpenLesson: _openLesson,
                onBack: () => setState(() => _quizId = null),
              );
      case _StudyTab.notes:
        return const _NotesScreen();
      case _StudyTab.progress:
        return const _ProgressScreen();
    }
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, this.detail);
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(color: _ink, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(detail, style: const TextStyle(color: Color(0xFF5F5877))),
      ],
    ),
  );
}

void _showSaveError(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('Could not save your change. Please try again.'),
    ),
  );
}
