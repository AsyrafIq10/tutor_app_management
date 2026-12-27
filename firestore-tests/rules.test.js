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
  writeBatch,
  serverTimestamp,
} from 'firebase/firestore';
import { deleteObject, getBytes, ref, uploadBytes } from 'firebase/storage';

let env;

const FUTURE = new Date('2099-01-01T00:00:00Z');
const PAST = new Date('2020-01-01T00:00:00Z');
const invite = (studentId, studentName, expiresAt) => ({
  studentId, studentName, createdAt: new Date('2026-12-01T00:00:00Z'),
  expiresAt, used: false, usedBy: null,
});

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
    storage: {
      rules: readFileSync(new URL('../storage.rules', import.meta.url), 'utf8'),
      host: '127.0.0.1',
      port: 9199,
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
  await env.clearStorage();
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
      put('materials/m1', { title: 'HSK 1 notes', kind: 'pdf', studentIds: ['s1'],
        storagePath: 'materials/m1/notes.pdf', sizeBytes: 3 }),
      put('materials/m2', { title: 'HSK 3 notes', kind: 'pdf', studentIds: ['s2'],
        storagePath: 'materials/m2/notes.pdf', sizeBytes: 3 }),
      put('devices/phone1', { uid: 'aisyah', platform: 'android', updatedAt: start }),
      put('notifications/n1', { uid: 'aisyah', title: 'Class at 9:00 AM', body: 'HSK 1', read: false }),
      put('notifications/n2', { uid: 'tutor', title: 'Overdue payment', body: 'RM 150', read: false }),
      put('invites/TQ-AAAA-AAAA', invite('s1', 'Aisyah Rahman', FUTURE)),
      put('invites/TQ-BBBB-BBBB', invite('s2', 'Kevin Wong', FUTURE)),
      put('invites/TQ-OLDD-CODE', invite('s1', 'Aisyah Rahman', PAST)),
      put('invites/TQ-USED-CODE', { ...invite('s1', 'Aisyah Rahman', FUTURE), used: true, usedBy: 'someone' }),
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
      recordedAt: serverTimestamp(), method: 'qr', isDeposit: true, receiptLocalPath: null,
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

// ---- FR-02 invite codes ----

// What the app does when a new student taps "Create account": in ONE write,
// create their own users document and mark the invite used.
const redeem = (uid, code, profile = {}, inviteChange = {}) => {
  const db = env.authenticatedContext(uid).firestore();
  const batch = writeBatch(db);
  batch.set(doc(db, `users/${uid}`), {
    role: 'Student', name: 'Aisyah Rahman', email: `${uid}@mail.com`,
    studentId: 's1', inviteCode: code, ...profile,
  });
  batch.update(doc(db, `invites/${code}`), {
    used: true, usedBy: uid, usedAt: serverTimestamp(), ...inviteChange,
  });
  return batch.commit();
};

describe('FR-02 invite codes', () => {
  test('a new account with a valid code becomes that student, once', async () => {
    await assertSucceeds(redeem('newbie', 'TQ-AAAA-AAAA'));
    const db = env.authenticatedContext('newbie').firestore();
    await assertSucceeds(getDoc(doc(db, 'students/s1')));
    await assertFails(getDoc(doc(db, 'students/s2')));
    // The code is used up: a second new account cannot use it again.
    await assertFails(redeem('newbie2', 'TQ-AAAA-AAAA'));
  });

  test('expired, used or unknown codes are refused', async () => {
    await assertFails(redeem('newbie', 'TQ-OLDD-CODE'));
    await assertFails(redeem('newbie', 'TQ-USED-CODE'));
    await assertFails(redeem('newbie', 'TQ-NOPE-NOPE'));
  });

  test('nobody can make themselves a Tutor or pick another student', async () => {
    await assertFails(redeem('newbie', 'TQ-AAAA-AAAA', { role: 'Tutor' }));
    await assertFails(redeem('newbie', 'TQ-AAAA-AAAA', { studentId: 's2' }));
    await assertFails(redeem('newbie', 'TQ-AAAA-AAAA', { name: 'Someone else' }));
    await assertFails(redeem('newbie', 'TQ-AAAA-AAAA', { admin: true }));
  });

  test('both halves are needed: profile alone or invite alone is refused', async () => {
    const db = env.authenticatedContext('newbie').firestore();
    await assertFails(setDoc(doc(db, 'users/newbie'), {
      role: 'Student', name: 'Aisyah Rahman', studentId: 's1', inviteCode: 'TQ-AAAA-AAAA',
    }));
    await assertFails(updateDoc(doc(db, 'invites/TQ-AAAA-AAAA'), {
      used: true, usedBy: 'newbie',
    }));
    // Marking it used for someone else is refused too.
    await assertFails(redeem('newbie', 'TQ-AAAA-AAAA', {}, { usedBy: 'other' }));
  });

  test('an existing account cannot use a code to switch student', async () => {
    await assertFails(redeem('aisyah', 'TQ-BBBB-BBBB',
      { name: 'Kevin Wong', studentId: 's2' }));
    await assertFails(redeem('tutor', 'TQ-BBBB-BBBB',
      { name: 'Kevin Wong', studentId: 's2' }));
  });

  test('anyone signed in can check one code, but only the tutor can list', async () => {
    await assertSucceeds(getDoc(doc(outsider(), 'invites/TQ-AAAA-AAAA')));
    await assertFails(getDoc(doc(guest(), 'invites/TQ-AAAA-AAAA')));
    await assertFails(getDocs(collection(outsider(), 'invites')));
    await assertFails(getDocs(collection(aisyah(), 'invites')));
    await assertSucceeds(getDocs(query(collection(tutor(), 'invites'),
      where('studentId', '==', 's1'))));
  });

  test('only the tutor makes and cancels codes, for real students', async () => {
    await assertSucceeds(setDoc(doc(tutor(), 'invites/TQ-NEWW-CODE'),
      invite('s2', 'Kevin Wong', FUTURE)));
    await assertFails(setDoc(doc(tutor(), 'invites/TQ-NOST-UDNT'),
      invite('s99', 'Nobody', FUTURE)));
    await assertFails(setDoc(doc(tutor(), 'invites/TQ-PAST-CODE'),
      invite('s2', 'Kevin Wong', PAST)));
    await assertFails(setDoc(doc(tutor(), 'invites/TQ-PRE0-USED'),
      { ...invite('s2', 'Kevin Wong', FUTURE), used: true }));
    await assertFails(setDoc(doc(aisyah(), 'invites/TQ-MINE-CODE'),
      invite('s1', 'Aisyah Rahman', FUTURE)));
    await assertFails(setDoc(doc(outsider(), 'invites/TQ-MINE-CODE'),
      invite('s1', 'Aisyah Rahman', FUTURE)));
    await assertFails(deleteDoc(doc(aisyah(), 'invites/TQ-AAAA-AAAA')));
    await assertSucceeds(deleteDoc(doc(tutor(), 'invites/TQ-AAAA-AAAA')));
  });
});

// ---- FR-13 / FR-14 learning materials ----

const pdfMaterial = (id, extra = {}) => ({
  title: 'Tone chart', kind: 'pdf', studentIds: ['s1'],
  storagePath: `materials/${id}/chart.pdf`, sizeBytes: 1200, fileName: 'chart.pdf',
  contentType: 'application/pdf', createdAt: start, ...extra,
});

describe('FR-13 material entries (Firestore)', () => {
  test('the tutor adds a file or a YouTube link', async () => {
    await assertSucceeds(setDoc(doc(tutor(), 'materials/m3'), pdfMaterial('m3')));
    await assertSucceeds(setDoc(doc(tutor(), 'materials/m4'), {
      title: 'Tones video', kind: 'youtube', studentIds: ['s1'], createdAt: start,
      youtubeUrl: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
    }));
    await assertSucceeds(setDoc(doc(tutor(), 'materials/m5'), {
      title: 'Short', kind: 'youtube', studentIds: ['s1'], youtubeUrl: 'https://youtu.be/dQw4w9WgXcQ',
    }));
  });

  test('bad entries are refused', async () => {
    const db = tutor();
    await assertFails(setDoc(doc(db, 'materials/m6'), {
      title: 'Not YouTube', kind: 'youtube', studentIds: ['s1'], youtubeUrl: 'https://vimeo.com/123',
    }));
    await assertFails(setDoc(doc(db, 'materials/m6'), pdfMaterial('m6', { kind: 'docx' })));
    await assertFails(setDoc(doc(db, 'materials/m6'), pdfMaterial('m6', { title: '  ' })));
    await assertFails(setDoc(doc(db, 'materials/m6'), pdfMaterial('m6', { studentIds: [] })));
    await assertFails(setDoc(doc(db, 'materials/m6'),
      pdfMaterial('m6', { sizeBytes: 20 * 1024 * 1024 + 1 })));
    // The file must sit in this material's own folder.
    await assertFails(setDoc(doc(db, 'materials/m6'),
      pdfMaterial('m6', { storagePath: 'materials/m1/notes.pdf' })));
  });

  test('students cannot add or delete materials', async () => {
    await assertFails(setDoc(doc(aisyah(), 'materials/m7'), pdfMaterial('m7')));
    await assertFails(deleteDoc(doc(aisyah(), 'materials/m1')));
    await assertSucceeds(deleteDoc(doc(tutor(), 'materials/m1')));
  });
});

describe('NFR-AI-03 chatbot usage counts are server only', () => {
  test('nobody can read, reset or write the daily count from the app', async () => {
    await env.withSecurityRulesDisabled((ctx) =>
      setDoc(doc(ctx.firestore(), 'aiUsage/tutor_2026-12-22'), { uid: 'tutor', count: 50 }));
    for (const db of [tutor(), aisyah(), guest()]) {
      await assertFails(getDoc(doc(db, 'aiUsage/tutor_2026-12-22')));
      await assertFails(setDoc(doc(db, 'aiUsage/tutor_2026-12-22'), { uid: 'tutor', count: 0 }));
      await assertFails(deleteDoc(doc(db, 'aiUsage/tutor_2026-12-22')));
    }
  });
});

describe('FR-14 material files (Storage, TC-52)', () => {
  const bytes = new Uint8Array([37, 80, 68, 70]); // "%PDF"
  const pdf = { contentType: 'application/pdf' };
  const store = (who) => env.authenticatedContext(who).storage();

  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await uploadBytes(ref(ctx.storage(), 'materials/m1/notes.pdf'), bytes, pdf);
      await uploadBytes(ref(ctx.storage(), 'materials/m2/notes.pdf'), bytes, pdf);
      await uploadBytes(ref(ctx.storage(), 'materials/m9/orphan.pdf'), bytes, pdf);
    });
  });

  test('a student downloads only files shared with them', async () => {
    await assertSucceeds(getBytes(ref(store('aisyah'), 'materials/m1/notes.pdf')));
    await assertFails(getBytes(ref(store('aisyah'), 'materials/m2/notes.pdf')));
    // No Firestore entry: nobody but the tutor can read it.
    await assertFails(getBytes(ref(store('aisyah'), 'materials/m9/orphan.pdf')));
    await assertSucceeds(getBytes(ref(store('tutor'), 'materials/m2/notes.pdf')));
  });

  test('strangers, accounts with no role and guests download nothing', async () => {
    await assertFails(getBytes(ref(store('stranger'), 'materials/m1/notes.pdf')));
    await assertFails(getBytes(ref(store('norole'), 'materials/m1/notes.pdf')));
    await assertFails(getBytes(ref(env.unauthenticatedContext().storage(),
      'materials/m1/notes.pdf')));
  });

  test('the tutor uploads PDF, image or audio up to 20 MB', async () => {
    const s = store('tutor');
    await assertSucceeds(uploadBytes(ref(s, 'materials/m3/a.pdf'), bytes, pdf));
    await assertSucceeds(uploadBytes(ref(s, 'materials/m3/b.png'), bytes,
      { contentType: 'image/png' }));
    await assertSucceeds(uploadBytes(ref(s, 'materials/m3/c.mp3'), bytes,
      { contentType: 'audio/mpeg' }));
    await assertFails(uploadBytes(ref(s, 'materials/m3/d.exe'), bytes,
      { contentType: 'application/x-msdownload' }));
    await assertFails(uploadBytes(ref(s, 'materials/m3/big.pdf'),
      new Uint8Array(20 * 1024 * 1024 + 1), pdf));
    // Outside the materials folder: denied.
    await assertFails(uploadBytes(ref(s, 'other/a.pdf'), bytes, pdf));
  });

  test('files are never replaced; only the tutor deletes', async () => {
    await assertFails(uploadBytes(ref(store('tutor'), 'materials/m1/notes.pdf'), bytes, pdf));
    await assertFails(uploadBytes(ref(store('aisyah'), 'materials/m1/new.pdf'), bytes, pdf));
    await assertFails(deleteObject(ref(store('aisyah'), 'materials/m1/notes.pdf')));
    await assertSucceeds(deleteObject(ref(store('tutor'), 'materials/m1/notes.pdf')));
  });
});

