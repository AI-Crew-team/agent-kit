import { RuleTester } from 'eslint'
import tseslint from 'typescript-eslint'
import { afterAll, describe, it } from 'vitest'
import rule from './comment-limit.js'

RuleTester.afterAll = afterAll
RuleTester.describe = describe
RuleTester.it = it
RuleTester.itOnly = it.only

const RULE_NAME = 'comment-limit'
const FORBIDDEN = 'forbidden'

const tester = new RuleTester({ languageOptions: { parser: tseslint.parser } })
const forbidden = [{ messageId: FORBIDDEN }]

tester.run(RULE_NAME, rule, {
  valid: [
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
  ],
  invalid: [
    { code: '// set the value\nconst a = 1', errors: forbidden },
    { code: '/* banner */\nconst a = 1', errors: forbidden },
    { code: 'const a = 1 // trailing', errors: forbidden },
    { code: '// const old = 2\nconst a = 1', errors: forbidden },
    { code: '/** Not exported. */\nfunction slot() {}', errors: forbidden },
    { code: '// eslint-disable-next-line no-undef\nconst a = b', errors: forbidden },
    { code: '// @ts-expect-error because\nconst a: number = ""', errors: forbidden },
    { code: '// @ts-ignore see https://example.com/1\nconst a: number = ""', errors: forbidden },
    {
      code: '// one\n// two\nconst a = 1',
      errors: [{ messageId: FORBIDDEN }, { messageId: FORBIDDEN }],
    },
  ],
})
