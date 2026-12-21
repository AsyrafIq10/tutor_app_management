// Tests for ../firestore.rules (STD TC-NF-02, TC-52).
// Run from this folder with:  npm run rules
// (starts the Firestore emulator, runs the tests, stops the emulator).
import { after, before, beforeEach, describe, test } from 'node:test';
import { readFileSync } from 'node:fs';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  addDoc,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  query,
  setDoc,
  updateDoc,
  where,
} from 'firebase/firestore';

let env;

const start = new Date('2026-12-17T10:00:00+08:00');
const end = new Date('2026-12-17T11:00:00+08:00');

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-tutoriq',
    firestore: {
      // RULES_FILE lets you try other rules, e.g. to prove the tests catch
      // open "test mode" rules. Normally the project's firestore.rules.
      rules: readFileSync(
        process.env.RULES_FILE ?? new URL('../firestore.rules', import.meta.url),
        'utf8',
      ),
      host: '127.0.0.1',
      port: 8080,
    },
  });
});

after(async () => {
  await env?.cleanup();
});

// Fresh data before every test. Written with the rules switched off, the
// same way the Admin SDK (Console, Cloud Function) would write it.
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const put = (path, data) => setDoc(doc(db, path), data);
    await Promise.all([
      put('users/tutor', { role: 'Tutor', name: 'Cath' }),
      put('users/aisyah', { role: 'Student', name: 'Aisyah', studentId: 's1' }),
      put('users/kevin', { role: 'Student', name: 'Kevin', studentId: 's2' }),
      put('users/norole', { name: 'No role yet' }),
      put('students/s1', { name: 'Aisyah Rahman', monthlyFee: 150, dueDay: 10 }),
      put('students/s2', { name: 'Kevin Wong', monthlyFee: 180, dueDay: 15 }),
      put('classes/c1', { title: 'HSK 1', studentIds: ['s1'], start, end }),
      put('classes/c2', { title: 'HSK 3', studentIds: ['s2'], start, end }),
      put('classes/c1/attendance/s1', { status: 'present' }),
      put('payments/p1', { studentId: 's1', amount: 150, year: 2026, month: 12, method: 'cash' }),
      put('payments/p2', { studentId: 's2', amount: 180, year: 2026, month: 12, method: 'qr' }),
      put('progress/e1', { studentId: 's1', note: 'Tones improving' }),
      put('progress/e2', { studentId: 's2', note: 'Needs more practice' }),
      put('materials/m1', { title: 'HSK 1 notes', studentIds: ['s1'] }),
      put('materials/m2', { title: 'HSK 3 notes', studentIds: ['s2'] }),
    ]);
  });
});

const tutor = () => env.authenticatedContext('tutor').firestore();
const aisyah = () => env.authenticatedContext('aisyah').firestore();
const outsider = () => env.authenticatedContext('stranger').firestore();
const noRole = () => env.authenticatedContext('norole').firestore();
const guest = () => env.unauthenticatedContext().firestore();

const ALL_DOCS = [
  'users/tutor',
  'students/s1',
  'classes/c1',
  'classes/c1/attendance/s1',
  'payments/p1',
  'progress/e1',
  'materials/m1',
];

describe('TC-NF-02 unauthenticated access is blocked', () => {
  for (const path of ALL_DOCS) {
    test(`guest cannot read ${path}`, async () => {
      await assertFails(getDoc(doc(guest(), path)));
    });
  }

  test('guest cannot list students or write anything', async () => {
    await assertFails(getDocs(collection(guest(), 'students')));
    await assertFails(setDoc(doc(guest(), 'students/s9'),
      { name: 'Hacker', monthlyFee: 1, dueDay: 1 }));
  });
});

describe('TC-NF-02 accounts without a role are blocked', () => {
  for (const path of ALL_DOCS) {
    test(`outsider (no users document) cannot read ${path}`, async () => {
      await assertFails(getDoc(doc(outsider(), path)));
    });
  }

  test('user with a document but no role reads only their own profile', async () => {
    await assertSucceeds(getDoc(doc(noRole(), 'users/norole')));
    await assertFails(getDoc(doc(noRole(), 'students/s1')));
  });
});

describe('Nobody can give themselves a role', () => {
  test('outsider cannot create users/{own uid} as Tutor', async () => {
    await assertFails(setDoc(doc(outsider(), 'users/stranger'), { role: 'Tutor' }));
  });

  test('student cannot change their own role', async () => {
    await assertFails(updateDoc(doc(aisyah(), 'users/aisyah'), { role: 'Tutor' }));
  });

  test('student cannot point their account at another student', async () => {
    await assertFails(updateDoc(doc(aisyah(), 'users/aisyah'), { studentId: 's2' }));
  });

  test('even the tutor cannot write users from the app', async () => {
    await assertFails(setDoc(doc(tutor(), 'users/new'), { role: 'Student' }));
  });
});