describe('notifications and phones (FR-17, FR-18)', () => {
  const mine = (db, uid) => getDocs(query(collection(db, 'notifications'), where('uid', '==', uid)));

  test('a user lists only their own notifications', async () => {
    await assertSucceeds(mine(aisyah(), 'aisyah'));
    await assertSucceeds(mine(tutor(), 'tutor'));
    await assertFails(mine(aisyah(), 'tutor'));
    await assertFails(mine(tutor(), 'aisyah'));
    await assertFails(getDocs(collection(aisyah(), 'notifications')));
    await assertFails(getDoc(doc(guest(), 'notifications/n1')));
  });

  test('a user can only mark their own notification as read', async () => {
    await assertSucceeds(updateDoc(doc(aisyah(), 'notifications/n1'), { read: true }));
    await assertFails(updateDoc(doc(aisyah(), 'notifications/n1'), { read: false }));
    await assertFails(updateDoc(doc(aisyah(), 'notifications/n1'), { read: true, body: 'x' }));
    await assertFails(updateDoc(doc(aisyah(), 'notifications/n2'), { read: true }));
  });

  test('nobody creates or deletes a notification from the app', async () => {
    await assertFails(addDoc(collection(tutor(), 'notifications'),
      { uid: 'aisyah', title: 'x', body: 'x', read: false }));
    await assertFails(deleteDoc(doc(aisyah(), 'notifications/n1')));
  });

  test('a user saves and removes only their own phone', async () => {
    const phone = (uid) => ({ uid, platform: 'android', updatedAt: serverTimestamp() });
    await assertSucceeds(setDoc(doc(aisyah(), 'devices/phone2'), phone('aisyah')));
    await assertSucceeds(setDoc(doc(aisyah(), 'devices/phone1'), phone('aisyah')));
    // Saving a phone for someone else would send that user's alerts to it.
    await assertFails(setDoc(doc(aisyah(), 'devices/phone3'), phone('tutor')));
    await assertFails(setDoc(doc(outsider(), 'devices/phone3'), phone('stranger')));
    await assertFails(setDoc(doc(aisyah(), 'devices/phone2'), { ...phone('aisyah'), role: 'Tutor' }));
    await assertFails(deleteDoc(doc(tutor(), 'devices/phone1')));
    await assertFails(getDoc(doc(aisyah(), 'devices/phone1')));
    await assertSucceeds(deleteDoc(doc(aisyah(), 'devices/phone1')));
  });

  test('the next user of the same phone takes it over', async () => {
    await assertSucceeds(setDoc(doc(tutor(), 'devices/phone1'),
      { uid: 'tutor', platform: 'android', updatedAt: serverTimestamp() }));
    await assertFails(deleteDoc(doc(aisyah(), 'devices/phone1')));
  });
});
