// TutorIQ Cloud Functions.
// aiProxy: the tutor's chatbot (FR-AI-01, FR-AI-02). The Gemini key is a
// Cloud Functions secret (NFR-AI-01): it is never in the app or the repo.
import { initializeApp } from 'firebase-admin/app';
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { defineSecret, defineString } from 'firebase-functions/params';
import { onCall } from 'firebase-functions/v2/https';
import { GoogleGenAI } from '@google/genai';
import { askWithFallback, modelList } from './gemini';
import { handleAsk } from './handler';
import { ClassRec, PaymentRec, StudentRec, mytMonth, scheduleWindow, usageId } from './logic';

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
        students: students.docs.map((d): StudentRec => ({
          id: d.id,
          name: String(d.get('name') ?? ''),
          monthlyFee: Number(d.get('monthlyFee') ?? 0),
          dueDay: Number(d.get('dueDay') ?? 1),
          isActive: d.get('isActive') !== false,
          createdAt: toDate(d.get('createdAt')),
        })),
        classes: classes.docs.map((d): ClassRec => ({
          id: d.id,
          title: String(d.get('title') ?? ''),
          start: toDate(d.get('start')),
          end: toDate(d.get('end')),
          type: String(d.get('type') ?? ''),
          location: String(d.get('location') ?? ''),
          studentIds: (d.get('studentIds') as string[] | undefined) ?? [],
          isCancelled: d.get('isCancelled') === true,
        })),
        payments: payments.docs.map((d): PaymentRec => ({
          studentId: String(d.get('studentId') ?? ''),
          year: Number(d.get('year')),
          month: Number(d.get('month')),
          amount: Number(d.get('amount') ?? 0),
        })),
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