describe('TC-NF-02 a student cannot read tutor or other students\' data', () => {
  const blocked = [
    'users/tutor',
    'users/kevin',
    'students/s2',
    'classes/c2',
    'payments/p2',
    'progress/e2',
  ];
  for (const path of blocked) {
    test(`Aisyah cannot read ${path}`, async () => {
      await assertFails(getDoc(doc(aisyah(), path)));
    });
  }

  test('Aisyah cannot list all students or all payments', async () => {
    await assertFails(getDocs(collection(aisyah(), 'students')));
    await assertFails(getDocs(collection(aisyah(), 'payments')));
  });

  test('Aisyah cannot read Kevin\'s attendance in her own class', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), 'classes/c1/attendance/s2'), { status: 'absent' }));
    await assertFails(getDoc(doc(aisyah(), 'classes/c1/attendance/s2')));
  });

  test('TC-52 Aisyah cannot open another class\'s material', async () => {
    await assertFails(getDoc(doc(aisyah(), 'materials/m2')));
  });
});

describe('A student can read their own data (read-only role)', () => {
  test('own profile, student record, class and attendance', async () => {
    const db = aisyah();
    await assertSucceeds(getDoc(doc(db, 'users/aisyah')));
    await assertSucceeds(getDoc(doc(db, 'students/s1')));
    await assertSucceeds(getDoc(doc(db, 'classes/c1')));
    await assertSucceeds(getDoc(doc(db, 'classes/c1/attendance/s1')));
  });

  test('own payments, progress and materials through filtered queries', async () => {
    const db = aisyah();
    await assertSucceeds(getDocs(
      query(collection(db, 'payments'), where('studentId', '==', 's1'))));
    await assertSucceeds(getDocs(
      query(collection(db, 'progress'), where('studentId', '==', 's1'))));
    await assertSucceeds(getDocs(
      query(collection(db, 'classes'), where('studentIds', 'array-contains', 's1'))));
    await assertSucceeds(getDoc(doc(db, 'materials/m1')));
  });

  test('the student home screen reads work, and only for their own id', async () => {
    // Same reads as lib/features/student/student_portal_provider.dart.
    const db = aisyah();
    await assertSucceeds(getDoc(doc(db, 'users/aisyah')));
    await assertSucceeds(getDoc(doc(db, 'students/s1')));
    await assertSucceeds(getDocs(
      query(collection(db, 'classes'), where('studentIds', 'array-contains', 's1'))));
    await assertSucceeds(getDoc(doc(db, 'classes/c1/attendance/s1')));
    await assertSucceeds(getDocs(
      query(collection(db, 'payments'), where('studentId', '==', 's1'))));
    // Asking for Kevin's (s2) data the same way is refused.
    await assertFails(getDoc(doc(db, 'students/s2')));
    await assertFails(getDocs(
      query(collection(db, 'classes'), where('studentIds', 'array-contains', 's2'))));
    await assertFails(getDoc(doc(db, 'classes/c2/attendance/s2')));
    await assertFails(getDocs(
      query(collection(db, 'payments'), where('studentId', '==', 's2'))));
  });

  test('cannot write anything', async () => {
    const db = aisyah();
    await assertFails(updateDoc(doc(db, 'students/s1'), { monthlyFee: 1 }));
    await assertFails(updateDoc(doc(db, 'classes/c1'), { title: 'Mine' }));
    await assertFails(setDoc(doc(db, 'classes/c1/attendance/s1'), { status: 'present' }));
    await assertFails(addDoc(collection(db, 'payments'),
      { studentId: 's1', amount: 150, year: 2026, month: 11, method: 'cash' }));
    await assertFails(updateDoc(doc(db, 'payments/p1'), { amount: 1 }));
    await assertFails(deleteDoc(doc(db, 'payments/p1')));
    await assertFails(addDoc(collection(db, 'progress'),
      { studentId: 's1', note: 'I did great' }));
    await assertFails(setDoc(doc(db, 'materials/m3'), { studentIds: ['s1'] }));
  });
});

