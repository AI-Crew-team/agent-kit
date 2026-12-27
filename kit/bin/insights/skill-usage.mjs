#!/usr/bin/env node
// Skill use per skill: model calls (Skill tool_use blocks) and typed commands (<command-name> in user messages).
import { existsSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { ARGV_START, Align, ArgKind, BlockType, RecordType, Tool, listFiles, parse, parseArgs, scanFile, table } from './transcripts.mjs';

const NAME = 'skill-usage';
const SKILL_FILE = 'SKILL.md';
const SKILLS_DIR = 'skills';
const PROJECT_CONFIG_DIR = '.claude';
const SKILL_NEEDLE = '"name":"Skill"';
const COMMAND_NAME_TAG = '<command-name>';
const COMMAND_TAG_START = '<command-';
const PLUGIN_SEPARATOR = ':';
const INDENT = '  ';
const LEADING_SLASH = /^\//;
const SLASH = '/';
const TOP_OTHER = 15;
const USE_HEADER = Object.freeze(['skill', 'model', 'typed', '']);
const USE_ALIGN = Object.freeze([Align.LEFT, Align.RIGHT, Align.RIGHT, Align.LEFT]);
const OTHER_HEADER = Object.freeze(['command', 'typed']);
const OTHER_ALIGN = Object.freeze([Align.LEFT, Align.RIGHT]);
const usage = `Usage: skill-usage [--profile DIR] [--since YYYY-MM-DD] [--project DIR]
  Per skill: model calls (Skill tool calls) and typed commands (/name), counted apart.
  Then installed skills with no use, and the other typed commands (top 15).
  Installed = folders with a SKILL.md under <profile>/skills/, plus DIR/.claude/skills/ with --project.
  --profile DIR   profile folder; default $CLAUDE_CONFIG_DIR, else ~/.claude
  --since DATE    skip transcript files not modified since DATE (YYYY-MM-DD)
  --project DIR   also count the project's own skills as installed
  -h, --help      this text
Read-only; prints to stdout only.`;
const opts = parseArgs({ name: NAME, usage, flags: { project: { kind: ArgKind.STRING } } }, process.argv.slice(ARGV_START));

const installed = new Set();
const addSkills = (dir) => {
  let names;
  try { names = readdirSync(dir); } catch { return; }
  for (const n of names) if (existsSync(join(dir, n, SKILL_FILE)) && statSync(join(dir, n)).isDirectory()) installed.add(n);
};
addSkills(join(opts.profile, SKILLS_DIR));
if (opts.project) addSkills(join(opts.project, PROJECT_CONFIG_DIR, SKILLS_DIR));

const model = new Map(), typed = new Map(), other = new Map();
const bump = (m, k) => m.set(k, (m.get(k) ?? 0) + 1);
const seenTool = new Set(), seenUuid = new Set();
const TYPED = /<command-name>\s*\/?([^<\s]+)\s*<\/command-name>/;

for (const f of listFiles(opts.profile, opts.sinceMs, NAME)) {
  scanFile(f.path, [SKILL_NEEDLE, COMMAND_NAME_TAG], (line) => {
    const rec = parse(line);
    if (!rec) return;
    if (rec.type === RecordType.USER && typeof rec.message?.content === 'string') {
      const m = TYPED.exec(rec.message.content);
      if (!m || !rec.message.content.trimStart().startsWith(COMMAND_TAG_START)) return;
      if (rec.uuid) { if (seenUuid.has(rec.uuid)) return; seenUuid.add(rec.uuid); }
      const name = m[1];
      bump(installed.has(name) || name.includes(PLUGIN_SEPARATOR) ? typed : other, name);
    } else if (rec.type === RecordType.ASSISTANT && Array.isArray(rec.message?.content)) {
      for (const b of rec.message.content) {
        if (b?.type !== BlockType.TOOL_USE || b.name !== Tool.SKILL || typeof b.input?.skill !== 'string') continue;
        if (b.id) { if (seenTool.has(b.id)) continue; seenTool.add(b.id); }
        bump(model, b.input.skill.replace(LEADING_SLASH, ''));
      }
    }
  });
}

const used = [...new Set([...model.keys(), ...typed.keys()])];
used.sort((a, b) => ((model.get(b) ?? 0) + (typed.get(b) ?? 0)) - ((model.get(a) ?? 0) + (typed.get(a) ?? 0)) || a.localeCompare(b));
const rows = used.map((n) => [n, model.get(n) ?? 0, typed.get(n) ?? 0, installed.has(n) ? '' : '(not installed)']);
console.log(table(USE_HEADER, rows, USE_ALIGN));

const unused = [...installed].filter((n) => !model.has(n) && !typed.has(n)).sort();
console.log(`\nInstalled skills with no use (${unused.length})`);
for (const n of unused) console.log(INDENT + n);

const top = [...other].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).slice(0, TOP_OTHER);
console.log('\nOther typed commands (top 15)');
if (top.length) console.log(table(OTHER_HEADER, top.map(([n, c]) => [`${SLASH}${n}`, c]), OTHER_ALIGN));
else console.log('  none');
