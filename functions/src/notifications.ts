// Overdue payment alerts (FR-17) and class reminders (FR-18).
// No Firebase code here: index.ts passes in how to load, save and send,
// so all the rules below are unit tested.
import { ClassRec, PaymentRec, StudentRec, clock, longDate, mytMonth, unpaidFor } from './logic';

/** FR-18: the reminder goes out this long before the class starts. */
export const REMINDER_LEAD_MS = 60 * 60 * 1000;

export type NotificationType = 'classReminder' | 'overduePayment';

export interface UserRec {
  uid: string;
  role: string;
  studentId: string;
}

/** One message for one user. The id is fixed, so it is never sent twice. */
export interface Draft {
  id: string;
  uid: string;
  type: NotificationType;
  title: string;
  body: string;
  /** The class (FR-18) or the student (FR-17) the message is about. */
  refId: string;
}

/** What is already stored for a draft, or undefined when it is new. */
export interface Stored {
  pushed: boolean;
  read: boolean;
}

export interface NotifyDeps {
  now: () => Date;
  users: () => Promise<UserRec[]>;
  students: () => Promise<StudentRec[]>;
  /** Payments for one fee month. */
  payments: (year: number, month: number) => Promise<PaymentRec[]>;
  /** Classes that start after [from], up to and including [to]. */
  classesStarting: (from: Date, to: Date) => Promise<ClassRec[]>;
  stored: (id: string) => Promise<Stored | undefined>;
  /** Saves a new, unread, not yet pushed notification. */
  create: (draft: Draft) => Promise<void>;
  /** Sends to all the user's phones. True if at least one accepted it. */
  push: (draft: Draft) => Promise<boolean>;
  markPushed: (id: string) => Promise<void>;
  /** Called when one message fails; the others still go out. */
  onError: (type: NotificationType, error: unknown) => void;
}

const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December'];

/** 1200 -> "RM 1,200", the same as formatRm in the app. */
export const formatRm = (amount: number): string =>
  `RM ${amount.toLocaleString('en-US', { maximumFractionDigits: 2 })}`;

/**
 * FR-18: reminders for the enrolled students of [classes].
 * The start time is part of the id, so a class that is moved gets a new
 * reminder. A cancelled class gets none.
 */
export function reminderDrafts(classes: ClassRec[], users: UserRec[], now: Date): Draft[] {
  const drafts: Draft[] = [];
  for (const c of classes) {
    const wait = c.start.getTime() - now.getTime();
    if (c.isCancelled || wait <= 0 || wait > REMINDER_LEAD_MS) continue;
    for (const u of users) {
      if (u.role !== 'Student' || !u.studentId || !c.studentIds.includes(u.studentId)) continue;
      const place = c.location.trim();
      drafts.push({
        id: `class_${c.id}_${c.start.getTime()}_${u.uid}`,
        uid: u.uid,
        type: 'classReminder',
        title: `Class at ${clock(c.start)}`,
        body: `${c.title}, ${longDate(c.start)}, ${clock(c.start)} to ${clock(c.end)}` +
          (place ? `. Location: ${place}` : ''),
        refId: c.id,
      });
    }
  }
  return drafts;
}

/** This fee month and the one before it. */
export function monthsToCheck(now: Date): { year: number; month: number }[] {
  const { year, month } = mytMonth(now);
  // A fee due on the last days of a month can become overdue only after
  // that month has ended (due 28 February -> overdue on 1 March).
  const last = month === 1 ? { year: year - 1, month: 12 } : { year, month: month - 1 };
  return [last, { year, month }];
}

/**
 * FR-17: one alert for each tutor, overdue student and fee month.
 * Uses the same overdue rule as the chatbot and the Payments tab (BR-08).
 */
export function overdueDrafts(
  students: StudentRec[], payments: PaymentRec[], users: UserRec[], now: Date,
): Draft[] {
  const tutors = users.filter((u) => u.role === 'Tutor');
  const drafts: Draft[] = [];
  for (const { year, month } of monthsToCheck(now)) {
    for (const u of unpaidFor(students, payments, year, month, now)) {
      if (u.status !== 'overdue') continue;
      for (const t of tutors) {
        drafts.push({
          id: `overdue_${u.student.id}_${year}-${String(month).padStart(2, '0')}_${t.uid}`,
          uid: t.uid,
          type: 'overduePayment',
          title: 'Overdue payment',
          body: `${u.student.name} still owes ${formatRm(u.remaining)} ` +
            `for ${MONTHS[month - 1]} ${year}`,
          refId: u.student.id,
        });
      }
    }
  }
  return drafts;
}

/**
 * Saves each new message in the user's list, then sends it.
 * A message that was not delivered stays "not pushed", so the next run
 * tries again, unless the user has already read it in the app.
 */
export async function deliver(drafts: Draft[], deps: NotifyDeps): Promise<number> {
  let sent = 0;
  for (const draft of drafts) {
    try {
      const old = await deps.stored(draft.id);
      if (old && (old.pushed || old.read)) continue;
      if (!old) await deps.create(draft);
      if (await deps.push(draft)) {
        await deps.markPushed(draft.id);
        sent++;
      }
    } catch (e) {
      deps.onError(draft.type, e);
    }
  }
  return sent;
}

/** FR-18: runs every 5 minutes. */
export async function sendClassReminders(deps: NotifyDeps): Promise<number> {
  const now = deps.now();
  const classes = await deps.classesStarting(now, new Date(now.getTime() + REMINDER_LEAD_MS));
  // Most runs find no class, so do not read the users every time.
  if (!classes.some((c) => !c.isCancelled)) return 0;
  return deliver(reminderDrafts(classes, await deps.users(), now), deps);
}

/** FR-17: runs once a day. */
export async function sendOverdueAlerts(deps: NotifyDeps): Promise<number> {
  const now = deps.now();
  const [users, students, ...payments] = await Promise.all([
    deps.users(),
    deps.students(),
    ...monthsToCheck(now).map((m) => deps.payments(m.year, m.month)),
  ]);
  return deliver(overdueDrafts(students, payments.flat(), users, now), deps);
}