describe('The tutor manages business data within the rules', () => {
  test('reads everything', async () => {
    const db = tutor();
    for (const path of [...ALL_DOCS, 'users/kevin', 'payments/p2', 'materials/m2']) {
      await assertSucceeds(getDoc(doc(db, path)));
    }
    await assertSucceeds(getDocs(collection(db, 'students')));
  });

  test('adds a valid student; rejects bad fee or due day', async () => {
    const db = tutor();
    await assertSucceeds(setDoc(doc(db, 'students/s3'),
      { name: 'Mei Ling Tan', monthlyFee: 200, dueDay: 20 }));
    await assertFails(setDoc(doc(db, 'students/s4'),
      { name: 'Bad Fee', monthlyFee: 0, dueDay: 10 }));
    await assertFails(setDoc(doc(db, 'students/s5'),
      { name: 'Bad Day', monthlyFee: 150, dueDay: 31 }));
    await assertFails(setDoc(doc(db, 'students/s6'),
      { name: '   ', monthlyFee: 150, dueDay: 10 }));
  });

  test('BR-10 students are never deleted (deactivate instead)', async () => {
    await assertFails(deleteDoc(doc(tutor(), 'students/s1')));
    await assertSucceeds(updateDoc(doc(tutor(), 'students/s1'), { isActive: false }));
  });

  test('FR-06 class end must be after start', async () => {
    const db = tutor();
    await assertSucceeds(setDoc(doc(db, 'classes/c3'),
      { title: 'OK', studentIds: ['s1'], start, end }));
    await assertFails(setDoc(doc(db, 'classes/c4'),
      { title: 'Equal', studentIds: ['s1'], start, end: start }));
    await assertFails(setDoc(doc(db, 'classes/c5'),
      { title: 'Backwards', studentIds: ['s1'], start: end, end: start }));
    await assertFails(deleteDoc(doc(db, 'classes/c1')));
  });

  test('FR-08 attendance status must be present, late or absent', async () => {
    const db = tutor();
    await assertSucceeds(setDoc(doc(db, 'classes/c1/attendance/s1'), { status: 'late' }));
    await assertFails(setDoc(doc(db, 'classes/c1/attendance/s1'), { status: 'sick' }));
  });

  test('FR-10 payment amount must be more than 0, method cash or QR', async () => {
    const db = tutor();
    await assertSucceeds(addDoc(collection(db, 'payments'),
      { studentId: 's1', amount: 0.01, year: 2026, month: 11, method: 'cash' }));
    await assertSucceeds(addDoc(collection(db, 'payments'),
      { studentId: 's1', amount: 80, year: 2026, month: 11, method: 'qr' }));
    await assertFails(addDoc(collection(db, 'payments'),
      { studentId: 's1', amount: 0, year: 2026, month: 10, method: 'cash' }));
    await assertFails(addDoc(collection(db, 'payments'),
      { studentId: 's1', amount: '150', year: 2026, month: 10, method: 'cash' }));
    await assertFails(addDoc(collection(db, 'payments'),
      { studentId: 's1', amount: 150, year: 2026, month: 10, method: 'card' }));
    await assertFails(addDoc(collection(db, 'payments'),
      { studentId: 's1', amount: 150, year: 2026, month: 10 }));
  });

  test('FR-10 the tutor can edit and delete a payment to fix a mistake', async () => {
    const db = tutor();
    await assertSucceeds(updateDoc(doc(db, 'payments/p1'),
      { amount: 120, method: 'qr' }));
    await assertFails(updateDoc(doc(db, 'payments/p1'), { amount: -5, method: 'qr' }));
    await assertSucceeds(deleteDoc(doc(db, 'payments/p1')));
  });

  test('FR-15 progress notes are append-only and not empty', async () => {
    const db = tutor();
    await assertSucceeds(addDoc(collection(db, 'progress'),
      { studentId: 's1', note: 'Learned 20 new characters' }));
    await assertFails(addDoc(collection(db, 'progress'), { studentId: 's1', note: '  ' }));
    await assertFails(updateDoc(doc(db, 'progress/e1'), { note: 'Edited' }));
    await assertFails(deleteDoc(doc(db, 'progress/e1')));
  });

  test('documents shaped exactly like the app writes them are accepted', async () => {
    // Same fields as lib/data/firestore/firestore_mappers.dart.
    const db = tutor();
    await assertSucceeds(setDoc(doc(db, 'students/s9'), {
      name: 'Daniel Lim', phone: '012-345 6789', ageGroup: 'teen', level: 'HSK 2',
      classType: 'oneToOne', monthlyFee: 240.5, dueDay: 10, createdAt: start,
      notes: '', isActive: true,
    }));
    await assertSucceeds(setDoc(doc(db, 'classes/c9'), {
      title: 'HSK 1 Group', start, end, type: 'group', location: 'Online',
      studentIds: ['s1', 's9'], isCancelled: false, conflictIds: [],
    }));
    await assertSucceeds(setDoc(doc(db, 'classes/c9/attendance/s9'),
      { studentId: 's9', status: 'absent', markedAt: end }));
    await assertSucceeds(setDoc(doc(db, 'payments/p9'), {
      studentId: 's9', year: 2026, month: 12, amount: 100, paidOn: start,
      recordedAt: end, method: 'qr', isDeposit: true, receiptLocalPath: null,
      note: 'Deposit',
    }));
    await assertSucceeds(setDoc(doc(db, 'progress/e9'), {
      studentId: 's9', lessonDate: start, note: 'Tones much better', createdAt: end,
    }));
  });

  test('anything outside the listed collections is denied', async () => {
    await assertFails(setDoc(doc(tutor(), 'secrets/x'), { a: 1 }));
    await assertFails(getDoc(doc(tutor(), 'secrets/x')));
  });
});
