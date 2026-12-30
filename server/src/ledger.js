import { DurableObject } from 'cloudflare:workers';

/**
 * Where the counts live. One instance handles requests one at a time, so two calls can't both take
 * the last slot of the day or slip past the spend cap together.
 */
export class Ledger extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS usage (
        subject TEXT NOT NULL, day TEXT NOT NULL, kind TEXT NOT NULL, used INTEGER NOT NULL,
        PRIMARY KEY (subject, day, kind)
      );
      CREATE TABLE IF NOT EXISTS spend (period TEXT PRIMARY KEY, micros INTEGER NOT NULL);
    `);
  }

  /**
   * Takes one call and its estimated cost up front, or refuses. Nothing changes on a refusal.
   * micros and caps are millionths of a dollar.
   */
  reserve({ subject, kind, limit, micros, caps }) {
    const { day, month } = today();
    const spentToday = this.#spent(day);
    if (spentToday === null) this.#prune(day);
    if ((spentToday ?? 0) + micros > caps.day || (this.#spent(month) ?? 0) + micros > caps.month) {
      return { ok: false, why: 'paused' };
    }
    const used = this.#used(subject, day, kind);
    if (used >= limit) return { ok: false, why: 'limit', used, limit };
    this.#addUsage(subject, day, kind, 1);
    this.#addSpend(day, micros);
    this.#addSpend(month, micros);
    return { ok: true, subject, kind, day, month, micros, used: used + 1, limit };
  }

  /** The call worked: swaps the estimate for what it really cost. */
  settle(ticket, actualMicros) {
    this.#addSpend(ticket.day, actualMicros - ticket.micros);
    this.#addSpend(ticket.month, actualMicros - ticket.micros);
  }

  /** The user got nothing, so the call comes back. keepMicros is what OpenAI may still have billed. */
  refund(ticket, keepMicros = 0) {
    this.sql.exec(
      'UPDATE usage SET used = MAX(0, used - 1) WHERE subject = ? AND day = ? AND kind = ?',
      ticket.subject, ticket.day, ticket.kind,
    );
    this.#addSpend(ticket.day, keepMicros - ticket.micros);
    this.#addSpend(ticket.month, keepMicros - ticket.micros);
  }

  #used(subject, day, kind) {
    const [row] = this.sql
      .exec('SELECT used FROM usage WHERE subject = ? AND day = ? AND kind = ?', subject, day, kind)
      .toArray();
    return row?.used ?? 0;
  }

  #addUsage(subject, day, kind, amount) {
    this.sql.exec(
      `INSERT INTO usage (subject, day, kind, used) VALUES (?, ?, ?, ?)
       ON CONFLICT (subject, day, kind) DO UPDATE SET used = used + excluded.used`,
      subject, day, kind, amount,
    );
  }

  #spent(period) {
    const [row] = this.sql.exec('SELECT micros FROM spend WHERE period = ?', period).toArray();
    return row?.micros ?? null;
  }

  #addSpend(period, micros) {
    this.sql.exec(
      `INSERT INTO spend (period, micros) VALUES (?, MAX(0, ?))
       ON CONFLICT (period) DO UPDATE SET micros = MAX(0, micros + ?)`,
      period, micros, micros,
    );
  }

  /** Runs on the first call of each day. Old daily counts aren't needed any more. */
  #prune(day) {
    const cutoff = new Date(Date.now() - 40 * 86_400_000).toISOString().slice(0, 10);
    this.sql.exec('DELETE FROM usage WHERE day < ?', day);
    this.sql.exec('DELETE FROM spend WHERE length(period) = 10 AND period < ?', cutoff);
  }
}

function today() {
  const day = new Date().toISOString().slice(0, 10);
  return { day, month: day.slice(0, 7) };
}
