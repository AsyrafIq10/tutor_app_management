import { test } from 'node:test';
import assert from 'node:assert/strict';
import { ClassRec, PaymentRec, StudentRec } from '../logic';
import {
  Draft, NotifyDeps, Stored, UserRec, formatRm, monthsToCheck, overdueDrafts,
  reminderDrafts, sendClassReminders, sendOverdueAlerts,
} from '../notifications';

/** A Malaysia date and time. */
const myt = (s: string) => new Date(`${s}+08:00`);

const USERS: UserRec[] = [
  { uid: 'tutor', role: 'Tutor', studentId: '' },
  { uid: 'aisyah', role: 'Student', studentId: 's1' },
  { uid: 'kevin', role: 'Student', studentId: 's2' },
  { uid: 'unlinked', role: 'Student', studentId: '' },
];

const student = (id: string, name: string, over: Partial<StudentRec> = {}): StudentRec => ({
  id, name, monthlyFee: 150, dueDay: 10, isActive: true,
  createdAt: myt('2026-01-05T10:00:00'), ...over,
});

const lesson = (over: Partial<ClassRec> = {}): ClassRec => ({
  id: 'c1', title: 'HSK 1', start: myt('2026-12-28T09:00:00'),
  end: myt('2026-12-28T10:00:00'), type: 'group', location: 'Room 2',
  studentIds: ['s1'], isCancelled: false, ...over,
});

const paid = (studentId: string, month: number, amount: number, year = 2026): PaymentRec =>
  ({ studentId, year, month, amount });

/** Keeps everything in memory, like Firestore and FCM would. */
function world(init: {
  now: string; classes?: ClassRec[]; students?: StudentRec[]; payments?: PaymentRec[];
}) {
  const w = {
    now: myt(init.now),
    classes: init.classes ?? [],
    payments: init.payments ?? [],
    docs: new Map<string, Stored>(),
    pushes: [] as Draft[],
    errors: 0,
    userReads: 0,
    pushResult: (_d: Draft): boolean => true,
  };
  const deps: NotifyDeps = {
    now: () => w.now,
    users: async () => { w.userReads++; return USERS; },
    students: async () => init.students ?? [],
    payments: async (y, m) => w.payments.filter((p) => p.year === y && p.month === m),
    classesStarting: async (from, to) =>
      w.classes.filter((c) => c.start > from && c.start <= to),
    stored: async (id) => w.docs.get(id),
    create: async (d) => { w.docs.set(d.id, { pushed: false, read: false }); },
    push: async (d) => {
      const ok = w.pushResult(d);
      if (ok) w.pushes.push(d);
      return ok;
    },
    markPushed: async (id) => { w.docs.get(id)!.pushed = true; },
    onError: () => { w.errors++; },
  };
  return { w, deps };
}

// ---- FR-18 ----

test('TC-28 a 9:00 class gives its students one reminder at 8:00 with the location', async () => {
  const { w, deps } = world({ now: '2026-12-28T07:55:00', classes: [lesson()] });
  await sendClassReminders(deps);
  assert.equal(w.pushes.length, 0, 'too early at 7:55');

  w.now = myt('2026-12-28T08:00:00');
  await sendClassReminders(deps);
  assert.deepEqual(w.pushes.map((p) => p.uid), ['aisyah']);
  assert.equal(w.pushes[0].title, 'Class at 9:00 AM');
  assert.equal(w.pushes[0].body,
    'HSK 1, Monday, 28 December 2026, 9:00 AM to 10:00 AM. Location: Room 2');

  for (const t of ['08:05', '08:30', '08:55', '09:00']) {
    w.now = myt(`2026-12-28T${t}:00`);
    await sendClassReminders(deps);
  }
  assert.equal(w.pushes.length, 1, 'never sent twice');
});

test('TC-29 a cancelled class sends nothing', async () => {
  const { w, deps } = world({
    now: '2026-12-28T08:00:00', classes: [lesson({ isCancelled: true })] });
  await sendClassReminders(deps);
  assert.equal(w.pushes.length, 0);
  assert.equal(w.docs.size, 0);
});

test('TC-29 a class moved to 11:00 is reminded at 10:00, not at 8:00', async () => {
  const moved = lesson({ start: myt('2026-12-28T11:00:00'), end: myt('2026-12-28T12:00:00') });
  const { w, deps } = world({ now: '2026-12-28T08:00:00', classes: [moved] });
  await sendClassReminders(deps);
  assert.equal(w.pushes.length, 0);
  w.now = myt('2026-12-28T10:00:00');
  await sendClassReminders(deps);
  assert.equal(w.pushes[0].title, 'Class at 11:00 AM');
});

test('TC-29 moved after its reminder was sent: a new reminder with the new time', async () => {
  const { w, deps } = world({ now: '2026-12-28T08:00:00', classes: [lesson()] });
  await sendClassReminders(deps);
  w.classes = [lesson({ start: myt('2026-12-28T11:00:00') })];
  w.now = myt('2026-12-28T10:00:00');
  await sendClassReminders(deps);
  assert.deepEqual(w.pushes.map((p) => p.title), ['Class at 9:00 AM', 'Class at 11:00 AM']);
});

