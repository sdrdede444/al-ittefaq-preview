#!/usr/bin/env node
// Set the secret super-admin password. Username is fixed: ZZ
// (doublez also works at login). Run ON THE SERVER only:
//   node set-super-admin.js
// It asks for the password twice (hidden), then prints the two env
// lines to put in the server start command / systemd unit. The plain
// password is never printed, logged or stored — only its scrypt hash.
'use strict';
const crypto = require('node:crypto');

let pipedLines = null;
function askHidden(question) {
  process.stdout.write(question);
  if (!process.stdin.isTTY) {
    // Piped input (tests/automation): read lines without echoing them.
    if (!pipedLines) {
      pipedLines = require('node:fs').readFileSync(0, 'utf8').split(/\r?\n/);
    }
    process.stdout.write('\n');
    return Promise.resolve(pipedLines.shift() || '');
  }
  return new Promise(resolve => {
    let value = '';
    process.stdin.setRawMode(true);
    process.stdin.resume();
    process.stdin.setEncoding('utf8');
    const onData = ch => {
      if (ch === '\r' || ch === '\n' || ch === '\u0004') {
        process.stdin.setRawMode(false);
        process.stdin.pause();
        process.stdin.removeListener('data', onData);
        process.stdout.write('\n');
        resolve(value);
      } else if (ch === '\u0003') { // Ctrl+C
        process.stdin.setRawMode(false);
        process.stdout.write('\n');
        process.exit(130);
      } else if (ch === '\u007f' || ch === '\b') {
        value = value.slice(0, -1);
      } else {
        value += ch; // never echoed to screen
      }
    };
    process.stdin.on('data', onData);
  });
}

(async () => {
  console.log('Secret super-admin username: ZZ');
  const pw1 = await askHidden('New password (hidden): ');
  const pw2 = await askHidden('Same password again (hidden): ');
  if (pw1 !== pw2) {
    console.error('Passwords do not match. Nothing changed.');
    process.exit(1);
  }
  if (pw1.length < 8) {
    console.error('Password too short — use at least 8 characters.');
    process.exit(1);
  }
  const salt = crypto.randomBytes(16).toString('hex');
  const hash = crypto.scryptSync(pw1, salt, 64).toString('hex');
  console.log('\nAdd these two lines to the server start (keep them secret):\n');
  console.log('SUPER_ADMIN_USER=ZZ');
  console.log('SUPER_ADMIN_PASS_HASH=' + salt + ':' + hash);
  console.log('\nShell example:');
  console.log('  SUPER_ADMIN_USER=ZZ SUPER_ADMIN_PASS_HASH=' + salt + ':' + hash +
    ' PORT=8080 DB_PATH=$PWD/data/al-ittefaq.db TZ_NAME=Asia/Karachi node server.js');
  console.log('\nsystemd example (in the [Service] section):');
  console.log('  Environment=SUPER_ADMIN_USER=ZZ');
  console.log('  Environment=SUPER_ADMIN_PASS_HASH=' + salt + ':' + hash);
  console.log('\nThen restart the server and log in with username ZZ.');
})();
