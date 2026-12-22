# Firestore structure

"Server" means only Cloud Functions can write it.

| Path | Holds | Who writes |
| --- | --- | --- |
| `users/{uid}` | Profile, XP, level, streak, statistics, badge ids, voice access, notification preferences | Server. The owner may change only `notificationPrefs` and `notificationsSeenAt` |
| `users/{uid}/tokens/{token}` | Push tokens | Owner |
| `usernames/{name}` | Keeps usernames unique | Server |
| `categories/{id}` | Name, description, icon, colour, order | Admin |
| `quizzes/{id}` | Title, category, difficulty, seconds per question, questions per game, published | Admin |
| `questions/{id}` | Text, image, options, **correct answer**, explanation | Admin. Players cannot read it |
| `quiz_sessions/{id}` | A game in progress with its answer key and clock | Server. Nobody can read it |
| `results/{id}` | Finished games with review | Server |
| `leaderboard/{board}/entries/{uid}` | XP per board: `global`, `week_2026-W01`, `month_2026-01`, `category_science` | Server |
| `achievements/{id}`, `badges/{id}` | Badge definitions, and who earned them | Server |
| `user_progress/{uid}` | Accuracy and time per subject and difficulty, best score per quiz | Server |
| `daily_challenges/{date}` | The ten questions of a UTC day | Server |
| `rooms/{code}` | Multiplayer lobby and live scores | Server. Only its players can read it |
| `notifications/{id}` | In-app notifications. `uid: "all"` is a broadcast | Server. The owner may delete their own |
| `reports/{id}` | Question reports | Any player creates, admin resolves |
| `app_settings/{id}` | Reserved for global settings | Admin |
| `ai_usage/{id}` | Daily AI question allowance | Server |

Storage: `avatars/{uid}/avatar` (owner writes) and `question_images/{file}` (admin writes), images up to 5 MB.

## How a game stays honest

1. `startQuiz` picks and shuffles questions, stores the key in `quiz_sessions` and returns questions without answers.
2. `submitAnswer` marks one answer by the server's clock. Only then does the correct answer reach the phone.
3. `finishQuiz` computes XP, level, streak, badges and rankings in one transaction.
