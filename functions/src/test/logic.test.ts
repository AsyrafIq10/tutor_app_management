import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  NameMasker, StudentRec, buildPrompt, clock, longDate, questionProblem,
  scheduleWindow, scrubPii, unpaidFor, usageId,
} from '../logic';

// Tuesday 22 Dec 2026, 9:00 AM in Malaysia = 01:00 UTC.
const NOW = new Date('2026-12-22T01:00:00Z');

const student = (id: string, name: string, extra: Partial<StudentRec> = {}): StudentRec => ({
  id, name, monthlyFee: 150, dueDay: 10, isActive: true,
  createdAt: new Date('2026-01-01T00:00:00Z'), ...extra,
});

const STUDENTS = [
  student('s1', 'Aisyah Rahman'),
  student('s2', 'Daniel Lim', { monthlyFee: 240, dueDay: 5 }),
  student('s3', 'Kevin Wong', { monthlyFee: 180, dueDay: 28 }),
  student('s4', 'Mei Ling Tan', { dueDay: 25 }),
  student('s5', 'Brandon Lee', { isActive: false }),
  student('s6', 'Lewis Tan', { createdAt: new Date('2027-01-03T00:00:00Z') }),
];

test('Malaysia time: date, clock and this week + next week from Monday', () => {
  assert.equal(longDate(NOW), 'Tuesday, 22 December 2026');
  assert.equal(clock(NOW), '9:00 AM');
  assert.equal(clock(new Date('2026-12-22T04:30:00Z')), '12:30 PM');
  // 11:30 PM Sunday UTC is already Monday in Malaysia.
  assert.equal(longDate(new Date('2026-12-20T23:30:00Z')), 'Monday, 21 December 2026');
  const { from, to } = scheduleWindow(NOW);
  assert.equal(from.toISOString(), '2026-12-20T16:00:00.000Z'); // Mon 21 Dec 00:00 MYT
  assert.equal(to.toISOString(), '2027-01-03T16:00:00.000Z'); // Mon 4 Jan 00:00 MYT
});

test('TC-AI-03 unpaid: same rules as the Payments tab', () => {
  const payments = [
    { studentId: 's1', year: 2026, month: 12, amount: 150 }, // paid
    { studentId: 's3', year: 2026, month: 12, amount: 80 }, // deposit
    { studentId: 's2', year: 2026, month: 11, amount: 240 }, // last month only
  ];
  const list = unpaidFor(STUDENTS, payments, 2026, 12, NOW);
  assert.deepEqual(list.map((u) => [u.student.name, u.remaining, u.status]), [
    ['Daniel Lim', 240, 'overdue'], // due 5 Dec, before today
    ['Mei Ling Tan', 150, 'unpaid'], // due 25 Dec
    ['Kevin Wong', 100, 'deposit'], // due 28 Dec, part paid
  ]);
  // Inactive (BR-10) and not-yet-joined students are left out.
  assert.ok(!list.some((u) => ['s5', 's6'].includes(u.student.id)));
  // Cents are compared exactly: 0.1 + 0.2 pays a 0.3 fee.
  const tiny = [student('t', 'T', { monthlyFee: 0.3 })];
  const split = [0.1, 0.2].map((amount) => ({ studentId: 't', year: 2026, month: 12, amount }));
  assert.equal(unpaidFor(tiny, split, 2026, 12, NOW).length, 0);
});

test('TC-AI-06 phone and IC numbers are removed; times and amounts kept', () => {
  assert.equal(scrubPii('Call 012-345 6789 or +6012 3456789'),
    'Call [phone removed] or [phone removed]');
  assert.equal(scrubPii('IC 900101-13-5678'), 'IC [IC removed]');
  assert.equal(scrubPii('Class at 10:30, RM 240, year 2026'), 'Class at 10:30, RM 240, year 2026');
});

test('names are hidden from Gemini and put back in the answer', () => {
  const m = new NameMasker(STUDENTS);
  // Codes follow alphabetical order: Aisyah S1, Brandon S2, Daniel S3, Kevin S4, Lewis S5, Mei Ling S6.
  assert.equal(m.mask('When does lewis have class? And Daniel Lim?'),
    'When does [S5] have class? And [S3]?');
  assert.equal(m.mask("Is Daniel's fee paid?"), "Is [S3]'s fee paid?");
  // "Tan" is shared by two students, so both codes are given.
  assert.equal(m.mask('What about Tan'), 'What about [S5] or [S6]');
  // Words that only contain a name are not changed.
  assert.equal(m.mask('Lewisham Leeds'), 'Lewisham Leeds');
  assert.equal(m.unmask('- [S3] owes RM 240\n- S6 owes RM 150 [S99]'),
    '- Daniel Lim owes RM 240\n- Mei Ling Tan owes RM 150 [S99]');
});

test('TC-AI-01 prompt has schedule and unpaid data, but no names, phones or notes', () => {
  const { prompt, masker } = buildPrompt('When does Aisyah have class? 012-345 6789', {
    now: NOW,
    students: STUDENTS,
    payments: [],
    classes: [
      { id: 'c1', title: 'Daniel 1-to-1', type: 'oneToOne', location: 'Online',
        start: new Date('2026-12-23T02:00:00Z'), end: new Date('2026-12-23T03:00:00Z'),
        studentIds: ['s2'], isCancelled: false },
      { id: 'c2', title: 'HSK 1 Group', type: 'group', location: 'Home',
        start: new Date('2026-12-22T10:00:00Z'), end: new Date('2026-12-22T11:00:00Z'),
        studentIds: ['s1', 's4'], isCancelled: false },
      { id: 'c3', title: 'Cancelled one', type: 'group', location: 'Home',
        start: new Date('2026-12-24T10:00:00Z'), end: new Date('2026-12-24T11:00:00Z'),
        studentIds: ['s1'], isCancelled: true },
    ],
  });
  for (const s of STUDENTS) {
    for (const word of s.name.split(' ')) assert.ok(!prompt.includes(word), `${word} leaked`);
  }
  assert.ok(!prompt.includes('345'), 'phone leaked');
  assert.ok(!prompt.includes('Cancelled one'));
  assert.ok(prompt.includes('QUESTION:\nWhen does [S1] have class? [phone removed]'));
  assert.ok(prompt.includes('"title": "[S3] 1-to-1"'));
  assert.ok(prompt.includes('"date": "Tuesday, 22 December 2026"'));
  assert.ok(prompt.includes('"time": "6:00 PM to 7:00 PM"'));
  assert.ok(prompt.includes('"type": "One-to-one"'));
  assert.ok(prompt.includes('"count": 4')); // s1 s2 s3 s4 unpaid, nothing paid
  // Classes are sorted by time: the HSK group (Tue) before Daniel's (Wed).
  assert.ok(prompt.indexOf('HSK 1 Group') < prompt.indexOf('1-to-1'));
  assert.equal(masker.unmask('[S1]'), 'Aisyah Rahman');
});

test('question checks and daily usage id', () => {
  assert.equal(questionProblem(''), 'Type a question first.');
  assert.equal(questionProblem(42), 'Type a question first.');
  assert.match(questionProblem('x'.repeat(301)) ?? '', /under 300/);
  assert.equal(questionProblem('Who has not paid?'), null);
  // 11 PM UTC on the 21st is the 22nd in Malaysia.
  assert.equal(usageId('u1', new Date('2026-12-21T23:00:00Z')), 'u1_2026-12-22');
});
