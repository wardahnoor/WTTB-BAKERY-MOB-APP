'use strict';

const path = require('node:path');
const fs = require('node:fs');

async function openDatabase({ mongo, file, initial }) {
  if (mongo) {
    const mongoose = require('mongoose');
    const connection = await mongoose.createConnection(mongo, {
      serverSelectionTimeoutMS: 10000,
    }).asPromise();
    // One compare-and-swap transaction keeps catalog stock, orders and alerts consistent.
    const state = connection.collection('bakery_state');
    await state.updateOne({ _id: 'wttb' }, {
      $setOnInsert: { version: 0, data: initial },
    }, { upsert: true });
    return {
      async read() {
        return (await state.findOne({ _id: 'wttb' })).data;
      },
      async change(action) {
        for (let attempt = 0; attempt < 8; attempt++) {
          const current = await state.findOne({ _id: 'wttb' });
          const result = action(current.data);
          const write = await state.updateOne(
            { _id: 'wttb', version: current.version },
            { $set: { data: current.data }, $inc: { version: 1 } },
          );
          if (write.modifiedCount === 1) return result;
        }
        throw Object.assign(new Error('Someone updated the shop. Please try again.'), { status: 409 });
      },
      close() { return connection.close(); },
    };
  }

  const { DatabaseSync } = require('node:sqlite');
  if (file !== ':memory:') fs.mkdirSync(path.dirname(file), { recursive: true });
  const database = new DatabaseSync(file);
  database.exec('PRAGMA journal_mode = WAL; PRAGMA busy_timeout = 3500;');
  database.exec('CREATE TABLE IF NOT EXISTS bakery_state (id INTEGER PRIMARY KEY, data TEXT NOT NULL)');
  const get = database.prepare('SELECT data FROM bakery_state WHERE id = 1');
  const save = database.prepare('UPDATE bakery_state SET data = ? WHERE id = 1');
  database.prepare('INSERT OR IGNORE INTO bakery_state (id, data) VALUES (1, ?)').run(JSON.stringify(initial));
  return {
    async read() { return JSON.parse(get.get().data); },
    async change(action) {
      database.exec('BEGIN IMMEDIATE');
      try {
        const state = JSON.parse(get.get().data);
        const result = action(state);
        save.run(JSON.stringify(state));
        database.exec('COMMIT');
        return result;
      } catch (error) {
        database.exec('ROLLBACK');
        throw error;
      }
    },
    close() { database.close(); },
  };
}

module.exports = { openDatabase };
