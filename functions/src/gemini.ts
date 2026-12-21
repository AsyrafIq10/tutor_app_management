// Calls Gemini with backup models (LOGD D-03): if a model is overloaded
// (503), over quota (429) or missing (404), the next model is tried.
import { GeminiBusy, GeminiTimeout } from './handler';

/** One Gemini call. Throws an error with an HTTP `status` on failure. */
export type GeminiCall = (model: string, signal: AbortSignal) => Promise<string>;

const statusOf = (e: unknown) => (e as { status?: number }).status;
const messageOf = (e: unknown) => String((e as Error)?.message ?? e);

/**
 * Tries [models] in order until one answers. All tries together must finish
 * within [timeoutMs].
 */
export async function askWithFallback(
  models: string[],
  call: GeminiCall,
  timeoutMs: number,
): Promise<string> {
  const abort = new AbortController();
  const timer = setTimeout(() => abort.abort(), timeoutMs);
  let busy = false;
  try {
    for (const model of models) {
      try {
        return await call(model, abort.signal);
      } catch (e) {
        if (abort.signal.aborted) throw new GeminiTimeout();
        const status = statusOf(e);
        if (status === 503 || status === 429 || status === 500 || status === 404) {
          if (status !== 404) busy = true;
          console.warn('Gemini model skipped', { model, status });
          continue; // next model
        }
        console.error('Gemini call failed', { model, status, message: messageOf(e) });
        throw e;
      }
    }
  } finally {
    clearTimeout(timer);
  }
  if (busy) throw new GeminiBusy();
  throw new Error('No Gemini model could answer');
}

/** "a, b ,,c" -> ["a", "b", "c"], without repeats. */
export function modelList(primary: string, backups: string): string[] {
  return [...new Set([primary, ...backups.split(',')]
    .map((m) => m.trim()).filter((m) => m !== ''))];
}
