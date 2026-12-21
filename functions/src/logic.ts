// Pure logic for the aiProxy chatbot (FR-AI-01, FR-AI-02).
// No Firebase or network code here, so all of it is unit tested.

/** Malaysia is UTC+8 all year (no daylight saving). */
const MYT_OFFSET_MS = 8 * 60 * 60 * 1000;
const DAY_MS = 24 * 60 * 60 * 1000;

export const MAX_QUESTION_LENGTH = 300;
export const DAILY_LIMIT = 50;

export interface StudentRec {
  id: string;
  name: string;
  monthlyFee: number;
  dueDay: number;
  isActive: boolean;
  createdAt: Date;
}

export interface ClassRec {
  id: string;
  title: string;
  start: Date;
  end: Date;
  type: string;
  location: string;
  studentIds: string[];
  isCancelled: boolean;
}

export interface PaymentRec {
  studentId: string;
  year: number;
  month: number;
  amount: number;
}

export type FeeStatus = 'unpaid' | 'deposit' | 'overdue';

export interface Unpaid {
  student: StudentRec;
  remaining: number;
  dueDate: Date; // midnight UTC of the due day (a calendar date)
  status: FeeStatus;
}

// ---- Malaysia time ----

/** The same instant shifted to Malaysia time; read it with getUTC*(). */
export function toMyt(d: Date): Date {
  return new Date(d.getTime() + MYT_OFFSET_MS);
}

/** Year and month (1 to 12) of [d] in Malaysia. */
export function mytMonth(d: Date): { year: number; month: number } {
  const m = toMyt(d);
  return { year: m.getUTCFullYear(), month: m.getUTCMonth() + 1 };
}

/** This week (from Monday) and next week, as real UTC instants. */
export function scheduleWindow(now: Date): { from: Date; to: Date } {
  const m = toMyt(now);
  const mondayOffset = (m.getUTCDay() + 6) % 7; // Monday = 0
  const mondayLocal = Date.UTC(
    m.getUTCFullYear(), m.getUTCMonth(), m.getUTCDate() - mondayOffset);
  const from = new Date(mondayLocal - MYT_OFFSET_MS);
  return { from, to: new Date(from.getTime() + 14 * DAY_MS) };
}

const DAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday',
  'Friday', 'Saturday'];
const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December'];

/** "Tuesday, 22 December 2026" in Malaysia time. */
export function longDate(d: Date): string {
  const m = toMyt(d);
  return `${DAYS[m.getUTCDay()]}, ${m.getUTCDate()} ` +
    `${MONTHS[m.getUTCMonth()]} ${m.getUTCFullYear()}`;
}

/** "10:30 AM" in Malaysia time. */
export function clock(d: Date): string {
  const m = toMyt(d);
  const h = m.getUTCHours();
  const min = m.getUTCMinutes().toString().padStart(2, '0');
  return `${h % 12 === 0 ? 12 : h % 12}:${min} ${h < 12 ? 'AM' : 'PM'}`;
}

/** "10 Dec" for a calendar date made with Date.UTC. */
function shortDay(utcDate: Date): string {
  return `${utcDate.getUTCDate()} ${MONTHS[utcDate.getUTCMonth()].slice(0, 3)}`;
}

// ---- FR-AI-02: unpaid fees (same rules as the app's Payments tab) ----

const cents = (rm: number) => Math.round(rm * 100);

/**
 * Active students added by [year]/[month] who have not paid that month's
 * fee in full, earliest due date first.
 * Status: overdue after the due date, else deposit (part paid) or unpaid.
 */
export function unpaidFor(
  students: StudentRec[],
  payments: PaymentRec[],
  year: number,
  month: number,
  now: Date,
): Unpaid[] {
  const t = toMyt(now);
  const today = Date.UTC(t.getUTCFullYear(), t.getUTCMonth(), t.getUTCDate());
  const result: Unpaid[] = [];
  for (const s of students) {
    if (!s.isActive) continue;
    const joined = mytMonth(s.createdAt);
    if (joined.year * 12 + joined.month > year * 12 + month) continue;
    const paid = payments
      .filter((p) => p.studentId === s.id && p.year === year && p.month === month)
      .reduce((sum, p) => sum + cents(p.amount), 0);
    const fee = cents(s.monthlyFee);
    if (paid >= fee) continue;
    const due = Date.UTC(year, month - 1, s.dueDay);
    result.push({
      student: s,
      remaining: (fee - paid) / 100,
      dueDate: new Date(due),
      status: today > due ? 'overdue' : paid > 0 ? 'deposit' : 'unpaid',
    });
  }
  return result.sort((a, b) =>
    a.dueDate.getTime() - b.dueDate.getTime() ||
    a.student.name.localeCompare(b.student.name));
}

// ---- NFR-AI-04: privacy ----

const PHONE_MASK = '[phone removed]';
const IC_MASK = '[IC removed]';
const IC = /\b\d{6}-?\d{2}-?\d{4}\b/g;
const DIGIT_RUN = /\+?\d[\d\s-]*\d/g;

/** Removes phone numbers and Malaysian IC numbers (same rule as the app). */
export function scrubPii(text: string): string {
  return text.replace(IC, IC_MASK).replace(DIGIT_RUN, (run) =>
    run.replace(/\D/g, '').length >= 9 ? PHONE_MASK : run);
}

