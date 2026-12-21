// The aiProxy steps, with Firebase and Gemini passed in so tests can fake them.
import { HttpsError } from 'firebase-functions/v2/https';
import {
  ChatData, DAILY_LIMIT, SYSTEM_PROMPT, buildPrompt, questionProblem,
} from './logic';

export interface Deps {
  now: () => Date;
  /** The `role` field of users/{uid}, or undefined. */
  roleOf: (uid: string) => Promise<string | undefined>;
  /** Adds one to today's count; returns false when the limit is reached. */
  takeQuota: (uid: string, now: Date, limit: number) => Promise<boolean>;
  loadData: (now: Date) => Promise<Omit<ChatData, 'now'>>;
  /** Calls Gemini. Throws GeminiTimeout or GeminiBusy on those errors. */
  ask: (system: string, prompt: string) => Promise<string>;
}

export class GeminiTimeout extends Error {}
export class GeminiBusy extends Error {}

export async function handleAsk(
  uid: string | undefined,
  data: unknown,
  deps: Deps,
): Promise<{ answer: string }> {
  if (!uid) throw new HttpsError('unauthenticated', 'Please log in again.');
  // BR-12: only the tutor can use the chatbot.
  if ((await deps.roleOf(uid)) !== 'Tutor') {
    throw new HttpsError('permission-denied', 'Only the tutor can use the chatbot.');
  }
  const question = (data as { question?: unknown } | null)?.question;
  const problem = questionProblem(question);
  if (problem) throw new HttpsError('invalid-argument', problem);

  const now = deps.now();
  // NFR-AI-03: stay inside the free quota.
  if (!(await deps.takeQuota(uid, now, DAILY_LIMIT))) {
    throw new HttpsError('resource-exhausted',
      `Daily limit of ${DAILY_LIMIT} questions reached. Try again tomorrow.`);
  }

  const { prompt, masker } = buildPrompt(question as string, {
    now, ...(await deps.loadData(now)),
  });

  let reply: string;
  try {
    reply = await deps.ask(SYSTEM_PROMPT, prompt);
  } catch (e) {
    if (e instanceof GeminiTimeout) {
      throw new HttpsError('deadline-exceeded', 'The assistant took too long.');
    }
    if (e instanceof GeminiBusy) {
      throw new HttpsError('resource-exhausted', 'The assistant is busy.');
    }
    throw new HttpsError('unavailable', 'The assistant is not available.');
  }
  const answer = masker.unmask(reply).trim().slice(0, 2000);
  if (!answer) throw new HttpsError('internal', 'The assistant gave no answer.');
  return { answer };
}
