import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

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

class StudyShell extends StatefulWidget {
  const StudyShell({super.key});

  @override
  State<StudyShell> createState() => _StudyShellState();
}

class _StudyShellState extends State<StudyShell> {
  int _tab = 0;
  String? _lessonId;
  String? _quizId;

  void _openLesson(Topic topic) {
    if (!context.read<StudyController>().canOpenTopic(topic.id)) return;
    setState(() {
      _lessonId = topic.id;
      _tab = 1;
    });
  }

  void _openQuiz(Topic topic) {
    if (!context.read<StudyController>().canTakeQuiz(topic.id)) return;
    setState(() {
      _quizId = topic.id;
      _tab = 2;
    });
  }

  @override
  Widget build(BuildContext context) {
    final study = context.watch<StudyController>();
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 18,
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
              selectedIndex: _tab,
              onDestinationSelected: (index) {
                setState(() {
                  _tab = index;
                  if (index == 2) _quizId = null;
                });
                if (index == 3) study.refreshOnlineNotes();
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
      case 0:
        return _Roadmap(onOpen: _openLesson);
      case 1:
        return _LessonScreen(
          key: ValueKey(topics[lessonIndex].id),
          topic: topics[lessonIndex],
          nextTopic: nextTopic(lessonIndex),
          onOpen: _openLesson,
          onQuiz: () => _openQuiz(topics[lessonIndex]),
        );
      case 2:
        return selectedQuiz < 0
            ? _QuizList(onOpen: _openQuiz)
            : _QuizScreen(
                key: ValueKey(topics[selectedQuiz].id),
                topic: topics[selectedQuiz],
                nextTopic: nextTopic(selectedQuiz),
                onOpenLesson: _openLesson,
                onBack: () => setState(() => _quizId = null),
              );
      case 3:
        return const _NotesScreen();
      default:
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
