import { test } from 'node:test';
import assert from 'node:assert/strict';
import { askWithFallback, modelList } from '../gemini';
import { GeminiBusy, GeminiTimeout } from '../handler';

const httpError = (status: number, message = 'error') =>
  Object.assign(new Error(message), { status });

test('D-03 a busy model (503) falls back to the next one', async () => {
  const tried: string[] = [];
  const answer = await askWithFallback(['main', 'backup'], async (model) => {
    tried.push(model);
    if (model === 'main') throw httpError(503, 'high demand');
    return 'answer from backup';
  }, 1000);
  assert.equal(answer, 'answer from backup');
  assert.deepEqual(tried, ['main', 'backup']);
});

test('all models busy gives "busy"; a missing model (404) is skipped', async () => {
  await assert.rejects(askWithFallback(['a', 'b', 'c'], async (m) => {
    throw httpError(m === 'b' ? 404 : m === 'a' ? 503 : 429);
  }, 1000), GeminiBusy);
});

test('other errors stop at once; too slow is a timeout', async () => {
  let calls = 0;
  await assert.rejects(askWithFallback(['a', 'b'], async () => {
    calls++;
    throw httpError(400, 'bad request');
  }, 1000), /bad request/);
  assert.equal(calls, 1);

  await assert.rejects(askWithFallback(['slow'], (_m, signal) =>
    new Promise((_resolve, reject) => {
      signal.addEventListener('abort', () => reject(new Error('aborted')));
    }), 30), GeminiTimeout);
});

test('model list from settings', () => {
  assert.deepEqual(modelList('main', ' b, ,c,main '), ['main', 'b', 'c']);
  assert.deepEqual(modelList('main', ''), ['main']);
});
