// TutorIQ Cloud Functions.
// aiProxy: the tutor's chatbot (FR-AI-01, FR-AI-02). The Gemini key is a
// Cloud Functions secret (NFR-AI-01): it is never in the app or the repo.
// classReminders and overdueAlerts: push notifications (FR-18, FR-17).
import { initializeApp } from 'firebase-admin/app';
import { DocumentSnapshot, FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';
import { defineSecret, defineString } from 'firebase-functions/params';
import { onCall } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { GoogleGenAI } from '@google/genai';
import { askWithFallback, modelList } from './gemini';
import { handleAsk } from './handler';
import { ClassRec, PaymentRec, StudentRec, mytMonth, scheduleWindow, usageId } from './logic';
import { Draft, NotifyDeps, sendClassReminders, sendOverdueAlerts } from './notifications';

initializeApp();
const db = getFirestore();

const geminiKey = defineSecret('GEMINI_API_KEY');
// Flash-Lite answers in about 2 s; the bigger Flash models were often busy
// (503) for free-tier users (LOGD D-03).
const geminiModel = defineString('GEMINI_MODEL', { default: 'gemini-3.5-flash-lite' });
/** Tried in order when the main model is busy (503) or over quota (429). */
const geminiBackups = defineString('GEMINI_BACKUP_MODELS', {
  default: 'gemini-3.6-flash,gemini-3.8-flash',
});

/** Gemini must answer within this time; the app waits 10 s in total. */
const GEMINI_TIMEOUT_MS = 8000;

const toDate = (v: unknown): Date =>
  v instanceof Timestamp ? v.toDate() : new Date(0);

// ---- Firestore documents to plain records, shared by all functions ----

const toStudent = (d: DocumentSnapshot): StudentRec => ({
  id: d.id,
  name: String(d.get('name') ?? ''),
  monthlyFee: Number(d.get('monthlyFee') ?? 0),
  dueDay: Number(d.get('dueDay') ?? 1),
  isActive: d.get('isActive') !== false,
  createdAt: toDate(d.get('createdAt')),
});

const toClass = (d: DocumentSnapshot): ClassRec => ({
  id: d.id,
  title: String(d.get('title') ?? ''),
  start: toDate(d.get('start')),
  end: toDate(d.get('end')),
  type: String(d.get('type') ?? ''),
  location: String(d.get('location') ?? ''),
  studentIds: (d.get('studentIds') as string[] | undefined) ?? [],
  isCancelled: d.get('isCancelled') === true,
});

const toPayment = (d: DocumentSnapshot): PaymentRec => ({
  studentId: String(d.get('studentId') ?? ''),
  year: Number(d.get('year')),
  month: Number(d.get('month')),
  amount: Number(d.get('amount') ?? 0),
});

export const aiProxy = onCall(
  {
    region: 'asia-southeast1',
    secrets: [geminiKey],
    memory: '256MiB',
    timeoutSeconds: 20,
    maxInstances: 3,
  },
  (request) => handleAsk(request.auth?.uid, request.data, {
    now: () => new Date(),

    roleOf: async (uid) =>
      (await db.collection('users').doc(uid).get()).get('role') as string | undefined,

    takeQuota: (uid, now, limit) => db.runTransaction(async (tx) => {
      const ref = db.collection('aiUsage').doc(usageId(uid, now));
      const count = ((await tx.get(ref)).get('count') as number | undefined) ?? 0;
      if (count >= limit) return false;
      tx.set(ref, { uid, count: FieldValue.increment(1), updatedAt: FieldValue.serverTimestamp() },
        { merge: true });
      return true;
    }),

    loadData: async (now) => {
      const { from, to } = scheduleWindow(now);
      const { year, month } = mytMonth(now);
      const [students, classes, payments] = await Promise.all([
        db.collection('students').get(),
        db.collection('classes')
          .where('start', '>=', Timestamp.fromDate(from))
          .where('start', '<', Timestamp.fromDate(to)).get(),
        db.collection('payments')
          .where('year', '==', year).where('month', '==', month).get(),
      ]);
      return {
        students: students.docs.map(toStudent),
        classes: classes.docs.map(toClass),
        payments: payments.docs.map(toPayment),
      };
    },

    ask: (system, prompt) => askWithFallback(
      modelList(geminiModel.value(), geminiBackups.value()),
      async (model, signal) => {
        const started = Date.now();
        const res = await new GoogleGenAI({ apiKey: geminiKey.value() }).models
          .generateContent({
            model,
            contents: prompt,
            config: {
              systemInstruction: system,
              temperature: 0.2,
              // Thinking tokens count toward this limit too, so leave room.
              maxOutputTokens: 4096,
              // Default thinking: fastest for Flash-Lite in tests (1.8 s vs
              // 4 s with LOW). MINIMAL was refused by 3.8-flash (LOGD D-02).
              abortSignal: signal,
            },
          });
        const text = res.text ?? '';
        // No question or answer text is logged (privacy), only how it went.
        console.log('Gemini reply', {
          model,
          ms: Date.now() - started,
          chars: text.length,
          finishReason: res.candidates?.[0]?.finishReason,
          blockReason: res.promptFeedback?.blockReason,
          usage: res.usageMetadata,
        });
        return text;
      },
      GEMINI_TIMEOUT_MS,
    ),
  }),
);

// ---- Push notifications (FR-17, FR-18) ----
// notifications/{id}: one message for one user, shown in the app's list.
// devices/{installationId}: the phones, each with the user logged in on it.

/** Must match the channel made in MainActivity.kt. */
const CHANNEL_ID = 'tutoriq_alerts';

/** Errors that mean the app is no longer on that phone. */
const GONE = new Set([
  'messaging/installation-id-not-registered',
  'messaging/registration-token-not-registered',
]);

async function pushToUser(draft: Draft): Promise<boolean> {
  const devices = await db.collection('devices').where('uid', '==', draft.uid).get();
  if (devices.empty) return false;
  const res = await getMessaging().sendEach(devices.docs.map((d) => ({
    fid: d.id,
    notification: { title: draft.title, body: draft.body },
    data: { id: draft.id, type: draft.type, refId: draft.refId },
    android: {
      priority: 'high' as const,
      // The same tag replaces the old one, so a repeat is not shown twice.
      notification: { channelId: CHANNEL_ID, tag: draft.id },
    },
  })));
  await Promise.all(res.responses.map(async (r, i) => {
    if (r.success) return;
    const code = r.error?.code ?? 'unknown';
    if (GONE.has(code)) await devices.docs[i].ref.delete();
    else console.error('Push failed', { type: draft.type, code });
  }));
  return res.successCount > 0;
}

const notifyDeps: NotifyDeps = {
  now: () => new Date(),
  users: async () => (await db.collection('users').get()).docs.map((d) => ({
    uid: d.id,
    role: String(d.get('role') ?? ''),
    studentId: String(d.get('studentId') ?? '').trim(),
  })),
  students: async () => (await db.collection('students').get()).docs.map(toStudent),
  payments: async (year, month) => (await db.collection('payments')
    .where('year', '==', year).where('month', '==', month).get()).docs.map(toPayment),
  classesStarting: async (from, to) => (await db.collection('classes')
    .where('start', '>', Timestamp.fromDate(from))
    .where('start', '<=', Timestamp.fromDate(to)).get()).docs.map(toClass),
  stored: async (id) => {
    const doc = await db.collection('notifications').doc(id).get();
    return doc.exists
      ? { pushed: doc.get('pushed') === true, read: doc.get('read') === true }
      : undefined;
  },
  create: async (draft) => {
    const { id, ...fields } = draft;
    await db.collection('notifications').doc(id).create({
      ...fields, read: false, pushed: false, createdAt: FieldValue.serverTimestamp(),
    });
  },
  push: pushToUser,
  markPushed: async (id) => {
    await db.collection('notifications').doc(id).update({ pushed: true });
  },
  // No names or amounts in the logs (privacy).
  onError: (type, error) => console.error('Notification failed', { type, error }),
};

const scheduleOptions = {
  region: 'asia-southeast1',
  timeZone: 'Asia/Kuching',
  memory: '256MiB' as const,
  timeoutSeconds: 120,
  // One run at a time, so two runs cannot send the same message.
  maxInstances: 1,
  concurrency: 1,
};

/** FR-18: every 5 minutes, remind students of classes in the next hour. */
export const classReminders = onSchedule(
  { ...scheduleOptions, schedule: '*/5 * * * *' },
  async () => {
    const sent = await sendClassReminders(notifyDeps);
    if (sent > 0) console.log('Class reminders sent', { sent });
  },
);

/** FR-17: every day at 9:00 AM, alert the tutor about overdue fees. */
export const overdueAlerts = onSchedule(
  { ...scheduleOptions, schedule: '0 9 * * *' },
  async () => {
    console.log('Overdue alerts sent', { sent: await sendOverdueAlerts(notifyDeps) });
  },
);
