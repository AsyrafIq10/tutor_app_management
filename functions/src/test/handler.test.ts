import { test } from 'node:test';
import assert from 'node:assert/strict';
import { HttpsError } from 'firebase-functions/v2/https';
import { Deps, GeminiBusy, GeminiTimeout, handleAsk } from '../handler';

const NOW = new Date('2026-12-22T01:00:00Z');

function deps(over: Partial<Deps> = {}): Deps & { prompts: string[]; quota: number } {
  const state = { prompts: [] as string[], quota: 0 };
  return Object.assign(state, {
    now: () => NOW,
    roleOf: async () => 'Tutor',
    takeQuota: async (_u: string, _n: Date, limit: number) => ++state.quota <= limit,
    loadData: async () => ({
      students: [{ id: 's1', name: 'Daniel Lim', monthlyFee: 240, dueDay: 5,
        isActive: true, createdAt: new Date('2026-01-01T00:00:00Z') }],
      classes: [],
      payments: [],
    }),
    ask: async (_s: string, prompt: string) => {
      state.prompts.push(prompt);
      return '[S1] still owes RM 240 (overdue).';
    },
  }, over);
}

async function code(p: Promise<unknown>): Promise<string> {
  try {
    await p;
    return 'ok';
  } catch (e) {
    assert.ok(e instanceof HttpsError);
    return e.code;
  }
}

test('TC-AI-02 the tutor gets an answer with real names put back', async () => {
  const d = deps();
  const res = await handleAsk('tutor', { question: 'Has Daniel paid?' }, d);
  assert.deepEqual(res, { answer: 'Daniel Lim still owes RM 240 (overdue).' });
  assert.ok(!d.prompts[0].includes('Daniel'));
});

test('BR-12 not logged in, or a student, is refused before Gemini is called', async () => {
  const d = deps({ roleOf: async () => 'Student' });
  assert.equal(await code(handleAsk(undefined, { question: 'hi' }, d)), 'unauthenticated');
  assert.equal(await code(handleAsk('student', { question: 'hi' }, d)), 'permission-denied');
  assert.equal(await code(handleAsk('x', { question: 'hi' }, deps({ roleOf: async () => undefined }))),
    'permission-denied');
  assert.equal(d.prompts.length, 0);
});

test('empty or very long questions are refused and do not use the quota', async () => {
  const d = deps();
  assert.equal(await code(handleAsk('tutor', { question: '  ' }, d)), 'invalid-argument');
  assert.equal(await code(handleAsk('tutor', null, d)), 'invalid-argument');
  assert.equal(await code(handleAsk('tutor', { question: 'x'.repeat(301) }, d)), 'invalid-argument');
  assert.equal(d.quota, 0);
});

test('NFR-AI-03 the 51st question of the day is refused', async () => {
  const d = deps();
  for (let i = 0; i < 50; i++) await handleAsk('tutor', { question: 'Who has class?' }, d);
  assert.equal(await code(handleAsk('tutor', { question: 'One more?' }, d)), 'resource-exhausted');
  assert.equal(d.prompts.length, 50);
});

test('TC-AI-04 / TC-AI-07 Gemini errors become clear error codes', async () => {
  const fail = (e: Error) => deps({ ask: async () => { throw e; } });
  const q = { question: 'Who has class?' };
  assert.equal(await code(handleAsk('tutor', q, fail(new GeminiTimeout()))), 'deadline-exceeded');
  assert.equal(await code(handleAsk('tutor', q, fail(new GeminiBusy()))), 'resource-exhausted');
  assert.equal(await code(handleAsk('tutor', q, fail(new Error('500')))), 'unavailable');
  assert.equal(await code(handleAsk('tutor', q, deps({ ask: async () => '  ' }))), 'internal');
});
