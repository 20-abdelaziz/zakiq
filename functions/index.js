export { deleteAccount, ensureProfile, setVoiceAccess, updateProfile } from './lib/profile.js';
export { beginQuestion, finishQuiz, getDailyChallenge, startQuiz, submitAnswer } from './lib/quiz.js';
export { closeRoom, createRoom, inviteToRoom, joinRoom, leaveRoom, startRoom } from './lib/rooms.js';
export { aiAssistant } from './lib/ai.js';
export { sendAnnouncement, setAdminRole } from './lib/admin.js';
export { cleanup, dailyChallenge, dailyReminder, streakReminder, syncQuestionCount, weeklySummary } from './lib/background.js';
