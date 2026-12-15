'use strict';

/**
 * Build 29（2026-12-08）：家計簿の用途（共有の支出の任意の purpose）。docs/BUILD_29_EXPENSE_PURPOSE.md
 * Emulator を使わずに確かめられること（ルールの形・正規表現の意味・アプリとの決まりの一致・Functions が読まないこと）。
 * ルールの動きそのものは test/emulator/rules.test.js（「Build 29：共有の支出の用途」）で確かめる。
 */

const fs = require('node:fs');
const path = require('node:path');
const { describe, it } = require('node:test');
const assert = require('node:assert/strict');

const read = (relative) => fs.readFileSync(path.join(__dirname, relative), 'utf8');
const rules = read('../../../../firestore.rules');
const index = read('../../index.js');
const expenseModel = read('../../../../LifeOS/Core/Models/Expense.swift');
const sharedExpenses = read('../../../../LifeOS/Core/Sharing/SharedExpenses.swift');
const firestoreBackend = read('../../../../LifeOS/Core/Sharing/FirestoreSharedExpensesBackend.swift');

/** コメント（// で始まる行）を除く */
const codeOnly = (source) => source.split('\n').filter((line) => !line.trim().startsWith('//')).join('\n');

/** 支出の match ブロック */
function expensesBlock() {
  const start = rules.indexOf('match /expenses/{expenseID} {');
  const end = rules.indexOf('match /expenseLineItems/{expenseID} {');
  assert.ok(start > 0 && end > start);
  return codeOnly(rules.slice(start, end));
}

/** ルールの正規表現 '^[^[:cntrl:]]{1,60}$' と同じ意味（RE2 の [:cntrl:] は ASCII の 0x00〜0x1F・0x7F。数えるのは文字＝コードポイント） */
const rulePattern = /^[^\x00-\x1F\x7F]{1,60}$/u;
/** ルールの validExpensePurpose と同じ判定（文字列・正規表現・前後の空白を除いて空でない） */
const ruleAccepts = (value) => typeof value === 'string' && rulePattern.test(value) && value.trim().length > 0;

describe('Build 29：共有の支出の用途（ルール）', () => {
  const block = expensesBlock();

  it('用途は任意：hasOnly に purpose を足し、必須の9項目（hasAll）は変えない', () => {
    assert.match(block, /hasOnly\(\[\s*'schemaVersion', 'title', 'amount', 'category', 'date', 'createdBy', 'updatedBy', 'createdAt', 'updatedAt',\s*'purpose', 'customCategoryName'\s*\]\)/);
    assert.match(block, /hasAll\(\[\s*'schemaVersion', 'title', 'amount', 'category', 'date', 'createdBy', 'updatedBy', 'createdAt', 'updatedAt'\s*\]\)/);
    assert.doesNotMatch(block.slice(block.indexOf('hasAll(')), /'purpose'\s*\]\)\s*\n\s*&& data.schemaVersion/, 'purpose は必須にしない');
    assert.match(block, /&& validExpensePurpose\(data\)\s*&&/);
  });

  it('用途の形：無いか、制御文字が無い1〜60文字の文字列で、空白だけではない', () => {
    assert.match(block, /function validExpensePurpose\(data\) \{\s*return !\('purpose' in data\)\s*\|\| \(data\.purpose is string\s*&& data\.purpose\.matches\('\^\[\^\[:cntrl:\]\]\{1,60\}\$'\)\s*&& data\.purpose\.trim\(\)\.size\(\) > 0\);\s*\}/);
  });

  it('purpose を足したのは支出の文書だけ（ほかの場所・権限は変えない）', () => {
    const outside = codeOnly(rules).replace(block, '');
    assert.ok(codeOnly(rules).includes(block));
    assert.doesNotMatch(outside, /purpose/, '支出の match ブロックの外には purpose が無い');
    assert.match(block, /allow read: if isMember\(groupID\);/);
    assert.match(block, /allow update: if isMember\(groupID\)\s*&& validExpense\(request\.resource\.data\)\s*&& request\.resource\.data\.createdBy == resource\.data\.createdBy/);
    assert.match(block, /allow delete: if isMember\(groupID\)/);
  });

  it('正規表現の意味：受け入れる値・断る値（エミュレーターと同じ例）', () => {
    for (const ok of ['旅行', '子どもの学用品', '誕生日プレゼント🎁', 'あ'.repeat(60), 'a b', '家族旅行（京都・奈良）', '🎁'.repeat(60)]) {
      assert.ok(ruleAccepts(ok), ok);
    }
    for (const ng of ['あ'.repeat(61), '🎁'.repeat(61), '旅行\n京都', '旅行\u0007', '旅行\t', '旅行\u007F', '', '   ', 123, null, ['旅行']]) {
      assert.equal(ruleAccepts(ng), false, JSON.stringify(ng));
    }
  });
});

describe('Build 29：アプリの決まりとルールが同じ（保存が端末とサーバーの違いで断られない）', () => {
  const model = codeOnly(expenseModel);

  it('上限はどちらも60文字。数え方はどちらもコードポイント（Swift の unicodeScalars）', () => {
    assert.match(model, /static let maxLength = 60/);
    assert.match(model, /trimmed\.unicodeScalars\.count/);
    assert.match(model, /text\.unicodeScalars\.count/);
  });

  it('端末は前後の空白を除き、改行・制御文字を断る（ルールより厳しい＝端末で通れば断られない）', () => {
    assert.match(model, /text\.trimmingCharacters\(in: \.whitespacesAndNewlines\)/);
    assert.match(model, /generalCategory == \.control \|\| CharacterSet\.newlines\.contains/);
    assert.match(model, /\$0\.value < 0x20 \|\| \$0\.value == 0x7F/, '受け取る側もルールと同じ ASCII の制御文字');
  });

  it('共有：作成は用途があるときだけ送る。更新で消すのは利用者が空にしたときだけ（.null → FieldValue.delete()）', () => {
    const shared = codeOnly(sharedExpenses);
    assert.match(shared, /if let purpose = sharedPurpose\(expense\.purpose\) \{\s*fields\["purpose"\] = \.string\(purpose\)\s*\}/);
    assert.match(shared, /\} else if clearingPurpose \{\s*fields\["purpose"\] = \.null\s*\}/);
    assert.match(shared, /let clearing = previous\.purpose != nil && SharedExpensePayload\.sharedPurpose\(expense\.purpose\) == nil/);
    const backend = codeOnly(firestoreBackend);
    assert.match(backend, /nullDeletesField \? FieldValue\.delete\(\) : NSNull\(\)/);
    const create = backend.slice(backend.indexOf('func create('), backend.indexOf('func update('));
    const update = backend.slice(backend.indexOf('func update('), backend.indexOf('func delete('));
    assert.match(update, /firestoreData\(fields, nullDeletesField: true\)/, '変えるときだけ .null を「項目を消す」にする');
    assert.match(update, /updateData\(/, '更新は updateData（送らない項目は残る）');
    assert.doesNotMatch(create, /nullDeletesField: true/, '作成では消す指示を使わない');
  });

  it('Functions は支出の用途を読まない・通知に入れない（新しい外部送信なし）', () => {
    assert.doesNotMatch(codeOnly(index), /purpose/);
    for (const file of fs.readdirSync(path.join(__dirname, '../../src'))) {
      assert.doesNotMatch(codeOnly(read(`../../src/${file}`)), /purpose/, file);
    }
  });
});