test('FR-18 only linked students of that class; no location means no "Location"', () => {
  const drafts = reminderDrafts(
    [lesson({ studentIds: ['s2', ''], location: ' ' })], USERS, myt('2026-12-28T08:30:00'));
  assert.deepEqual(drafts.map((d) => d.uid), ['kevin']);
  assert.ok(!drafts[0].body.includes('Location'));
});

test('FR-18 the users are not read when no class is near', async () => {
  const { w, deps } = world({ now: '2026-12-28T08:00:00' });
  await sendClassReminders(deps);
  assert.equal(w.userReads, 0);
});

// ---- FR-17 ----

test('TC-27 two overdue students give the tutor two alerts with name and amount', async () => {
  const { w, deps } = world({
    now: '2026-12-11T09:00:00',
    students: [student('s1', 'Aisyah Rahman'), student('s2', 'Kevin Wong', { monthlyFee: 1200 }),
      student('s3', 'Mei Ling')],
    payments: [paid('s1', 11, 150), paid('s2', 11, 1200), paid('s3', 11, 150),
      paid('s2', 12, 200), paid('s3', 12, 150)],
  });
  await sendOverdueAlerts(deps);
  assert.deepEqual(w.pushes.map((p) => [p.uid, p.body]), [
    ['tutor', 'Aisyah Rahman still owes RM 150 for December 2026'],
    ['tutor', 'Kevin Wong still owes RM 1,000 for December 2026'],
  ]);
  assert.equal(w.docs.size, 2, 'both are recorded');

  w.now = myt('2026-12-12T09:00:00');
  await sendOverdueAlerts(deps);
  assert.equal(w.pushes.length, 2, 'one alert per student and month');
});

test('BR-08 not overdue on the due day itself, only after it', () => {
  const at = (s: string) => overdueDrafts([student('s1', 'A')], [paid('s1', 11, 150)], USERS, myt(s));
  assert.equal(at('2026-12-10T23:59:00').length, 0);
  assert.equal(at('2026-12-11T00:01:00').length, 1);
});

test('FR-17 a fee due on 28 February is alerted on 1 March', () => {
  const s = [student('s1', 'A', { dueDay: 28 })];
  const drafts = overdueDrafts(s, [], USERS, myt('2027-03-01T09:00:00'));
  assert.deepEqual(drafts.map((d) => d.id), ['overdue_s1_2027-02_tutor']);
});

test('FR-17 in January, last month is December of the year before', () => {
  assert.deepEqual(monthsToCheck(myt('2027-01-01T09:00:00')),
    [{ year: 2026, month: 12 }, { year: 2027, month: 1 }]);
});

test('BR-10 no alert for a deactivated student, or for months before joining', () => {
  const s = [student('s1', 'A', { isActive: false }),
    student('s2', 'B', { createdAt: myt('2026-12-01T10:00:00') })];
  const drafts = overdueDrafts(s, [], USERS, myt('2026-12-20T09:00:00'));
  assert.deepEqual(drafts.map((d) => d.id), ['overdue_s2_2026-12_tutor']);
});

// ---- Delivery ----

test('FR-17 a failed alert is tried again on the next daily run', async () => {
  const { w, deps } = world({ now: '2026-12-11T09:00:00',
    students: [student('s1', 'A')], payments: [paid('s1', 11, 150)] });
  w.pushResult = () => { throw new Error('FCM is down'); };
  await sendOverdueAlerts(deps);
  assert.equal(w.errors, 1);
  assert.equal(w.docs.size, 1, 'still in the in-app list');

  w.pushResult = () => true;
  w.now = myt('2026-12-12T09:00:00');
  await sendOverdueAlerts(deps);
  assert.equal(w.pushes.length, 1);
  assert.equal(w.docs.size, 1, 'no second entry in the list');
});

test('one failure does not stop the others', async () => {
  const { w, deps } = world({ now: '2026-12-28T08:00:00',
    classes: [lesson({ studentIds: ['s1', 's2'] })] });
  w.pushResult = (d) => { if (d.uid === 'aisyah') throw new Error('x'); return true; };
  await sendClassReminders(deps);
  assert.deepEqual(w.pushes.map((p) => p.uid), ['kevin']);
});

test('no phone yet: not pushed after the user has read it in the app', async () => {
  const { w, deps } = world({ now: '2026-12-28T08:00:00', classes: [lesson()] });
  w.pushResult = () => false;
  await sendClassReminders(deps);
  [...w.docs.values()][0].read = true;
  w.pushResult = () => true;
  w.now = myt('2026-12-28T08:05:00');
  await sendClassReminders(deps);
  assert.equal(w.pushes.length, 0);
});

test('amounts look like the app', () => {
  assert.equal(formatRm(1200), 'RM 1,200');
  assert.equal(formatRm(85.5), 'RM 85.5');
});