const escapeRe = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/** A name or name word, not inside a longer word. */
const wordRe = (w: string) =>
  new RegExp(`(?<![\\p{L}\\p{N}])${escapeRe(w)}(?![\\p{L}\\p{N}])`, 'giu');

/**
 * Hides student names from Gemini. Each student gets a code like [S1].
 * Names in the question and the data become codes; codes in Gemini's
 * answer become names again.
 */
export class NameMasker {
  private readonly codes = new Map<string, string>(); // student id -> [S1]
  private readonly names = new Map<string, string>(); // S1 -> full name
  private readonly rules: { re: RegExp; to: string }[] = [];

  constructor(students: { id: string; name: string }[]) {
    const sorted = [...students]
      .filter((s) => s.name.trim() !== '')
      .sort((a, b) => a.name.localeCompare(b.name) || a.id.localeCompare(b.id));
    sorted.forEach((s, i) => {
      this.codes.set(s.id, `[S${i + 1}]`);
      this.names.set(`S${i + 1}`, s.name.trim());
    });

    // Full names first (longest first), then single name words.
    const full = sorted
      .map((s) => ({ name: s.name.trim(), code: this.codes.get(s.id)! }))
      .sort((a, b) => b.name.length - a.name.length);
    for (const f of full) this.rules.push({ re: wordRe(f.name), to: f.code });

    const byWord = new Map<string, Set<string>>();
    for (const f of full) {
      for (const w of f.name.split(/\s+/)) {
        if (w.length < 2) continue;
        const key = w.toLowerCase();
        if (!byWord.has(key)) byWord.set(key, new Set());
        byWord.get(key)!.add(f.code);
      }
    }
    for (const [w, codes] of byWord) {
      const sortedCodes = [...codes].sort(
        (a, b) => Number(a.slice(2, -1)) - Number(b.slice(2, -1)));
      this.rules.push({ re: wordRe(w), to: sortedCodes.join(' or ') });
    }
  }

  code(studentId: string): string | undefined {
    return this.codes.get(studentId);
  }

  mask(text: string): string {
    return this.rules.reduce((t, r) => t.replace(r.re, r.to), text);
  }

  unmask(text: string): string {
    return text.replace(/\[?\bS(\d+)\b\]?/g, (m, n: string) =>
      this.names.get(`S${n}`) ?? m);
  }
}

// ---- Prompt ----

export const SYSTEM_PROMPT = [
  'You are the TutorIQ assistant for an independent Mandarin tutor in Malaysia.',
  'Answer the tutor\'s question using ONLY the JSON data given.',
  'Students appear as codes like [S1]. Always write a student as their code,',
  'exactly as given, including the square brackets. Never invent names.',
  'If the data does not answer the question, say you can only answer about',
  'class schedules for this week and next week, and this month\'s unpaid fees.',
  'Never guess. Keep answers short, in plain text with simple "-" lists,',
  'no tables and no markdown bold. Money is in RM. Times are Malaysia time.',
].join(' ');

const TYPE_LABELS: Record<string, string> = {
  oneToOne: 'One-to-one',
  group: 'Group',
};

export interface ChatData {
  now: Date;
  students: StudentRec[];
  classes: ClassRec[];
  payments: PaymentRec[];
}

/** The text sent to Gemini: data with codes instead of names, then the question. */
export function buildPrompt(question: string, data: ChatData): {
  prompt: string;
  masker: NameMasker;
} {
  const masker = new NameMasker(data.students);
  const code = (id: string) => masker.code(id) ?? '[unknown student]';
  const { year, month } = mytMonth(data.now);
  const unpaid = unpaidFor(data.students, data.payments, year, month, data.now);
  const total = unpaid.reduce((sum, u) => sum + cents(u.remaining), 0) / 100;

  const json = {
    today: longDate(data.now),
    activeStudents: data.students.filter((s) => s.isActive).map((s) => code(s.id)),
    classesThisWeekAndNextWeek: data.classes
      .filter((c) => !c.isCancelled)
      .sort((a, b) => a.start.getTime() - b.start.getTime())
      .map((c) => ({
        date: longDate(c.start),
        time: `${clock(c.start)} to ${clock(c.end)}`,
        title: masker.mask(c.title),
        type: TYPE_LABELS[c.type] ?? c.type,
        location: masker.mask(c.location),
        students: c.studentIds.map(code),
      })),
    unpaidThisMonth: {
      month: `${MONTHS[month - 1]} ${year}`,
      count: unpaid.length,
      totalStillOwedRm: total,
      students: unpaid.map((u) => ({
        student: code(u.student.id),
        stillOwesRm: u.remaining,
        due: shortDay(u.dueDate),
        status: u.status,
      })),
    },
  };
  const masked = masker.mask(scrubPii(question.trim()));
  return {
    prompt: `DATA:\n${JSON.stringify(json, null, 1)}\n\nQUESTION:\n${masked}`,
    masker,
  };
}

/** Checks the question the app sent. Returns an error message or null. */
export function questionProblem(question: unknown): string | null {
  if (typeof question !== 'string' || question.trim() === '') {
    return 'Type a question first.';
  }
  if (question.trim().length > MAX_QUESTION_LENGTH) {
    return `Keep the question under ${MAX_QUESTION_LENGTH} characters.`;
  }
  return null;
}

/** The daily usage record id, e.g. "uid_2026-12-22" (Malaysia date). */
export function usageId(uid: string, now: Date): string {
  return `${uid}_${toMyt(now).toISOString().slice(0, 10)}`;
}
