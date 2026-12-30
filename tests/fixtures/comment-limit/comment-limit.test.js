import { RuleTester } from 'eslint'
import tseslint from 'typescript-eslint'
import { afterAll, describe, it } from 'vitest'
import rule from '../../../kit/templates/project/lint/eslint/comment-limit.js'

RuleTester.afterAll = afterAll
RuleTester.describe = describe
RuleTester.it = it
RuleTester.itOnly = it.only

const RULE_NAME = 'comment-limit'
const FORBIDDEN = 'forbidden'

const tester = new RuleTester({ languageOptions: { parser: tseslint.parser } })
const forbidden = [{ messageId: FORBIDDEN }]

const VALID_CASES = [
  'const a = 1',
  '/* @license MIT */\nconst a = 1',
  '/*! Copyright 2026 Someone */\nconst a = 1',
  '// SPDX-License-Identifier: MIT\nconst a = 1',
  '// prettier-ignore\nconst a = [1,   2]',
  '// Safari ignores this value, see https://bugs.webkit.org/show_bug.cgi?id=1\nconst a = 1',
  '/** Returns the hour slot of a local time. */\nexport function slot() {}',
  '/** The score. */\nexport interface Score { value: number }',
  '/** Default. */\nexport default function main() {}',
  '#!/usr/bin/env node\nconst a = 1',
]
const ONE_COMMENT_CASES = [
  '// set the value\nconst a = 1',
  '/* banner */\nconst a = 1',
  'const a = 1 // trailing',
  '// const old = 2\nconst a = 1',
  '/** Not exported. */\nfunction slot() {}',
  '// eslint-disable-next-line no-undef\nconst a = b',
  '// @ts-expect-error because\nconst a: number = ""',
  '// @ts-ignore see https://example.com/1\nconst a: number = ""',
]
const TWO_COMMENTS_CASE = '// one\n// two\nconst a = 1'

tester.run(RULE_NAME, rule, {
  valid: VALID_CASES,
  invalid: [
    ...ONE_COMMENT_CASES.map((code) => ({ code, errors: forbidden })),
    { code: TWO_COMMENTS_CASE, errors: [{ messageId: FORBIDDEN }, { messageId: FORBIDDEN }] },
  ],
})
