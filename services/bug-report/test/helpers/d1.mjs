// A D1 binding over node:sqlite, with the parts of the D1 API a Worker uses, and a test env around it.
import { DatabaseSync } from 'node:sqlite';
import { readFileSync } from 'node:fs';

const LINE_FEED = '\n';
const IN_MEMORY = ':memory:';
const UTF8 = 'utf8';
const BEGIN = 'BEGIN';
const COMMIT = 'COMMIT';
const ROLLBACK = 'ROLLBACK';
const SELECTS = /^\s*select/i;

const plain = (row) => (row ? { ...row } : row);
const bindable = (value) => (typeof value === 'boolean' ? Number(value) : value);
const RETURNS_ROWS = /^\s*(select|with|pragma)\b|\breturning\b/i;

class Statement {
  constructor(db, sql, values = []) {
    this.db = db;
    this.sql = sql;
    this.values = values;
  }

  bind(...values) {
    if (values.some((v) => v === undefined)) throw new Error('D1_TYPE_ERROR: undefined cannot be bound');
    return new Statement(this.db, this.sql, values.map(bindable));
  }

  async first(column) {
    const row = plain(this.db.prepare(this.sql).get(...this.values)) ?? null;
    return row && column !== undefined ? row[column] : row;
  }

  async all() {
    return this.run();
  }

  async raw() {
    return (await this.all()).results.map((row) => Object.values(row));
  }

  async run() {
    const statement = this.db.prepare(this.sql);
    if (RETURNS_ROWS.test(this.sql)) {
      const results = statement.all(...this.values).map(plain);
      const { changes } = this.db.prepare('SELECT changes() AS changes').get();
      return { success: true, results, meta: { changes: SELECTS.test(this.sql) ? 0 : Number(changes) } };
    }
    const done = statement.run(...this.values);
    return { success: true, results: [], meta: { changes: Number(done.changes), last_row_id: Number(done.lastInsertRowid) } };
  }
}

export function makeD1(schemaPath) {
  const db = new DatabaseSync(IN_MEMORY);
  db.exec(readFileSync(schemaPath, UTF8));
  return {
    prepare: (sql) => new Statement(db, sql),
    exec: async (sql) => db.exec(sql),
    batch: async (statements) => {
      const out = [];
      db.exec(BEGIN);
      try {
        for (const statement of statements) out.push(await statement.run());
        db.exec(COMMIT);
      } catch (error) {
        db.exec(ROLLBACK);
        throw error;
      }
      return out;
    },
    // every stored value as one text, to prove what is not kept
    dump: () => db.prepare("SELECT name FROM sqlite_master WHERE type = 'table'").all()
      .map(({ name }) => JSON.stringify(db.prepare(`SELECT * FROM "${name}"`).all())).join(LINE_FEED),
  };
}

export const TEST_ENV = Object.freeze({
  REPORTS_TO: 'reports@example.test',
  REPORTS_FROM: 'service@mail.example.test',
  DISCORD_WEBHOOK_URL: 'https://discord.example.test/api/webhooks/1/abc',
  ALERT_TO: 'alerts@example.test',
  MAIL_LINK_BASE: 'https://mail.example.test/r/',
  IP_HASH_SALT: 'salt-for-tests',
});

export const makeEnv = (schemaPath) => ({ ...TEST_ENV, DB: makeD1(schemaPath) });
