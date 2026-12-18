// Al Ittefaq Rice Mill — production backend (Phase 4: voice-note recipients,
// admin-controlled owner change notifications, full audit, gallery)
// Zero external dependencies: Node >= 22 (node:sqlite, crypto scrypt, HMAC tokens).
// Run: node server.js   (env: PORT, DB_PATH, TOKEN_SECRET, TZ_NAME)
// Secret super-admin (Shan only): username ZZ (alias doublez), password
// ONLY from env SUPER_ADMIN_PASS_HASH (scrypt salt:hex) or SUPER_ADMIN_PASS
// (hashed at startup, never logged/stored). No env = disabled. The account
// is NOT in the database: invisible in user lists, search, audit/history,
// who-opened-today, recipients, attendance, exports and notifications.
//
// Permission model (Phase 2): every module has actions view/add/edit/delete
// (work also: approve). A user's stored permissions are an object
// { module: [actions] }. Legacy Phase-1 arrays (["stock",...]) are still
// accepted on input and migrated on read: listed module = view, plus add for
// attendance/gate/messages (the old guard/message write behaviour).
// Roles are presets only: admin may create custom roles/departments and may
// override ticks per person. Editing a custom role updates its users who have
// no individual overrides; users with their own ticks keep them.
'use strict';
const http = require('node:http');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { DatabaseSync } = require('node:sqlite');

const PORT = process.env.PORT || 8080;
const DB_PATH = process.env.DB_PATH || path.join(__dirname, 'data.db');
const TZ = process.env.TZ_NAME || 'Asia/Karachi';
const MODULES = ['dashboard','accounts','stock','store','work','labour','contractors',
  'bills','payments','attendance','gate','kitchen','maintenance','bori','messages',
  'contacts','gallery','reports','misc','dailymazdoori','packing','kachra',
  'petrol','bardanaArrival','kanta','cameras','lab','repair','udhaar','admin'];
// Khata-gate systems: one collection, permission module depends on type.
const KHATA_PERM = { kitchen:'kitchen', misc:'misc', labour:'labour',
  bardana:'bori', dailymazdoori:'dailymazdoori', kachra:'kachra',
  petrol:'petrol', bardanaArrival:'bardanaArrival',
  bardanaNikasi:'bardanaArrival' };
// Khan Mahmood (main contractor) has BOTH paddy and rice labour —
// accounts kept separate. Preset work types/grades/pack sizes with
// rates in front; admin edits rate on entry (old entries keep snapshot),
// admin can add more work/grade by typing a new name.
const PADDY_WORK_TYPES = [
  { name: 'لوڈنگ', rate: 25 }, { name: 'ان لوڈنگ', rate: 25 },
  { name: 'شفٹنگ', rate: 15 }, { name: 'پیکنگ', rate: 10 },
  { name: 'سکھائی', rate: 15 }, { name: 'بھرائی', rate: 18 },
  { name: 'ہودی چلائی / کرشنگ', rate: 20 }];
const RICE_GRADES = [
  { name: 'مین چاول', rate: 30 }, { name: 'B1', rate: 30 },
  { name: 'B2', rate: 28 }, { name: 'B3', rate: 26 },
  { name: 'شارٹ گرین', rate: 24 }, { name: 'نکو', rate: 20 },
  { name: 'داغی چاول', rate: 22 }];
const RICE_PACK_SIZES = [25, 40, 50];
const itemCategory = it => ['paddy','rice'].includes(it && it.category)
  ? it.category
  : (String((it && it.name) || '').includes('چاول') ? 'rice' : 'paddy');
const KHATA_CANON = Object.fromEntries(
  Object.keys(KHATA_PERM).map(k => [k.toLowerCase(), k]));
const khataType = t => {
  const raw = String(t || '').trim();
  return ({ bori:'bardana', store:'misc' })[raw.toLowerCase()] ||
    KHATA_CANON[raw.toLowerCase()] || raw.toLowerCase();
};
const ACTIONS = ['view','add','edit','delete','approve'];
const WORK_TYPES = ['unloading','loading','processing','packing','bori','other'];
const STOCK_CATS = ['paddy','rice','byproduct','other'];

// permission spec shorthand: v=view a=add e=edit d=delete p=approve
const P = spec => Object.fromEntries(Object.entries(spec).map(([m, s]) =>
  [m, [...s].map(c => ({ v:'view', a:'add', e:'edit', d:'delete', p:'approve' })[c])]));
const ALL_VIEW = Object.fromEntries(MODULES.filter(m => m !== 'admin').map(m => [m, 'v']));
const PRESET_ROLES = {
  admin: { nameUr: 'مین ایڈمن', nameEn: 'Main Admin',
    permissions: P(Object.fromEntries(MODULES.map(m => [m, 'vaedp']))) },
  owner: { nameUr: 'کمپنی اونر', nameEn: 'Company Owner',
    permissions: P({ ...ALL_VIEW, messages: 'va' }) },
  // Messages: only admin/owner/storekeeper may SEND (enforced on POST);
  // other roles keep view-only so they can read what is sent to them.
  accounts: { nameUr: 'اکاؤنٹنٹ', nameEn: 'Accountant',
    // fix61: sees all stock/records; edit ticks exist but writeGate
    // blocks every edit until admin approval (accountsCanEdit).
    permissions: P({ dashboard:'v', accounts:'vae', bills:'v', payments:'v',
      contractors:'v', work:'v', stock:'ve', gate:'ve', reports:'v', messages:'v',
      kitchen:'ve', misc:'ve', dailymazdoori:'v', packing:'v', kachra:'ve',
      petrol:'ve', bardanaArrival:'ve', kanta:'v', lab:'ve', repair:'ve', udhaar:'ve',
      attendance:'v', store:'v', gallery:'v', contacts:'v', labour:'v', bori:'v' }) },
  storekeeper: { nameUr: 'اسٹور کیپر', nameEn: 'Storekeeper',
    permissions: P({ dashboard:'v', stock:'vae', store:'vaed', gate:'va',
      reports:'v', messages:'va', misc:'vae', packing:'vae', kachra:'vae',
      petrol:'vae', bardanaArrival:'vae', kanta:'va', lab:'vaed', repair:'vaed', udhaar:'vaed',
      dailymazdoori:'v', bori:'v' }) },
  guard: { nameUr: 'سیکیورٹی گارڈ', nameEn: 'Security Guard',
    permissions: P({ dashboard:'v', attendance:'va', gate:'va', kanta:'va', cameras:'v' }) },
  gatekeeper: { nameUr: 'گیٹ کیپر', nameEn: 'Gatekeeper',
    permissions: P({ dashboard:'v', gate:'va', kanta:'va', messages:'v' }) },
  lab: { nameUr: 'لیب', nameEn: 'Lab',
    permissions: P({ dashboard:'v', lab:'vaed', gate:'v', stock:'v',
      reports:'v', messages:'v' }) },
  electrician: { nameUr: 'الیکٹریشن', nameEn: 'Electrician',
    permissions: P({ dashboard:'v', maintenance:'vae', repair:'vae', store:'v',
      attendance:'v', messages:'v', misc:'v' }) },
  kitchen: { nameUr: 'کچن انچارج', nameEn: 'Kitchen In-charge',
    permissions: P({ dashboard:'v', kitchen:'vaed', store:'v', messages:'v',
      misc:'va' }) },
  labour_supervisor: { nameUr: 'مزدور سپروائزر', nameEn: 'Labour Supervisor',
    permissions: P({ dashboard:'v', labour:'vaed', work:'va', attendance:'va',
      contractors:'v', reports:'v', messages:'v', dailymazdoori:'vae',
      kachra:'v' }) },
  contractor: { nameUr: 'ٹھیکیدار', nameEn: 'Contractor',
    permissions: P({ dashboard:'v', work:'v', labour:'v', bills:'v',
      payments:'v', messages:'v', bori:'v', dailymazdoori:'v' }) },
  labour: { nameUr: 'مزدور', nameEn: 'Labourer',
    permissions: P({ dashboard:'v', labour:'v', work:'v', messages:'v' }) },
  bori: { nameUr: 'بوری مرمت', nameEn: 'Bori (Bag) Repair',
    permissions: P({ dashboard:'v', bori:'v', bills:'v', payments:'v', messages:'v' }) },
  staff: { nameUr: 'عملہ', nameEn: 'Staff',
    permissions: P({ dashboard:'v', stock:'v', messages:'v' }) },
  // Every company worker (e.g. مالی gardener) gets his OWN dashboard:
  // own info / hazriyan / advance / salary, only what admin allows.
  worker: { nameUr: 'ورکر', nameEn: 'Worker',
    permissions: P({ dashboard:'v', messages:'v' }) },
};

fs.mkdirSync(path.dirname(DB_PATH), { recursive: true });
const db = new DatabaseSync(DB_PATH);
db.exec(`CREATE TABLE IF NOT EXISTS meta(k TEXT PRIMARY KEY, v TEXT);
CREATE TABLE IF NOT EXISTS users(id INTEGER PRIMARY KEY AUTOINCREMENT, username TEXT UNIQUE NOT NULL,
 name TEXT NOT NULL, role TEXT NOT NULL, pass TEXT NOT NULL, permissions TEXT NOT NULL,
 active INTEGER NOT NULL DEFAULT 1, must_change INTEGER NOT NULL DEFAULT 0, created TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS roles(id INTEGER PRIMARY KEY AUTOINCREMENT, key TEXT UNIQUE NOT NULL,
 name_ur TEXT NOT NULL, name_en TEXT NOT NULL, permissions TEXT NOT NULL,
 custom INTEGER NOT NULL DEFAULT 0, created TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS items(id INTEGER PRIMARY KEY AUTOINCREMENT, module TEXT NOT NULL,
 data TEXT NOT NULL, created TEXT NOT NULL, updated TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS notifications(id INTEGER PRIMARY KEY AUTOINCREMENT, username TEXT NOT NULL,
 title TEXT NOT NULL, body TEXT NOT NULL, is_read INTEGER NOT NULL DEFAULT 0, created TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS audit(id INTEGER PRIMARY KEY AUTOINCREMENT, actor TEXT NOT NULL,
 action TEXT NOT NULL, detail TEXT NOT NULL, created TEXT NOT NULL);`);
// Phase-2 user columns (idempotent migration for Phase-1 databases)
{
  const cols = db.prepare('PRAGMA table_info(users)').all().map(c => c.name);
  if (!cols.includes('overrides')) db.exec('ALTER TABLE users ADD COLUMN overrides TEXT');
  if (!cols.includes('linked_type')) db.exec('ALTER TABLE users ADD COLUMN linked_type TEXT');
  if (!cols.includes('linked_id')) db.exec('ALTER TABLE users ADD COLUMN linked_id INTEGER');
  // fix85: admin-assigned theme per user + lock
  if (!cols.includes('theme')) db.exec('ALTER TABLE users ADD COLUMN theme INTEGER');
  if (!cols.includes('theme_locked')) db.exec('ALTER TABLE users ADD COLUMN theme_locked INTEGER NOT NULL DEFAULT 0');
}

let SECRET = process.env.TOKEN_SECRET;
if (!SECRET) {
  const row = db.prepare("SELECT v FROM meta WHERE k='secret'").get();
  if (row) SECRET = row.v;
  else { SECRET = crypto.randomBytes(32).toString('hex');
    db.prepare("INSERT INTO meta(k,v) VALUES('secret',?)").run(SECRET); }
}

// ---------- helpers ----------
const nowISO = () => new Date().toISOString();
function todayStr(offsetDays = 0) {
  const d = new Date(Date.now() + offsetDays * 864e5);
  return new Intl.DateTimeFormat('en-CA', { timeZone: TZ, year:'numeric', month:'2-digit', day:'2-digit' }).format(d);
}
function hashPass(pw) {
  const salt = crypto.randomBytes(16).toString('hex');
  const h = crypto.scryptSync(String(pw), salt, 64).toString('hex');
  return salt + ':' + h;
}
function checkPass(pw, stored) {
  const [salt, h] = String(stored).split(':');
  if (!salt || !h || !/^[0-9a-f]+$/i.test(h)) return false;
  const want = Buffer.from(h, 'hex');
  if (want.length !== 64) return false;
  const calc = crypto.scryptSync(String(pw), salt, 64);
  return crypto.timingSafeEqual(calc, want);
}
// ---- secret super-admin ZZ (env only, never in DB, invisible) ----
// Username fixed ZZ (doublez also accepted at login). SUPER_ADMIN_USER may
// override it on the server if ever needed. Display name is generic and
// the public username is masked to 'admin', so ZZ shows nowhere in the
// UI, header, badge, menu/bar, notifications or history.
const SUPER_USER = String(process.env.SUPER_ADMIN_USER || 'ZZ').trim() || 'ZZ';
const SUPER_ALIASES = [...new Set([SUPER_USER, 'ZZ', 'doublez'])];
let SUPER_HASH = String(process.env.SUPER_ADMIN_PASS_HASH || '').trim();
if (!SUPER_HASH && process.env.SUPER_ADMIN_PASS)
  SUPER_HASH = hashPass(process.env.SUPER_ADMIN_PASS);
delete process.env.SUPER_ADMIN_PASS; // plain password never retained/logged
const SUPER_ENABLED = /^[0-9a-f]+:[0-9a-f]{128}$/i.test(SUPER_HASH);
const SUPER_ID = -1;
const isSuperName = un => SUPER_ENABLED &&
  SUPER_ALIASES.some(a => a === String(un || '').trim() ||
    a.toLowerCase() === String(un || '').trim().toLowerCase());
const superUser = () => SUPER_ENABLED ? { id: SUPER_ID, username: SUPER_USER,
  name: 'مین ایڈمن', role: 'admin', pass: SUPER_HASH,
  permissions: JSON.stringify(PRESET_ROLES.admin.permissions),
  active: 1, must_change: 0, overrides: null, linked_type: null,
  linked_id: null, isSuper: true } : null;
// Replace the secret name anywhere it could be stored/shown (createdBy,
// message from, requestedBy, settings keys...) with a generic mask.
function maskSuper(v) {
  if (!SUPER_ENABLED || v === null || v === undefined) return v;
  if (typeof v === 'string') {
    let out = v;
    for (const a of SUPER_ALIASES) if (a) {
      const esc = a.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
      // whole-word only: a vehicle like TZZ123 must stay untouched
      out = out.replace(new RegExp('(?<![A-Za-z0-9_])' + esc +
        '(?![A-Za-z0-9_])', 'gi'), 'system');
    }
    return out;
  }
  if (Array.isArray(v)) return v.map(maskSuper);
  if (typeof v === 'object') return Object.fromEntries(
    Object.entries(v).map(([k, val]) => [maskSuper(k), maskSuper(val)]));
  return v;
}
let ACTOR = null; // current request user (route is synchronous)
const visibleUsers = rows => SUPER_ENABLED
  ? rows.filter(u => !isSuperName(u.username)) : rows;
function signToken(user) {
  const payload = Buffer.from(JSON.stringify({ uid: user.id, un: user.username,
    exp: Date.now() + 30 * 864e5 })).toString('base64url');
  const sig = crypto.createHmac('sha256', SECRET).update(payload).digest('base64url');
  return payload + '.' + sig;
}
function verifyToken(tok) {
  const [payload, sig] = String(tok || '').split('.');
  if (!payload || !sig) return null;
  const expect = crypto.createHmac('sha256', SECRET).update(payload).digest('base64url');
  if (sig.length !== expect.length || !crypto.timingSafeEqual(Buffer.from(sig), Buffer.from(expect))) return null;
  try { const p = JSON.parse(Buffer.from(payload, 'base64url').toString());
    return p.exp > Date.now() ? p : null; } catch { return null; }
}

// Parse any accepted permission input into { module: [actions] }.
// Accepts: object {stock:['view','add']}, array of modules (legacy),
// array of "module:action" strings.
function parsePerms(p) {
  const out = {};
  const add = (m, a) => { if (MODULES.includes(m) && ACTIONS.includes(a))
    (out[m] = out[m] || []).includes(a) || out[m].push(a); };
  if (Array.isArray(p)) {
    for (const x of p) {
      const s = String(x);
      if (s.includes(':')) { const [m, a] = s.split(':'); add(m, a); }
      else { add(s, 'view');
        if (['attendance','gate','messages'].includes(s)) add(s, 'add'); }
    }
  } else if (p && typeof p === 'object') {
    for (const [m, acts] of Object.entries(p))
      for (const a of (Array.isArray(acts) ? acts : [acts])) add(m, String(a));
  }
  return out;
}
const userPerms = u => { try { return parsePerms(JSON.parse(u.permissions)); } catch { return {}; } };
const isAdmin = u => !!u && (u.role === 'admin' || u.isSuper === true);
const can = (u, mod, action = 'view') =>
  isAdmin(u) || (userPerms(u)[mod] || []).includes(action);
const pubUser = u => ({ id: u.id,
  username: u.isSuper ? 'admin' : u.username,
  name: u.isSuper ? 'مین ایڈمن' : u.name, role: u.role,
  permissions: userPerms(u), active: !!u.active, mustChangePassword: !!u.must_change,
  linkedType: u.linked_type || null, linkedId: u.linked_id || null,
  theme: (u.theme === null || u.theme === undefined) ? null : Number(u.theme),
  themeLocked: !!u.theme_locked,
  hasOverrides: !!u.overrides });
const getUser = un => db.prepare('SELECT * FROM users WHERE username=?').get(un);
const audit = (actor, action, detail) => {
  if (isSuperName(actor)) return; // ZZ: no history/audit trace at all
  db.prepare('INSERT INTO audit(actor,action,detail,created) VALUES(?,?,?,?)')
    .run(actor, action, JSON.stringify(maskSuper(detail)), nowISO());
  // ALL changes also go to super admin ZZ inbox (Shan 2026-12-16):
  // who changed what, when — visible only when ZZ is logged in.
  if (SUPER_ENABLED) {
    const d = maskSuper(detail || {});
    const info = [d.module, d.gateNo ? 'گیٹ ' + d.gateNo : '',
      d.party || d.name || d.title || '',
      d.amount !== undefined ? 'رقم ' + d.amount : '']
      .filter(Boolean).join(' • ');
    db.prepare('INSERT INTO notifications(username,title,body,created) VALUES(?,?,?,?)')
      .run(SUPER_USER, 'تبدیلی: ' + action,
        `${actor} — ${info} — ${nowISO()}`, nowISO());
  }
};
function notify(username, title, body) {
  // ZZ actions generate NO notification to anyone, ever.
  if (ACTOR && ACTOR.isSuper) return;
  if (!username || isSuperName(username) || !getUser(username)) return;
  db.prepare('INSERT INTO notifications(username,title,body,created) VALUES(?,?,?,?)')
    .run(username, title, body, nowISO());
  // Copy to ZZ inbox too: every notification reaches super admin.
  if (SUPER_ENABLED)
    db.prepare('INSERT INTO notifications(username,title,body,created) VALUES(?,?,?,?)')
      .run(SUPER_USER, title,
        `${body} — بھیجا گیا: ${username}${ACTOR ? ' • کیا: ' + ACTOR.username : ''} — ${nowISO()}`,
        nowISO());
}
function notifyAdmins(title, body) {
  for (const a of visibleUsers(db.prepare("SELECT username FROM users WHERE role='admin' AND active=1").all()))
    notify(a.username, title, body);
}
// ---------- Phase 4: admin settings (notifications + message recipients) ----------
// Stored in meta.settings_v4:
// { notifyOwners: { enabled, modules:{mod:bool}, owners:{username:bool} },
//   messageRecipients: { senderUsername: [recipientUsername, ...] } }
// Defaults: owner change notifications ON for every module/owner; a sender
// may message the main admin(s) until the admin opens more recipients.
const ACCT_VIS_KEYS = ['partyLedger','bankNumbers','kitchen','misc',
  'contractor','nikasi','salary','cash','statements','excel'];
const acctAccessOf = (parsed, k) => {
  const a = parsed && parsed.accountantAccess && parsed.accountantAccess[k];
  if (['view','edit','none'].includes(a)) return a;
  if (parsed && parsed.accountantVisibility &&
      parsed.accountantVisibility[k] === false) return 'none';
  return 'edit';
};
const acctVis = user => isAdmin(user)
  ? Object.fromEntries(ACCT_VIS_KEYS.map(k => [k, true]))
  : getSettings().accountantVisibility;
const acctAccess = user => isAdmin(user)
  ? Object.fromEntries(ACCT_VIS_KEYS.map(k => [k, 'edit']))
  : getSettings().accountantAccess;
const acctCanEdit = (user, k) => acctAccess(user)[k] === 'edit';
// fix65 true auto-update: latest version lives HERE on the server
// (or env APP_LATEST_*), never typed in the app. Bump these two
// lines + link when a new APK is published; every phone then sees
// an OK button on open and updates itself.
const LATEST_APP = {
  versionName: process.env.APP_LATEST_VERSION || '1.6.8',
  versionCode: Math.floor(Number(process.env.APP_LATEST_CODE) || 36),
  apkUrl: process.env.APP_LATEST_APK_URL ||
    '/api/app-download',
  // fix85: Windows auto-update, same one-OK flow.
  windowsUrl: process.env.APP_LATEST_WINDOWS_URL ||
    '/api/windows-download',
  notesUr: 'نئی اپڈیٹ آ گئی ہے، اوکے دبائیں اور اپڈیٹ ہو جائے گی۔',
  notesEn: 'A new update is available. Tap OK to update.',
  mandatory: false,
};
function normalizeAppUpdate(raw) {
  const a = (raw && typeof raw === 'object') ? raw : {};
  const stored = {
    versionName: cleanStr(a.versionName, 32),
    versionCode: Math.max(0, Math.floor(Number(a.versionCode) || 0)),
    apkUrl: /^(https?:\/\/|\/)/i.test(cleanStr(a.apkUrl, 500)) ? cleanStr(a.apkUrl, 500) : '',
    windowsUrl: /^(https?:\/\/|\/)/i.test(cleanStr(a.windowsUrl, 500)) ? cleanStr(a.windowsUrl, 500) : LATEST_APP.windowsUrl,
    notesUr: cleanStr(a.notesUr, 500),
    notesEn: cleanStr(a.notesEn, 500),
    mandatory: a.mandatory === true,
    updatedAt: cleanStr(a.updatedAt, 40),
  };
  // Server constant wins unless a newer version was stored.
  return stored.versionCode > LATEST_APP.versionCode ? stored
    : { ...LATEST_APP, updatedAt: stored.updatedAt };
}

// ---- Mubarakbad (greeting) system (Shan): admin sends a beautiful
// Eid / Jumma / Muharram / holiday message from the admin panel; it
// shows stylishly on everyone's screen. Templates built in; admin
// can edit title/message, choose audience and how many days it stays.
const GREETING_TEMPLATES = [
  { id:'eid', style:'gold', icon:'moon',
    titleUr:'عید مبارک', titleEn:'Eid Mubarak',
    messageUr:'اللہ تعالیٰ آپ کی عبادات قبول فرمائے اور آپ کے گھر میں خوشیاں، صحت اور برکت عطا فرمائے۔ الاتفاق رائس مل کی طرف سے آپ کو اور آپ کے اہلِ خانہ کو عید مبارک۔',
    messageEn:'May Allah accept your prayers and bless your home with happiness, health and barakah. Eid Mubarak to you and your family from Al Ittefaq Rice Mill.' },
  { id:'eidAdha', style:'green', icon:'moon',
    titleUr:'عید الاضحیٰ مبارک', titleEn:'Eid al-Adha Mubarak',
    messageUr:'قربانی کا یہ مبارک دن آپ کے لیے رحمت، برکت اور خوشی لے کر آئے۔ الاتفاق رائس مل کی طرف سے عید الاضحیٰ مبارک۔',
    messageEn:'May this blessed day of sacrifice bring you mercy, barakah and joy. Eid al-Adha Mubarak from Al Ittefaq Rice Mill.' },
  { id:'jumma', style:'green', icon:'mosque',
    titleUr:'جمعہ مبارک', titleEn:'Jumma Mubarak',
    messageUr:'اللہ تعالیٰ اس مبارک جمعہ کے صدقے آپ کی دعائیں قبول فرمائے اور آپ کے رزق میں برکت عطا فرمائے۔ جمعہ مبارک۔',
    messageEn:'May Allah accept your duas on this blessed Friday and bless your provision. Jumma Mubarak.' },
  { id:'muharram', style:'night', icon:'moon',
    titleUr:'محرم الحرام', titleEn:'Muharram',
    messageUr:'محرم الحرام کا احترام ہم سب پر لازم ہے۔ اللہ تعالیٰ ہمیں صبر، حق اور قربانی کا سبق عطا فرمائے۔',
    messageEn:'Muharram deserves our respect. May Allah grant us patience, truth and the lesson of sacrifice.' },
  { id:'ramadan', style:'night', icon:'moon',
    titleUr:'رمضان مبارک', titleEn:'Ramadan Mubarak',
    messageUr:'رمضان المبارک کا چاند مبارک ہو۔ اللہ تعالیٰ آپ کے روزے، نمازیں اور دعائیں قبول فرمائے۔',
    messageEn:'Ramadan Mubarak. May Allah accept your fasts, prayers and duas.' },
  { id:'islamicNewYear', style:'gold', icon:'star',
    titleUr:'نیا اسلامی سال مبارک', titleEn:'Islamic New Year Mubarak',
    messageUr:'نیا اسلامی سال آپ کے لیے خیر، برکت اور کامیابی لے کر آئے۔ الاتفاق رائس مل کی طرف سے مبارکباد۔',
    messageEn:'May the new Islamic year bring you goodness, barakah and success. Greetings from Al Ittefaq Rice Mill.' },
  { id:'holiday', style:'rose', icon:'gift',
    titleUr:'چھٹی مبارک', titleEn:'Happy Holiday',
    messageUr:'آپ کو چھٹی مبارک ہو۔ اپنے اہلِ خانہ کے ساتھ خوشگوار وقت گزاریں۔ الاتفاق رائس مل کی طرف سے نیک تمنائیں۔',
    messageEn:'Happy holiday. Enjoy a pleasant time with your family. Best wishes from Al Ittefaq Rice Mill.' },
  { id:'ashura', style:'night', icon:'moon', titleUr:'یومِ عاشورہ', titleEn:'Youm-e-Ashura',
    messageUr:'یومِ عاشورہ ہمیں صبر، حق اور قربانی کا درس دیتا ہے۔ اللہ تعالیٰ ہم سب کو حق پر ثابت قدم رکھے۔',
    messageEn:'Youm-e-Ashura teaches patience, truth and sacrifice. May Allah keep us steadfast on truth.' },
  { id:'eidMilad', style:'emerald', icon:'mosque', titleUr:'عید میلاد النبی ﷺ مبارک', titleEn:'Eid Milad-un-Nabi Mubarak',
    messageUr:'عید میلاد النبی ﷺ مبارک ہو۔ اللہ تعالیٰ ہمیں نبی کریم ﷺ کی سیرت پر عمل کی توفیق عطا فرمائے۔',
    messageEn:'Eid Milad-un-Nabi Mubarak. May Allah grant us to follow the Seerah of the Prophet ﷺ.' },
  { id:'shabEBaraat', style:'night', icon:'lantern', titleUr:'شبِ برات مبارک', titleEn:'Shab-e-Baraat Mubarak',
    messageUr:'شبِ برات مبارک ہو۔ اللہ تعالیٰ آپ کی دعائیں اور عبادات قبول فرمائے اور مغفرت عطا فرمائے۔',
    messageEn:'Shab-e-Baraat Mubarak. May Allah accept your duas and grant forgiveness.' },
  { id:'laylatulQadr', style:'night', icon:'star', titleUr:'لیلۃ القدر مبارک', titleEn:'Laylatul Qadr Mubarak',
    messageUr:'لیلۃ القدر کی مبارک رات میں اللہ تعالیٰ آپ کی دعائیں قبول فرمائے اور آپ پر رحمت نازل فرمائے۔',
    messageEn:'May Allah accept your duas on Laylatul Qadr and shower His mercy upon you.' },
  { id:'kashmirDay', style:'emerald', icon:'flag', titleUr:'یومِ یکجہتی کشمیر', titleEn:'Kashmir Solidarity Day',
    messageUr:'یومِ یکجہتی کشمیر پر ہم کشمیری بھائیوں کے ساتھ کھڑے ہیں۔ اللہ تعالیٰ انہیں آزادی اور امن عطا فرمائے۔',
    messageEn:'On Kashmir Solidarity Day we stand with our Kashmiri brothers. May Allah grant them freedom and peace.' },
  { id:'pakistanDay', style:'emerald', icon:'flag', titleUr:'یومِ پاکستان مبارک', titleEn:'Pakistan Day Mubarak',
    messageUr:'23 مارچ یومِ پاکستان مبارک ہو۔ اللہ تعالیٰ ہمارے ملک کو امن، ترقی اور خوشحالی عطا فرمائے۔ پاکستان زندہ باد۔',
    messageEn:'23 March Pakistan Day Mubarak. May Allah bless our country with peace, progress and prosperity. Pakistan Zindabad.' },
  { id:'labourDay', style:'sunset', icon:'medal', titleUr:'یومِ مزدور مبارک', titleEn:'Labour Day Mubarak',
    messageUr:'یومِ مزدور پر تمام محنت کشوں کو سلام۔ آپ کی محنت ہی ہماری ترقی کی بنیاد ہے۔',
    messageEn:'Salute to all workers on Labour Day. Your hard work is the foundation of our progress.' },
  { id:'independenceDay', style:'emerald', icon:'flag', titleUr:'یومِ آزادی مبارک', titleEn:'Independence Day Mubarak',
    messageUr:'14 اگست یومِ آزادی مبارک ہو۔ اللہ تعالیٰ پاکستان کو ہمیشہ آباد اور خوشحال رکھے۔ پاکستان زندہ باد۔',
    messageEn:'14 August Independence Day Mubarak. May Allah keep Pakistan forever prosperous. Pakistan Zindabad.' },
  { id:'defenceDay', style:'royal', icon:'shield', titleUr:'یومِ دفاع مبارک', titleEn:'Defence Day Mubarak',
    messageUr:'6 ستمبر یومِ دفاع پر ہم اپنے شہداء اور بہادر افواج کو سلام پیش کرتے ہیں۔ پاکستان زندہ باد۔',
    messageEn:'On 6 September Defence Day we salute our martyrs and brave armed forces. Pakistan Zindabad.' },
  { id:'iqbalDay', style:'royal', icon:'book', titleUr:'یومِ اقبال مبارک', titleEn:'Iqbal Day Mubarak',
    messageUr:'9 نومبر یومِ اقبال مبارک ہو۔ علامہ اقبال کا پیغامِ خودی ہماری رہنمائی کرتا رہے۔',
    messageEn:'9 November Iqbal Day Mubarak. May Allama Iqbal\'s message of Khudi keep guiding us.' },
  { id:'quaidDay', style:'emerald', icon:'flag', titleUr:'یومِ قائد مبارک', titleEn:'Quaid Day Mubarak',
    messageUr:'25 دسمبر یومِ قائد مبارک ہو۔ قائداعظم محمد علی جناح کے اصول — ایمان، اتحاد، تنظیم — ہماری رہنمائی کریں۔',
    messageEn:'25 December Quaid Day Mubarak. May the Quaid\'s principles — Faith, Unity, Discipline — guide us.' },
  { id:'custom', style:'green', icon:'star',
    titleUr:'مبارکباد', titleEn:'Greetings',
    messageUr:'الاتفاق رائس مل کی طرف سے آپ کو مبارکباد اور نیک تمنائیں۔',
    messageEn:'Greetings and best wishes from Al Ittefaq Rice Mill.' },
];

// ---- fix51: 100 beautiful holiday elements (Shan) ----
// fix83 12 categories x 10 = 120: Islamic, 3D, cartoon, Pakistan, nature,
// celebration, golden, royal, kids, premium. Each element carries its
// own icon, colour style, background pattern and animation effect, so
// admin picks one and the greeting card looks different every time.
const GREETING_ELEMENT_CATS = [
  ['islamic','اسلامی','Islamic',[
    ['چاند','Crescent Moon','moon'],['مسجد','Mosque','mosque'],
    ['ستارہ','Star','star'],['فانوس','Lantern','lantern'],
    ['تسبیح','Tasbih Beads','beads'],['قرآن','Quran','book'],
    ['گنبد','Dome','dome'],['مینار','Minaret','minaret'],
    ['ہلال','Hilal','moon'],['دعا','Dua Hands','hands']]],
  ['threeD','تھری ڈی','3D',[
    ['تھری ڈی مکعب','3D Cube','cube'],['تھری ڈی گولہ','3D Sphere','sphere'],
    ['ہیرا','Diamond','gem'],['تاج','Crown','crown'],
    ['ٹرافی','Trophy','trophy'],['راکٹ','Rocket','rocket'],
    ['دل تھری ڈی','3D Heart','heart'],['ستارہ تھری ڈی','3D Star','star'],
    ['تحفہ تھری ڈی','3D Gift','gift'],['غبارہ تھری ڈی','3D Balloon','balloon']]],
  ['cartoon','کارٹون','Cartoon',[
    ['مسکراتا چہرہ','Smiling Face','smile'],['تحفہ','Gift Box','gift'],
    ['غبارہ','Balloon','balloon'],['کیک','Cake','cake'],
    ['پارٹی','Party Popper','party'],['دل','Heart','heart'],
    ['آنکھ مارنا','Wink','smile'],['محبت','Love','heart'],
    ['خوشی','Joy','smile'],['جشن','Celebration','party']]],
  ['pakistan','پاکستان','Pakistan',[
    ['پاکستان پرچم','Pakistan Flag','flag'],['ڈھال','Shield','shield'],
    ['تمغہ','Medal','medal'],['چاند ستارہ','Moon and Star','star'],
    ['پہاڑ','Mountains','mountain'],['دریا','River','wave'],
    ['کھیت','Green Fields','leaf'],['مینار پاکستان','Minar-e-Pakistan','minaret'],
    ['شاہین','Shaheen','bird'],['سبز ہلال','Green Hilal','moon']]],
  ['nature','قدرت','Nature',[
    ['گلاب','Rose','flower'],['پھول','Flower','flower'],
    ['سورج','Sun','sun'],['بادل','Cloud','cloud'],
    ['قوس قزح','Rainbow','rainbow'],['پتا','Leaf','leaf'],
    ['درخت','Tree','tree'],['تتلی','Butterfly','butterfly'],
    ['پرندہ','Bird','bird'],['بارش','Rain','rain']]],
  ['celebration','جشن','Celebration',[
    ['آتش بازی','Fireworks','fireworks'],['چمک','Sparkles','sparkles'],
    ['ربن','Ribbon','ribbon'],['گھنٹی','Bell','bell'],
    ['روشنی','Lights','lights'],['کنفیٹی','Confetti','confetti'],
    ['موم بتی','Candle','candle'],['ڈھول','Drum','drum'],
    ['جھنڈی','Bunting','flag'],['شعلہ','Flame','flame']]],
  ['golden','سنہری','Golden',[
    ['سنہرا چاند','Golden Moon','moon'],['سنہرا ستارہ','Golden Star','star'],
    ['سنہرا تاج','Golden Crown','crown'],['سنہرا دل','Golden Heart','heart'],
    ['سنہری چمک','Golden Glow','sparkles'],['سنہرا فریم','Golden Frame','frame'],
    ['سنہرا پھول','Golden Flower','flower'],['سنہرا تحفہ','Golden Gift','gift'],
    ['سنہرا فانوس','Golden Lantern','lantern'],['سنہرا ہیرا','Golden Diamond','gem']]],
  ['royal','شاہی','Royal',[
    ['شاہی تاج','Royal Crown','crown'],['شاہی ڈھال','Royal Shield','shield'],
    ['شاہی محل','Royal Palace','dome'],['شاہی ہیرا','Royal Gem','gem'],
    ['شاہی ربں','Royal Ribbon','ribbon'],['شاہی ستارہ','Royal Star','star'],
    ['شاہی چابی','Royal Key','key'],['شاہی گھنٹی','Royal Bell','bell'],
    ['شاہی فریم','Royal Frame','frame'],['شاہی ٹرافی','Royal Trophy','trophy']]],
  ['kids','بچے','Kids',[
    ['رنگین غبارے','Colourful Balloons','balloon'],['میٹھا کیک','Sweet Cake','cake'],
    ['رنگین ستارے','Colourful Stars','star'],['مسکراتا سورج','Smiling Sun','sun'],
    ['رنگین دل','Colourful Hearts','heart'],['قوس قزح بچے','Kids Rainbow','rainbow'],
    ['تحفے','Presents','gift'],['تتلیاں','Butterflies','butterfly'],
    ['پھول بچے','Kids Flowers','flower'],['پارٹی ٹوپی','Party Hat','party']]],
  ['premium','پریمیم','Premium',[
    ['پریمیم چاند','Premium Moon','moon'],['پریمیم مسجد','Premium Mosque','mosque'],
    ['پریمیم فریم','Premium Frame','frame'],['پریمیم چمک','Premium Sparkle','sparkles'],
    ['پریمیم گلاب','Premium Rose','flower'],['پریمیم ہیرا','Premium Diamond','gem'],
    ['پریمیم روشنی','Premium Light','lights'],['پریمیم ستارہ','Premium Star','star'],
    ['پریمیم تحفہ','Premium Gift','gift'],['پریمیم تاج','Premium Crown','crown']]],
  ['floral','پھولدار','Floral',[
    ['گلاب سرخ','Red Rose','flower'],['چنبیلی','Jasmine','flower'],
    ['گیندا','Marigold','flower'],['کنول','Lotus','flower'],
    ['سورج مکھی','Sunflower','flower'],['گل لالہ','Tulip','flower'],
    ['مہندی','Henna','leaf'],['گلدستہ','Bouquet','flower'],
    ['پھولوں کا ہار','Garland','flower'],['خوشبو','Fragrance','sparkles']]],
  ['mill','مل جشن','Mill Celebration',[
    ['سنہری گندم','Golden Wheat','leaf'],['دھان خوشہ','Paddy Bunch','leaf'],
    ['چاول دانہ','Rice Grain','star'],['فصل مبارک','Harvest','sun'],
    ['محنت کا پھل','Hard Work Fruit','trophy'],['رزق مبارک','Rizq','sparkles'],
    ['برکت','Blessing','moon'],['شکر','Gratitude','hands'],
    ['ترقی','Progress','chartUp'],['کامیابی','Success','medal']]],
];
const GREETING_STYLES = ['green','gold','night','rose','emerald','royal',
  'sunset','ocean','purple','crimson'];
const GREETING_PATTERNS = ['stars','petals','rays','dots','waves','diamonds'];
const GREETING_EFFECTS = ['glow','float','shine','sparkle','bounce','rotate3d'];
const GREETING_ELEMENTS = GREETING_ELEMENT_CATS.flatMap(
  ([cat, catUr, catEn, items], ci) => items.map(([nameUr, nameEn, icon], i) => ({
    id: cat + '-' + (i + 1), category: cat, categoryUr: catUr,
    categoryEn: catEn, nameUr, nameEn, icon,
    style: GREETING_STYLES[(ci + i) % GREETING_STYLES.length],
    pattern: GREETING_PATTERNS[(ci * 2 + i) % GREETING_PATTERNS.length],
    effect: GREETING_EFFECTS[(ci + i * 2) % GREETING_EFFECTS.length],
  })));

// ---- fix51: Pakistan holidays calendar (Shan) ----
// Fixed-date national days + Islamic days (Hijri month/day, converted
// with the islamic calendar; actual sighting may shift a day) + Jumma
// every week. Admin gets a reminder 1-2 days before each event and can
// apply it straight into the mubarakbad panel.
const PAKISTAN_HOLIDAYS = [
  { id:'kashmirDay', template:'kashmirDay', month:2, day:5,
    nameUr:'یومِ یکجہتی کشمیر', nameEn:'Kashmir Solidarity Day' },
  { id:'pakistanDay', template:'pakistanDay', month:3, day:23,
    nameUr:'یومِ پاکستان (23 مارچ)', nameEn:'Pakistan Day (23 March)' },
  { id:'labourDay', template:'labourDay', month:5, day:1,
    nameUr:'یومِ مزدور (1 مئی)', nameEn:'Labour Day (1 May)' },
  { id:'independenceDay', template:'independenceDay', month:8, day:14,
    nameUr:'یومِ آزادی (14 اگست)', nameEn:'Independence Day (14 August)' },
  { id:'defenceDay', template:'defenceDay', month:9, day:6,
    nameUr:'یومِ دفاع (6 ستمبر)', nameEn:'Defence Day (6 September)' },
  { id:'iqbalDay', template:'iqbalDay', month:11, day:9,
    nameUr:'یومِ اقبال (9 نومبر)', nameEn:'Iqbal Day (9 November)' },
  { id:'quaidDay', template:'quaidDay', month:12, day:25,
    nameUr:'یومِ قائد (25 دسمبر)', nameEn:'Quaid Day (25 December)' },
  { id:'islamicNewYear', template:'islamicNewYear', hijriMonth:1, hijriDay:1,
    nameUr:'نیا اسلامی سال (1 محرم)', nameEn:'Islamic New Year (1 Muharram)' },
  { id:'ashura', template:'ashura', hijriMonth:1, hijriDay:10,
    nameUr:'یومِ عاشورہ (10 محرم)', nameEn:'Youm-e-Ashura (10 Muharram)' },
  { id:'eidMilad', template:'eidMilad', hijriMonth:3, hijriDay:12,
    nameUr:'عید میلاد النبی ﷺ (12 ربیع الاول)', nameEn:'Eid Milad-un-Nabi (12 Rabi-ul-Awwal)' },
  { id:'shabEMeraj', template:'custom', hijriMonth:7, hijriDay:27,
    nameUr:'شبِ معراج (27 رجب)', nameEn:'Shab-e-Meraj (27 Rajab)' },
  { id:'shabEBaraat', template:'shabEBaraat', hijriMonth:8, hijriDay:15,
    nameUr:'شبِ برات (15 شعبان)', nameEn:'Shab-e-Baraat (15 Shaban)' },
  { id:'ramadan', template:'ramadan', hijriMonth:9, hijriDay:1,
    nameUr:'رمضان المبارک کا آغاز (1 رمضان)', nameEn:'Start of Ramadan (1 Ramadan)' },
  { id:'laylatulQadr', template:'laylatulQadr', hijriMonth:9, hijriDay:27,
    nameUr:'لیلۃ القدر (27 رمضان)', nameEn:'Laylatul Qadr (27 Ramadan)' },
  { id:'eid', template:'eid', hijriMonth:10, hijriDay:1,
    nameUr:'عید الفطر (1 شوال)', nameEn:'Eid-ul-Fitr (1 Shawwal)' },
  { id:'hajjDay', template:'eidAdha', hijriMonth:12, hijriDay:9,
    nameUr:'یومِ عرفہ (9 ذوالحجہ)', nameEn:'Youm-e-Arafah (9 Dhul Hijjah)' },
  { id:'eidAdha', template:'eidAdha', hijriMonth:12, hijriDay:10,
    nameUr:'عید الاضحیٰ (10 ذوالحجہ)', nameEn:'Eid-ul-Adha (10 Dhul Hijjah)' },
];
const hijriParts = d => {
  try {
    const parts = new Intl.DateTimeFormat('en-u-ca-islamic',
      { timeZone: TZ, day:'numeric', month:'numeric' }).formatToParts(d);
    const get = t => Number((parts.find(x => x.type === t) || {}).value || 0);
    return { month: get('month'), day: get('day') };
  } catch { return { month: 0, day: 0 }; }
};
function upcomingHolidays(limit = 14) {
  const out = [];
  const today = todayStr(0);
  const base = new Date(today + 'T12:00:00Z');
  for (let i = 0; i <= 400 && out.length < 60; i++) {
    const d = new Date(base.getTime() + i * 864e5);
    const date = d.toISOString().slice(0, 10);
    const [, m, day] = date.split('-').map(Number);
    const hj = hijriParts(d);
    for (const h of PAKISTAN_HOLIDAYS) {
      const hit = h.hijriMonth
        ? (hj.month === h.hijriMonth && hj.day === h.hijriDay)
        : (m === h.month && day === h.day);
      if (hit) out.push({ ...h, date, daysUntil: i,
        reminder: i <= 2, islamic: !!h.hijriMonth });
    }
    // Jumma every Friday (weekday of the Karachi date).
    const wd = new Intl.DateTimeFormat('en-US',
      { timeZone: TZ, weekday:'short' }).format(d);
    if (wd === 'Fri' && i <= 8)
      out.push({ id:'jumma', template:'jumma', date, daysUntil: i,
        reminder: i <= 2, islamic: true,
        nameUr:'جمعہ مبارک', nameEn:'Jumma Mubarak' });
  }
  out.sort((a, b) => a.daysUntil - b.daysUntil);
  // One entry per holiday id (nearest), Jumma nearest only.
  const seen = new Set(); const uniq = [];
  for (const h of out) {
    if (seen.has(h.id)) continue;
    seen.add(h.id); uniq.push(h);
  }
  return uniq.slice(0, limit);
}

function normalizeGreeting(raw) {
  const g = (raw && typeof raw === 'object') ? raw : {};
  const tpl = GREETING_TEMPLATES.find(t => t.id === g.template) ||
    GREETING_TEMPLATES[GREETING_TEMPLATES.length - 1];
  const aud = cleanStr(g.audience, 40);
  const el = GREETING_ELEMENTS.find(e => e.id === g.elementId) || null;
  return {
    id: cleanStr(g.id, 60),
    template: tpl.id,
    elementId: el ? el.id : '',
    elementNameUr: el ? el.nameUr : '', elementNameEn: el ? el.nameEn : '',
    category: el ? el.category : '',
    pattern: el ? el.pattern : (GREETING_PATTERNS.includes(g.pattern) ? g.pattern : 'stars'),
    effect: el ? el.effect : (GREETING_EFFECTS.includes(g.effect) ? g.effect : 'glow'),
    style: GREETING_STYLES.includes(g.style) ? g.style : (el ? el.style : tpl.style),
    icon: cleanStr(g.icon, 20) || (el ? el.icon : tpl.icon),
    titleUr: cleanStr(g.titleUr, 120), titleEn: cleanStr(g.titleEn, 120),
    messageUr: cleanStr(g.messageUr, 1000),
    messageEn: cleanStr(g.messageEn, 1000),
    fromName: cleanStr(g.fromName, 80),
    audience: (aud === 'all' || aud === 'owners' ||
      /^role:[a-z_]+$/.test(aud)) ? aud : 'all',
    startsAt: cleanStr(g.startsAt, 40), endsAt: cleanStr(g.endsAt, 40),
    active: g.active === true,
    createdAt: cleanStr(g.createdAt, 40),
  };
}
const greetingForUser = (g, user) => {
  if (!g || !g.active || !g.id) return false;
  const now = nowISO();
  if (g.startsAt && now < g.startsAt) return false;
  if (g.endsAt && now > g.endsAt) return false;
  if (g.audience === 'owners') return user.role === 'owner' || isAdmin(user);
  if (g.audience.startsWith('role:'))
    return user.role === g.audience.slice(5) || isAdmin(user);
  return true;
};
const AI_INFO_KEYS = ['stock','rates','todayReport','prediction','money','search'];
function normalizeAi(raw) {
  const a = (raw && typeof raw === 'object') ? raw : {};
  const oi = (a.ownerInfo && typeof a.ownerInfo === 'object') ? a.ownerInfo : {};
  return {
    provider: ['local','muse','chatgpt','gemini'].includes(a.provider) ? a.provider : 'local',
    model: cleanStr(a.model, 60),
    keySet: !!db.prepare("SELECT v FROM meta WHERE k='ai_api_key'").get()?.v,
    // AI data-entry control: ON unless explicitly revoked.
    dataEntryControl: a.dataEntryControl !== false,
    // Locked by super-admin: admin cannot revoke/take back control.
    controlLocked: a.controlLocked === true,
    // Hidden by super-admin: AI invisible/unusable for everyone else.
    hidden: a.hidden === true,
    voiceReply: a.voiceReply !== false,
    ownerInfo: Object.fromEntries(AI_INFO_KEYS.map(k =>
      [k, oi[k] !== undefined ? !!oi[k] : k !== 'money'])),
    blockedUsers: [...new Set((Array.isArray(a.blockedUsers)
      ? a.blockedUsers : []).map(x => cleanStr(x, 60)).filter(Boolean))]
      .filter(u => !isSuperName(u)).slice(0, 100),
  };
}
// May this user use AI at all / get this kind of info from AI?
const aiVisibleTo = user => !getSettings().ai.hidden || !!user.isSuper;
const aiBlocked = user => !user.isSuper &&
  getSettings().ai.blockedUsers.includes(user.username);
function aiInfoAllowed(user, kind) {
  if (!aiVisibleTo(user) || aiBlocked(user)) return false;
  if (isAdmin(user)) return true; // admin + super: all info
  if (user.role === 'owner') return getSettings().ai.ownerInfo[kind] !== false;
  return true; // others still gated by module permissions in aiAsk
}
function getSettings() {
  const row = db.prepare("SELECT v FROM meta WHERE k='settings_v4'").get();
  let parsed = {};
  try { parsed = row ? JSON.parse(row.v) : {}; } catch { parsed = {}; }
  const no = parsed.notifyOwners || {};
  return {
    notifyOwners: { enabled: no.enabled !== false,
      modules: no.modules || {}, owners: no.owners || {} },
    messageRecipients: parsed.messageRecipients || {},
    // Packing write access for the storekeeper: OFF until admin grants it.
    packingStorekeeperAccess: parsed.packingStorekeeperAccess === true,
    // Udhaar register owner visibility: OFF until admin allows (Shan).
    udhaarOwnerVisible: parsed.udhaarOwnerVisible === true,
    // Staff leave applications: admin always notified; company
    // owners only if admin allows it (Shan 2026-12-16). Default OFF.
    leaveOwnerNotify: parsed.leaveOwnerNotify === true,
    // Owner-dashboard forward weight: company | party | afterCut.
    selectedWeight: ['company','party','afterCut'].includes(parsed.selectedWeight)
      ? parsed.selectedWeight : 'company',
    // In-app configurability (Shan: no APK regeneration again and
    // again): dashboard boxes + editable lists, saved server-side.
    config: normalizeConfig(parsed.config),
    // Per-user / per-role dashboards (Shan 2026-12-16): admin designs
    // each person's dashboard — which boxes, in which order, and which
    // own-info sections (profile/hazri/salary/advance/baqaya/messages)
    // he may see. Saved server-side; no new APK to change.
    dashboards: normalizeDashboards(parsed.dashboards,
      normalizeConfig(parsed.config)),
    // Admin chooses which points accountant sees (Shan 2026-12-16).
    accountantVisibility: Object.fromEntries(ACCT_VIS_KEYS.map(k =>
      [k, acctAccessOf(parsed, k) !== 'none'])),
    accountantAccess: Object.fromEntries(ACCT_VIS_KEYS.map(k =>
      [k, acctAccessOf(parsed, k)])),
    // In-app update (Shan): admin sets latest version + APK link on
    // the server; every phone checks here and installs OVER the old
    // app (same signing key + higher versionCode), data stays.
    appUpdate: normalizeAppUpdate(parsed.appUpdate),
    greeting: normalizeGreeting(parsed.greeting),
    // AI section (Shan): provider local|muse|chatgpt; API key itself is
    // stored separately on the server and NEVER returned to any client.
    // fix54 AI control: data-entry control is ON by default (admin gave
    // it); admin may revoke it, super-admin may revoke it AND lock it so
    // the admin cannot take it back, and super-admin may hide AI from
    // everyone else. Admin decides which info owners may get from AI;
    // admin/super may block specific users from AI info entirely.
    ai: normalizeAi(parsed.ai),
    // fix58: accounts person edits only when admin approved it.
    accountsCanEdit: parsed.accountsCanEdit === true,
    labNotifyUsernames: Array.isArray(parsed.labNotifyUsernames)
      ? parsed.labNotifyUsernames.map(String).slice(0, 50) : [],
  };
}
// ---- app config: dashboard boxes + editable lists (admin/ZZ) ----
// dashboard: { hidden:[boxId], order:[boxId], renamed:{id:{ur,en}},
//   custom:[{id,labelUr,labelEn,icon,kind:'khata'|'module',target,
//            perm,withContractor}] }
// lists: { paddyWork:[{name,rate}], riceGrades:[{name,rate}],
//   packSizes:[kg], brands:[name], bardanaTypes:[name] }
// fix58 (Shan evening): cameras + outside packing/crushing boxes removed;
// packing lives inside rice. Accounts is the single records option.
// fix61 (Shan evening): khata boxes ONLY — paddy, rice, kachra, misc,
// kitchen, labour, accounts, guard (attendance inside), gallery,
// contacts, factory-goods stock, qabli wapsi, bardana arrival, petrol,
// lab report, daily report, calculator. No cameras, no outside
// packing, no extra boxes.
const BUILTIN_BOXES = ['paddy','rice','kachra','misc','kitchen',
  'labourKhata','accountant','guard','gallery','contacts','store',
  'qabliWapsi','bardanaArrival','petrol','lab','dailyReport',
  'calculator'];
const BOX_ICONS = ['box','khata','labour','truck','stock','money','people',
  'kitchen','gate','report','chat','calculator','bag','factory','star'];
const cleanStr = (v, max=80) => String(v ?? '').trim().slice(0, max);
const cleanRateList = (list, fallback) => {
  if (!Array.isArray(list)) return fallback.map(x => ({...x}));
  const out = [];
  for (const x of list.slice(0, 60)) {
    const name = cleanStr(x && x.name);
    const rate = Number(x && x.rate) || 0;
    if (name && rate >= 0 && !out.some(y => y.name === name))
      out.push({ name, rate });
  }
  return out.length ? out : fallback.map(x => ({...x}));
};
const cleanNameList = (list, fallback) => {
  if (!Array.isArray(list)) return [...fallback];
  const out = [...new Set(list.map(x => cleanStr(x)).filter(Boolean))].slice(0, 60);
  return out.length ? out : [...fallback];
};
function normalizeConfig(raw) {
  const c = (raw && typeof raw === 'object') ? raw : {};
  const d = (c.dashboard && typeof c.dashboard === 'object') ? c.dashboard : {};
  const lists = (c.lists && typeof c.lists === 'object') ? c.lists : {};
  const custom = [];
  for (const b of (Array.isArray(d.custom) ? d.custom : []).slice(0, 40)) {
    const id = cleanStr(b && b.id, 48).toLowerCase()
      .replace(/[^a-z0-9_]/g, '_');
    const labelUr = cleanStr(b && (b.labelUr || b.name));
    if (!id || !labelUr || BUILTIN_BOXES.includes(id) ||
        custom.some(x => x.id === id)) continue;
    const kind = b.kind === 'module' ? 'module' : 'khata';
    custom.push({ id, labelUr, labelEn: cleanStr(b.labelEn),
      icon: BOX_ICONS.includes(b.icon) ? b.icon : 'box', kind,
      target: kind === 'module'
        ? (MODULES.includes(b.target) ? b.target : 'dashboard') : id,
      perm: MODULES.includes(b.perm) && b.perm !== 'admin'
        ? b.perm : 'misc',
      withContractor: b.withContractor !== false });
  }
  const known = [...BUILTIN_BOXES, ...custom.map(x => x.id)];
  const hidden = [...new Set((Array.isArray(d.hidden) ? d.hidden : [])
    .map(x => cleanStr(x, 48)).filter(x => known.includes(x)))];
  const order = [...new Set((Array.isArray(d.order) ? d.order : [])
    .map(x => cleanStr(x, 48)).filter(x => known.includes(x)))];
  const renamed = {};
  if (d.renamed && typeof d.renamed === 'object')
    for (const [id, v] of Object.entries(d.renamed))
      if (known.includes(id) && v && typeof v === 'object') {
        const ur = cleanStr(v.ur), en = cleanStr(v.en);
        if (ur || en) renamed[id] = { ur, en };
      }
  const packSizes = [...new Set((Array.isArray(lists.packSizes)
    ? lists.packSizes : RICE_PACK_SIZES).map(Number)
    .filter(x => x > 0 && x <= 1000))].slice(0, 20);
  return {
    dashboard: { hidden, order, renamed, custom },
    lists: {
      paddyWork: cleanRateList(lists.paddyWork, PADDY_WORK_TYPES),
      riceGrades: cleanRateList(lists.riceGrades, RICE_GRADES),
      packSizes: packSizes.length ? packSizes : [...RICE_PACK_SIZES],
      brands: cleanNameList(lists.brands, ['Lazzat', 'Mezan']),
      bardanaTypes: cleanNameList(lists.bardanaTypes,
        ['plastic', 'jute', 'pp', 'cloth']),
      // Admin-added account categories (e.g. کچرہ) + extra field names
      // he can add himself without a new APK (Shan 2026-12-16).
      accountCategories: cleanNameList(lists.accountCategories,
        ['خرید','فروخت','مزدوری','کچن','متفرق','پیٹرول','کچرہ','دیگر']),
      customFields: cleanNameList(lists.customFields, []),
      // Nikasi item types besides rice (Shan 2026-12-16): admin/
      // accountant adds more himself, no new APK.
      nikasiTypes: cleanNameList(lists.nikasiTypes,
        ['چاول','پھک','پالش','ٹوٹ','بھوسی','چوکر','دیگر']),
      // fix61: unloading places (shed-ke-neeche / hodi / addable) and
      // reusable lab percentage items, admin adds without a new APK.
      unloadingPlaces: cleanNameList(lists.unloadingPlaces,
        ['شیڈ کے نیچے','ہودی پر']),
      labItems: cleanNameList(lists.labItems,
        ['نمی','چھلکا','داغی دھان','چاول','کمزور دانے','چوبا','سبز دانے','کٹ','ٹوٹ','پالش','پھک']),
      lowStockBags: Number.isFinite(Number(lists.lowStockBags)) &&
        Number(lists.lowStockBags) >= 0 ? Number(lists.lowStockBags) : 100,
    },
  };
}
const appConfig = () => getSettings().config;
// ---- per-user / per-role dashboards ----
// layout = { boxes:[boxId in order] | null (null = global boxes),
//   self:{ profile, attendance, leaves, salary, advance, baqaya,
//          messages } booleans }
const SELF_KEYS = ['profile','attendance','leaves','salary','advance',
  'baqaya','messages'];
function normalizeLayout(raw, known) {
  if (!raw || typeof raw !== 'object') return null;
  const boxes = Array.isArray(raw.boxes)
    ? [...new Set(raw.boxes.map(x => cleanStr(x, 48))
        .filter(x => known.includes(x)))] : null;
  const self = {};
  if (raw.self && typeof raw.self === 'object')
    for (const k of SELF_KEYS)
      if (typeof raw.self[k] === 'boolean') self[k] = raw.self[k];
  return { boxes, self };
}
function normalizeDashboards(raw, config) {
  const known = [...BUILTIN_BOXES,
    ...((config && config.dashboard.custom) || []).map(x => x.id)];
  const out = { roles: {}, users: {} };
  const d = (raw && typeof raw === 'object') ? raw : {};
  for (const scope of ['roles','users']) {
    const src = (d[scope] && typeof d[scope] === 'object') ? d[scope] : {};
    for (const [k, v] of Object.entries(src).slice(0, 300)) {
      const key = cleanStr(k, 64);
      const layout = normalizeLayout(v, known);
      if (key && layout && !isSuperName(key)) out[scope][key] = layout;
    }
  }
  return out;
}
// Role dashboard defaults: what each kind of person sees first.
// admin/owner = null (the global admin-arranged boxes).
const ROLE_DASH_BOXES = {
  admin: null, owner: null,
  accounts: ['accountant','paddy','rice','kachra','misc','kitchen',
    'labourKhata','qabliWapsi','bardanaArrival','petrol','lab',
    'dailyReport','calculator'],
  storekeeper: ['paddy','rice','store','qabliWapsi','misc','kitchen',
    'kachra','petrol','bardanaArrival','lab','dailyReport','calculator'],
  lab: ['lab','paddy','rice','dailyReport','calculator'],
  guard: ['guard','calculator'],
  gatekeeper: ['paddy','rice','guard','calculator'],
  contractor: ['labourKhata','calculator'],
  worker: ['calculator'],
  staff: ['calculator'],
  labour: ['labourKhata','calculator'],
  bori: ['labourKhata','calculator'],
  electrician: ['qabliWapsi','store','misc','calculator'],
  kitchen: ['kitchen','misc','calculator'],
  labour_supervisor: ['guard','labourKhata','calculator'],
};
// Own-info defaults per role; admin toggles each one per person/role.
const SELF_MONEY_ROLES = ['worker','staff','labour','bori','guard',
  'gatekeeper','electrician','kitchen','labour_supervisor','contractor'];
const selfDefaults = role => Object.fromEntries(SELF_KEYS.map(k => [k,
  ['salary','advance','baqaya'].includes(k)
    ? SELF_MONEY_ROLES.includes(role) : true]));
function resolveLayout(user) {
  const d = getSettings().dashboards;
  const roleLayout = d.roles[user.role] || null;
  const userLayout = user.isSuper ? null : (d.users[user.username] || null);
  const boxes = userLayout && userLayout.boxes ? userLayout.boxes
    : roleLayout && roleLayout.boxes ? roleLayout.boxes
    : (user.role in ROLE_DASH_BOXES ? ROLE_DASH_BOXES[user.role]
       : ['messages','calculator']);
  return { boxes,
    // A per-user layout is the admin's design for THIS person: it
    // replaces the role layout's self toggles, not merges under them.
    self: { ...selfDefaults(user.role),
      ...(userLayout ? userLayout.self
        : roleLayout ? roleLayout.self : {}) },
    source: userLayout ? 'user' : roleLayout ? 'role' : 'default' };
}
const customBox = id => appConfig().dashboard.custom
  .find(b => b.id === khataType(id) && b.kind === 'khata') || null;
const isCustomKhata = type => !!customBox(type);
const khataKnown = type => !!KHATA_PERM[type] || isCustomKhata(type);
const khataGoodsOnly = type => type === 'misc' || type === 'kitchen' ||
  type === 'kachra' || type === 'petrol' ||
  type === 'bardanaArrival' || type === 'bardanaNikasi' ||
  (isCustomKhata(type) && !customBox(type).withContractor);
const khataLabelOf = type => KHATA_LABEL[type] ||
  (customBox(type) ? customBox(type).labelUr : type);
function saveSettings(next) {
  next = maskSuper(next);
  db.prepare('INSERT INTO meta(k,v) VALUES(?,?) ON CONFLICT(k) DO UPDATE SET v=excluded.v')
    .run('settings_v4', JSON.stringify(next));
  return next;
}
// Who `user` may send a message (text/image/voice) to. Admin: everyone.
// Others: main admin(s) always, plus whoever the admin ticked for them.
function allowedRecipients(user) {
  const all = visibleUsers(db.prepare('SELECT * FROM users WHERE active=1 ORDER BY id').all())
    .filter(u => u.id !== user.id);
  if (isAdmin(user)) return all;
  const ticked = getSettings().messageRecipients[user.username] || [];
  return all.filter(u => u.role === 'admin' || ticked.includes(u.username));
}
// Notify company owners about a change, under full admin control: global
// switch, per-module switch, per-owner switch, and a per-change choice
// (perChange === false suppresses this one). Only owners who may VIEW the
// module are notified; the person who made the change is not.
function notifyOwnersOfChange(actor, module, action, label, perChange) {
  if (perChange === false || actor.isSuper) return 0; // ZZ: no notifications
  const cfg = getSettings().notifyOwners;
  if (!cfg.enabled || cfg.modules[module] === false) return 0;
  let sent = 0;
  for (const u of visibleUsers(db.prepare("SELECT * FROM users WHERE role='owner' AND active=1").all())) {
    if (u.id === actor.id || cfg.owners[u.username] === false) continue;
    if (!can(u, module)) continue;
    notify(u.username, 'اپ ڈیٹ', label || `${actor.name} — ${module} ${action}`);
    sent++;
  }
  return sent;
}
const perChangeOf = (body, url) => {
  if (body && body.notifyOwners !== undefined) return body.notifyOwners !== false;
  const q = url && url.searchParams.get('notifyOwners');
  return q === null ? undefined : q !== 'false';
};
const items = mod => db.prepare('SELECT * FROM items WHERE module=? ORDER BY id').all(mod)
  .map(r => maskSuper({ id: r.id, ...JSON.parse(r.data) }));
const itemById = (mod, id) => items(mod).find(r => r.id === Number(id)) || null;
// Bank accounts master (Shan 2026-12-16): accountdefs kind=bank carry
// bankName + accountTitle + accountNumber; every money entry snapshots
// them so payment record / party statement / print show the receiving
// or sending bank account number even if the master later changes.
function bankInfoOf(accountName) {
  const d = items('accountdefs').find(x => x.name === accountName);
  if (!d || d.kind !== 'bank') return {};
  return { bankName: d.bankName || '', accountTitle: d.accountTitle || '',
    bankAccountNumber: d.accountNumber || '' };
}
function addItem(mod, data) {
  if (mod === 'accounts' && data && data.account && !data.bankAccountNumber)
    data = { ...bankInfoOf(data.account), ...data };
  data = maskSuper(data);
  const r = db.prepare('INSERT INTO items(module,data,created,updated) VALUES(?,?,?,?)')
    .run(mod, JSON.stringify(data), nowISO(), nowISO());
  return { id: Number(r.lastInsertRowid), ...data };
}
function updateItem(mod, id, data) {
  data = maskSuper(data);
  db.prepare('UPDATE items SET data=?,updated=? WHERE module=? AND id=?')
    .run(JSON.stringify(data), nowISO(), mod, Number(id));
  return { id: Number(id), ...data };
}
const roleRow = key => db.prepare('SELECT * FROM roles WHERE key=?').get(key);
const pubRole = r => ({ id: r.id, key: r.key, nameUr: r.name_ur, nameEn: r.name_en,
  permissions: parsePerms(JSON.parse(r.permissions)), custom: !!r.custom });
const rolePerms = key => { const r = roleRow(key);
  return r ? parsePerms(JSON.parse(r.permissions)) : {}; };

// ---------- Phase 3: gate passes, varieties, maund ----------
// 40 kg = 1 maund (من). Every gate entry gets the next Gate Number of its
// date automatically (1, 2, 3, ... through the day; next day starts at 1)
// plus a permanent unique passId. Saved gate entries and the stock lots
// created from them are LOCKED: the creator cannot edit/delete them later.
// Only the main admin, or a user the admin explicitly granted gate:edit /
// gate:delete ticks, may change them; every such edit is audit-logged with
// before/after.
const KG_PER_MAUND = 40;
const round3 = x => Math.round((+x || 0) * 1000) / 1000;
const maundOf = kg => round3((+kg || 0) / KG_PER_MAUND);
const SEED_VARIETIES = [
  // Shan gate varieties first: 1509, Super, C9, IRRI-9, 1847 + add more.
  { name: '1509', nameEn: '1509', category: 'paddy' },
  { name: 'سپر', nameEn: 'Super', category: 'paddy' },
  { name: 'C9', nameEn: 'C9', category: 'paddy' },
  { name: 'IRRI-9', nameEn: 'IRRI-9', category: 'paddy' },
  { name: '1847', nameEn: '1847', category: 'paddy' },
  // Older seeds kept for existing data; gate chips hide these.
  { name: 'سپر باسمتی', nameEn: 'Super Basmati', category: 'paddy' },
  { name: 'کائنات', nameEn: 'Kainat', category: 'paddy' },
  { name: '1121', nameEn: '1121', category: 'paddy' },
  { name: 'IRRI-6', nameEn: 'IRRI-6', category: 'paddy' },
  { name: 'سیلہ', nameEn: 'Sela', category: 'rice', riceType: 'sela' },
  { name: 'اسٹیم', nameEn: 'Steam', category: 'rice', riceType: 'steam' },
];
function ensureVarieties() {
  const have = items('varieties');
  for (const v of SEED_VARIETIES)
    if (!have.some(x => x.category === v.category &&
        (x.name === v.name || (v.nameEn && x.nameEn === v.nameEn))))
      addItem('varieties', { grade: '', parent: '', riceType: '', ...v, active: true });
}

// ---------- rates ticker (آج کے ریٹ، چلتی پٹی) ----------
// Today's paddy/rice rates (rupees per maund) shown as a scrolling strip
// to owners/everyone logged in. Stored as items module 'rates' (not in the
// generic CRUD list); admin updates via PUT /api/rates, so rates change
// with NO app rebuild. Seed rates given by Shan on 2026-12-15.
const SEED_RATES = [
  { name: 'کائنات', nameEn: 'Kainat', rate: 4500, kind: 'paddy' },
  { name: 'سپر', nameEn: 'Super', rate: 5000, kind: 'paddy' },
  { name: 'IRRI-9', nameEn: 'IRRI-9', rate: 3400, kind: 'paddy' },
  { name: 'IRRI-6', nameEn: 'IRRI-6', rate: 2300, kind: 'paddy' },
];
function ensureRates() {
  if (db.prepare("SELECT v FROM meta WHERE k='rates_seeded'").get()) return;
  if (!items('rates').length)
    SEED_RATES.forEach((r, i) =>
      addItem('rates', { ...r, date: todayStr(0), sort: i }));
  db.prepare("INSERT INTO meta(k,v) VALUES('rates_seeded','1')").run();
}
const pubRates = () => items('rates')
  .sort((a, b) => (a.sort ?? 0) - (b.sort ?? 0) || a.id - b.id)
  .map(r => ({ id: r.id, name: r.name, nameEn: r.nameEn || '',
    rate: +r.rate || 0, date: r.date || null,
    kind: ['none','paddy','rice','wheat','corn','seed','bag','truck','warehouse','money','chartUp','chartDown','star','leaf','water','sun'].includes(r.kind) ? r.kind : 'paddy' }));
function validateRates(body) {
  const list = Array.isArray(body) ? body : body && body.rates;
  if (!Array.isArray(list)) return 'rates array required';
  if (list.length > 30) return 'too many rates (max 30)';
  const date = body && !Array.isArray(body) && body.date ? body.date : todayStr(0);
  if (!DATE_RE.test(date)) return 'date must be YYYY-MM-DD';
  const seen = new Set(), out = [];
  for (const [i, r] of list.entries()) {
    const name = String((r && r.name) || '').trim();
    const rate = Number(r && r.rate);
    if (!name) return 'rate name required';
    if (name.length > 60) return 'rate name too long';
    if (!Number.isFinite(rate) || rate < 0) return 'rate must be >= 0';
    const key = name.toLowerCase();
    if (seen.has(key)) return 'duplicate rate name: ' + name;
    seen.add(key);
    const kind = r && r.kind != null ? String(r.kind) : 'paddy';
    if (!['none','paddy','rice','wheat','corn','seed','bag','truck','warehouse','money','chartUp','chartDown','star','leaf','water','sun'].includes(kind))
      return 'invalid rate kind';
    out.push({ name, nameEn: String((r && r.nameEn) || '').trim(),
      rate, kind, date: r && DATE_RE.test(r.date || '') ? r.date : date, sort: i });
  }
  return out;
}
function findVariety(name) {
  const n = String(name || '').trim().toLowerCase();
  if (!n) return null;
  return items('varieties').find(v =>
    String(v.name).trim().toLowerCase() === n ||
    String(v.nameEn || '').trim().toLowerCase() === n) || null;
}
function ensureVariety(name, category) {
  const found = findVariety(name);
  if (found) return found;
  return addItem('varieties', { name: String(name).trim(), nameEn: '',
    category: STOCK_CATS.includes(category) ? category : 'paddy', active: true });
}
// Next gate number for a date (preview; the number is only consumed on save,
// and the per-date counter in meta means a deleted number is never reused).
function nextGateNo(date) {
  const row = db.prepare('SELECT v FROM meta WHERE k=?').get('gate_seq_' + date);
  const counter = row ? Number(row.v) || 0 : 0;
  const maxExisting = items('gate').filter(g => g.date === date)
    .reduce((m, g) => Math.max(m, +g.gateNo || 0), 0);
  return Math.max(counter, maxExisting) + 1;
}
function claimGateNo(date) {
  const n = nextGateNo(date);
  db.prepare('INSERT INTO meta(k,v) VALUES(?,?) ON CONFLICT(k) DO UPDATE SET v=excluded.v')
    .run('gate_seq_' + date, String(n));
  return n;
}
// Optional party code/number: stored if an API client sends it, but the
// gate form deliberately shows party NAME only (Shan, 2026-12-15).
const partyNumberOf = b => {
  const v = b && (b.partyNumber ?? b.partyCode ?? b.partyNo);
  return v === undefined || v === null ? '' : String(v).trim().slice(0, 40);
};
const passIdOf = (date, gateNo) =>
  'GP-' + String(date).replaceAll('-', '') + '-' + String(gateNo).padStart(4, '0');
// Normalise vehicle rows: [{vehicle, bags, bagSizeKg, kg}]. A vehicle's kg
// may be entered directly (weighbridge) or computed bags x bag size.
// Also accepts the CSV form "ABC-1:100;ABC-2:50" (vehicle:bags).
function normalizeVehicles(body) {
  const num = v => v === undefined || v === '' || v === null ? 0 : Number(v);
  let raw = body.vehicles;
  if (typeof raw === 'string' && raw.trim())
    raw = raw.split(';').map(s => { const [vehicle, bags] = s.split(':');
      return { vehicle: (vehicle || '').trim(), bags: num(bags) }; });
  const vehicles = [];
  if (Array.isArray(raw)) {
    for (const v of raw) {
      if (!v || typeof v !== 'object') continue;
      const bags = num(v.bags ?? v.qty);
      const size = v.bagSizeKg === undefined || v.bagSizeKg === '' || v.bagSizeKg === null
        ? null : num(v.bagSizeKg);
      if (size !== null && !(size > 0)) return 'vehicle bagSizeKg must be > 0';
      if (!(bags >= 0)) return 'vehicle bags must be >= 0';
      let kg = v.kg ?? v.totalKg;
      kg = kg === undefined || kg === '' || kg === null
        ? (size ? bags * size : null) : num(kg);
      if (kg !== null && !(kg >= 0)) return 'vehicle kg must be >= 0';
      if (!String(v.vehicle || '').trim() && !bags && !kg) continue;
      vehicles.push({ vehicle: String(v.vehicle || '').trim(), bags,
        bagSizeKg: size, kg: kg === null ? null : round3(kg) });
    }
  }
  const topSize = body.bagSizeKg === undefined || body.bagSizeKg === '' || body.bagSizeKg === null
    ? null : num(body.bagSizeKg);
  if (topSize !== null && !(topSize > 0)) return 'bagSizeKg must be > 0';
  let bags = vehicles.length ? vehicles.reduce((s, v) => s + v.bags, 0)
    : num(body.bags ?? body.qty);
  if (!(bags >= 0)) return 'bags must be >= 0';
  let totalKg;
  if (vehicles.some(v => v.kg !== null))
    totalKg = vehicles.reduce((s, v) => s + (v.kg || 0), 0);
  else if (body.totalKg !== undefined && body.totalKg !== '' && body.totalKg !== null)
    totalKg = num(body.totalKg);
  else if (topSize) totalKg = bags * topSize;
  else totalKg = 0;
  if (!(totalKg >= 0)) return 'totalKg must be >= 0';
  const sizes = [...new Set(vehicles.map(v => v.bagSizeKg).filter(Boolean))];
  return { vehicles, bags, totalKg: round3(totalKg),
    bagSizeKg: topSize ?? (sizes.length === 1 ? sizes[0] : null),
    maund: maundOf(totalKg) };
}
const sanitizeAudit = d => Object.fromEntries(Object.entries(d || {})
  .map(([k, v]) => [k, ['photo','image','voice','audio'].includes(k) && v
    ? `[${k} ${String(v).length} chars]`
    : ['sheets','paragraphs'].includes(k) && v
      ? `[${k} ${Array.isArray(v) ? v.length : 0}]` : v]));
// Create a gate pass (+ linked stock lot for variety arrivals) with the
// next automatic gate number. `v` is validateItem('gate', ...) output.
function ensureContractorName(name) {
  const n = String(name || '').trim();
  if (!n) return null;
  const found = items('contractors').find(c =>
    String(c.name).trim().toLowerCase() === n.toLowerCase());
  return found || addItem('contractors',
    { name: n, phone: '', username: '', level: 'main', parentId: null, rates: {} });
}
function createGatePass(user, v, opts = {}) {
  const gateNo = claimGateNo(v.date);
  if (v.contractor) {
    const c = ensureContractorName(v.contractor);
    if (c && !v.contractorId) v = { ...v, contractorId: c.id };
  }
  let variety = null;
  if (v.variety) variety = ensureVariety(v.variety, v.category);
  // Accountant OK flow (Shan 2026-12-16): storekeeper/gatekeeper adds
  // nikasi/arrival -> pending in accountant record; accountant checks,
  // okays and puts rate. Admin/accountant entry with rate = ok at once.
  const acctOk = isAdmin(user) || can(user, 'accounts', 'add');
  const pass = addItem('gate', { ...v, gateNo, passId: passIdOf(v.date, gateNo),
    accountantStatus: acctOk && (+v.ratePerMaund > 0 || +v.amount > 0)
      ? 'ok' : 'pending',
    accountantOkBy: acctOk && (+v.ratePerMaund > 0 || +v.amount > 0)
      ? user.username : '',
    variety: variety ? variety.name : v.variety,
    varietyId: variety ? variety.id : null,
    locked: true, createdBy: user.username, createdByName: user.name,
    createdAt: nowISO(), stockLotId: null });
  // Initial paid/received amount at gate: cash/bank account entry auto,
  // bank balance deducts (purchase) / adds (sale) by itself.
  if (v.paidAmount > 0 && v.party) addItem('accounts', {
    date: v.date, account: v.paymentAccount || 'نقد',
    type: v.direction === 'in' ? 'out' : 'in',
    category: v.direction === 'in' ? 'خرید ادائیگی' : 'فروخت وصولی',
    amount: v.paidAmount, person: v.party,
    note: 'گیٹ نمبر ' + gateNo, gatePassId: pass.id, gateNo,
    gatePayment: true });
  let stockLot = null;
  if (variety && v.direction === 'in') {
    stockLot = addItem('stock', { category: v.category || variety.category || 'paddy',
      name: variety.name, variety: variety.name, varietyId: variety.id,
      party: v.party, partyNumber: v.partyNumber || '', date: v.date, gateNo, gatePassId: pass.id,
      vehicles: v.vehicles, qty: v.bags, bags: v.bags, unit: 'بوری',
      bagSizeKg: v.bagSizeKg, totalKg: v.totalKg, maund: v.maund,
      warehouse: v.warehouse || '', location: normLocation(v.location),
      goodsDate: v.goodsDate || v.date, entryDate: v.entryDate || v.date,
      contractor: v.contractor || '', contractorId: v.contractorId || null,
      unloadingPlace: v.unloadingPlace || '',
      finalWeightKg: v.finalWeightKg ?? null,
      finalWeightMaund: v.finalWeightMaund ?? null,
      chhataNumber: normLocation(v.location)==='shed' ? normChhata(v.chhataNumber) : null,
      kantaParchiNo: v.kantaParchiNo || '', kantaWeight: v.kantaWeight ?? null,
      partyWeightKg: v.partyWeightKg ?? null, companyWeightKg: v.companyWeightKg ?? null,
      cutPerKg: v.cutPerKg ?? null, cutKgPerUnit: v.cutKgPerUnit ?? null,
      cutTotalKg: v.cutTotalKg ?? null, netWeightKg: v.netWeightKg ?? null,
      forwardWeight: v.forwardWeight || 'company',
      forwardWeightKg: v.forwardWeightKg ?? null, sample: v.sample || null,
      supervisor: v.supervisor || '', labourWork: v.labourWork || '',
      cutReason: v.cutReason || '', selectedWeight: v.selectedWeight || 'company',
      packs65: v.packs65 ?? null, bags40: v.bags40 ?? null,
      locked: true,
      createdBy: user.username, createdByName: user.name, createdAt: nowISO() });
    const { id, ...passData } = pass;
    passData.stockLotId = stockLot.id;
    updateItem('gate', id, passData);
    pass.stockLotId = stockLot.id;
  }
  if (variety && v.direction === 'out' && v.bags > 0)
    addStockMove(user, { date: v.date, variety: variety.name,
      category: v.category, kind: 'out', bags: v.bags,
      fromLocation: v.location ? normLocation(v.location) : null,
      fromChhataNumber: normChhata(v.chhataNumber),
      bagSizeKg: v.bagSizeKg, source: 'gate', gatePassId: pass.id });
  if (!isAdmin(user))
    notifyAdmins('گیٹ نمبر ' + gateNo, `${v.party || v.goods} — ${v.goods}`);
  if (pass.accountantStatus === 'pending')
    for (const u of visibleUsers(db.prepare('SELECT * FROM users WHERE active=1').all()))
      if (!user.isSuper && u.id !== user.id && can(u, 'accounts'))
        notify(u.username, 'اکاؤنٹنٹ چیک باقی',
          `گیٹ نمبر ${gateNo}: ${v.party || v.goods} — ${v.direction === 'out' ? 'نکاسی' : 'آمد'} اوکے اور ریٹ باقی ہے`);
  if (stockLot) {
    // Non-owners keep the direct stock update; owners go through the
    // admin-controlled change-notification switches.
    for (const u of visibleUsers(db.prepare('SELECT * FROM users WHERE active=1').all()))
      if (!user.isSuper && u.id !== user.id && u.role !== 'owner' && can(u, 'stock'))
        notify(u.username, 'اسٹاک اپ ڈیٹ',
          `گیٹ نمبر ${gateNo}: ${stockLot.variety} — ${stockLot.maund} من`);
    notifyOwnersOfChange(user, 'stock', 'create',
      `گیٹ نمبر ${gateNo}: ${stockLot.variety} — ${stockLot.maund} من`, opts.notifyOwners);
  } else {
    notifyOwnersOfChange(user, 'gate', 'create',
      `گیٹ نمبر ${gateNo}: ${v.party || v.goods} — ${v.goods}`, opts.notifyOwners);
  }
  try { syncGateLabour(user, pass); syncGateSample(user, pass); } catch (e) { /* labour/sample sync must not lose gate */ }
  audit(user.username, 'gate_create', { module: 'gate', id: pass.id, gateNo,
    passId: pass.passId, party: v.party, variety: pass.variety, bags: v.bags,
    totalKg: v.totalKg, maund: v.maund, before: null,
    after: sanitizeAudit(pass) });
  return { item: maskSuper(pass), stockLot };
}

// fix81: gate labour auto -> contractor khata. Paddy aamad unloading/
// sukhai (and loading/shifting/packing): qty = finalWeightKg/65 bags.
// Rice nikasi loading: qty = bags loaded, contractor sees only loading.
// Linked by sourceGateId, resynced on edit, removed on delete.
function syncGateLabour(user, pass) {
  const old = items('khatagates').find(g => g.sourceGateId === pass.id);
  const work = String(pass.labourWork || '').trim() ||
    (pass.direction === 'out' && pass.category === 'rice' ? 'لوڈنگ'
     : pass.direction !== 'out' && (pass.category || 'paddy') === 'paddy'
       ? 'ان لوڈنگ' : '');
  const isPaddy = (pass.category || 'paddy') === 'paddy';
  const finalKg = pass.finalWeightKg ?? pass.totalKg ?? 0;
  const qty = isPaddy ? round3((+finalKg || 0) / 65) : (+pass.bags || 0);
  if (!work || !pass.contractor || !(qty > 0)) {
    if (old) db.prepare('DELETE FROM items WHERE id=?').run(old.id);
    return null;
  }
  const contractor = ensureContractorName(pass.contractor);
  if (!contractor) return null;
  const preset = appConfig().lists.paddyWork.find(x => x.name === work);
  const rate = preset ? (+preset.rate || 0) : 0;
  if (!isPaddy && Array.isArray(pass.riceItems) && pass.riceItems.length) {
    const contractor2 = ensureContractorName(pass.contractor);
    if (!contractor2) return null;
    const preset2 = appConfig().lists.paddyWork.find(x => x.name === work);
    const rate2 = preset2 ? (+preset2.rate || 0) : 0;
    const byPack = {};
    for (const it of pass.riceItems) {
      const k = String(it.sizeKg || pass.bagSizeKg || '');
      byPack[k] = byPack[k] || { bags: 0, names: [] };
      byPack[k].bags = round3(byPack[k].bags + (+it.bags || 0));
      byPack[k].names.push(`${it.variety} ${it.grade}`);
    }
    const items2 = Object.entries(byPack).map(([size, v]) => ({
      name: `چاول ${work} — ${size ? size + ' کلو پیکنگ' : 'پیکنگ'} (${v.names.join('، ')})`,
      qty: v.bags, unit: 'بوری', rate: rate2,
      amount: round3(v.bags * rate2), category: 'rice', work,
      packSizeKg: size ? Number(size) : null,
      variety: pass.variety || '', riceType: pass.riceType || '',
      gateNo: pass.gateNo, party: pass.party || '' }));
    const data2 = { type: 'labour', date: pass.date,
      contractorId: contractor2.id, contractor: contractor2.name,
      mobile: contractor2.phone || '', khataKey: 'id:' + contractor2.id,
      note: `گیٹ نمبر ${pass.gateNo} سے خودکار`,
      gateNo: old ? old.gateNo : claimKhataGateNo('labour', 'id:' + contractor2.id),
      items: items2, dateRows: [],
      total: round3(items2.reduce((a,i) => a + i.amount, 0)), image: null,
      sourceGateId: pass.id, sourceGateNo: pass.gateNo,
      createdBy: user.username, createdAt: old ? old.createdAt : nowISO() };
    if (old) { updateItem('khatagates', old.id, data2); return { id: old.id, ...data2 }; }
    return addItem('khatagates', data2);
  }
  const item = { name: `${isPaddy ? 'دھان' : 'چاول'} ${work}` +
      (pass.variety ? ` — ${pass.variety}` : '') +
      (pass.riceType ? ` (${pass.riceType})` : ''),
    qty, unit: isPaddy ? 'بیگ (65 کلو)' : 'بوری', rate,
    amount: round3(qty * rate), category: isPaddy ? 'paddy' : 'rice',
    work, variety: pass.variety || '', riceType: pass.riceType || '',
    gateNo: pass.gateNo, party: pass.party || '',
    finalWeightKg: finalKg || null, packs65: isPaddy ? qty : null };
  const data = { type: 'labour', date: pass.date,
    contractorId: contractor.id, contractor: contractor.name,
    mobile: contractor.phone || '', khataKey: 'id:' + contractor.id,
    note: `گیٹ نمبر ${pass.gateNo} سے خودکار`,
    gateNo: old ? old.gateNo : claimKhataGateNo('labour', 'id:' + contractor.id),
    items: [item], dateRows: [], total: item.amount, image: null,
    sourceGateId: pass.id, sourceGateNo: pass.gateNo,
    createdBy: user.username, createdAt: old ? old.createdAt : nowISO() };
  if (old) { updateItem('khatagates', old.id, data); return { id: old.id, ...data }; }
  return addItem('khatagates', data);
}
// fix81: gate sample -> lab khata (gate-wise) + trainer photos so AI
// learns the selected variety. Linked, resynced, no duplicates.
function syncGateSample(user, pass) {
  const smp = pass.sample || {};
  const has = smp.moisture != null || smp.chilka != null ||
    (smp.photos && smp.photos.length) || smp.image;
  const oldLab = items('lab').find(r => r.sourceGateId === pass.id);
  if (!has) {
    if (oldLab) db.prepare('DELETE FROM items WHERE id=?').run(oldLab.id);
    return null;
  }
  const finalKg = pass.finalWeightKg ?? pass.totalKg ?? 0;
  const data = { date: pass.date,
    sampleKind: pass.category === 'rice' ? 'rice' : 'paddy',
    reportKind: pass.direction === 'out' ? 'nikasi' : 'gate',
    gateNo: pass.gateNo, gateId: pass.id, sourceGateId: pass.id,
    party: pass.party || '', zamindar: pass.party || '',
    variety: pass.variety || '', riceType: pass.riceType || '',
    grade: pass.grade || '', vehicle: pass.vehicle || '',
    bags: pass.bags || 0, kg: finalKg || 0,
    packs65: finalKg ? round3(finalKg / 65) : null,
    moisture: smp.moisture ?? 0, cut: smp.cut ?? 0,
    chilka: smp.chilka ?? 0, dagiDhan: smp.dagiDhan ?? 0,
    chawal: smp.chawal ?? 0, kamzorDane: smp.kamzorDane ?? 0,
    choba: smp.choba ?? 0, sabzDane: smp.sabzDane ?? 0,
    percentages: smp.extra || {}, cutKg: pass.cutTotalKg ?? 0,
    sampleTime: '', sampler: pass.supervisor || '', labPerson: '',
    lotNo: '', location: '', locationNote: '', chhattaNo: '',
    lengthMm: 0, aroma: '', resultGrade: '',
    photos: smp.photos || [], photo: smp.image || null,
    note: smp.note || '' };
  const labRow = oldLab ? updateItem('lab', oldLab.id, data)
    : addItem('lab', data);
  // Trainer: one row per sample photo, variety already selected.
  db.prepare("DELETE FROM items WHERE module='trainer' AND json_extract(data,'$.sourceGateId')=?")
    .run(pass.id);
  for (const photo of (smp.photos || []).slice(0, 8))
    if (pass.variety) addItem('trainer', { date: pass.date,
      kind: pass.category === 'rice' ? 'rice' : 'paddy',
      variety: pass.variety, name: pass.variety,
      info: `گیٹ ${pass.gateNo} سیمپل — ${pass.variety}` +
        (smp.moisture != null ? `، نمی ${smp.moisture}` : ''),
      note: 'گیٹ سیمپل سے خودکار', photo, sourceGateId: pass.id });
  return labRow;
}
// Keep a gate pass and its stock lot in sync after an authorised edit.
function syncLotFromPass(pass) {
  if (!pass.stockLotId) return null;
  const lot = itemById('stock', pass.stockLotId);
  if (!lot) return null;
  const { id, ...data } = lot;
  Object.assign(data, { category: pass.category || data.category,
    name: pass.variety || data.name, variety: pass.variety,
    varietyId: pass.varietyId, party: pass.party,
    partyNumber: pass.partyNumber || '', date: pass.date,
    gateNo: pass.gateNo, gatePassId: pass.id, vehicles: pass.vehicles,
    qty: pass.bags, bags: pass.bags, bagSizeKg: pass.bagSizeKg,
    totalKg: pass.totalKg, maund: pass.maund,
    kantaParchiNo: pass.kantaParchiNo || '', kantaWeight: pass.kantaWeight ?? null,
    nikasiType: pass.nikasiType || '',
    partyWeightKg: pass.partyWeightKg ?? null,
    companyWeightKg: pass.companyWeightKg ?? null,
    cutPerKg: pass.cutPerKg ?? null, cutKgPerUnit: pass.cutKgPerUnit ?? null,
    cutTotalKg: pass.cutTotalKg ?? null, netWeightKg: pass.netWeightKg ?? null,
    forwardWeight: pass.forwardWeight || 'company',
    forwardWeightKg: pass.forwardWeightKg ?? null, sample: pass.sample || null,
    goodsDate: pass.goodsDate || pass.date, entryDate: pass.entryDate || pass.date,
    contractor: pass.contractor || '', contractorId: pass.contractorId || null,
    unloadingPlace: pass.unloadingPlace || '',
    finalWeightKg: pass.finalWeightKg ?? null,
    finalWeightMaund: pass.finalWeightMaund ?? null,
    location: normLocation(pass.location || data.location),
    chhataNumber: normLocation(pass.location || data.location)==='shed'
      ? normChhata(pass.chhataNumber ?? data.chhataNumber) : null });
  return updateItem('stock', id, data);
}
function syncPassFromLot(lot) {
  if (!lot.gatePassId) return null;
  const pass = itemById('gate', lot.gatePassId);
  if (!pass) return null;
  const { id, ...data } = pass;
  Object.assign(data, { variety: lot.variety, varietyId: lot.varietyId,
    party: lot.party, partyNumber: lot.partyNumber || '',
    category: lot.category, vehicles: lot.vehicles || [],
    bags: lot.bags ?? lot.qty, qty: lot.bags ?? lot.qty,
    bagSizeKg: lot.bagSizeKg, totalKg: lot.totalKg, maund: lot.maund,
    location: normLocation(lot.location || pass.location),
    chhataNumber: normLocation(lot.location || pass.location)==='shed'
      ? normChhata(lot.chhataNumber ?? pass.chhataNumber) : null,
    vehicle: (lot.vehicles || []).map(v => v.vehicle).filter(Boolean).join(', ') });
  return updateItem('gate', id, data);
}

// Stock movements: crush (raw -> crushed on plant), out (loading/sale)
// and transfer between locations. Stock-in stays as gate/stock lots;
// crush/out subtract, transfer only moves bags between places, so
// remaining = in - crushed - out, per variety and per gate lot.
// Locations: hodi (ہودی پر) or shed (شیڈ کے نیچے) — only these two for
// new entries (UI defaults to hodi). 'main' is kept only as the legacy
// bucket for old data with no/other location. Under a shed, stock also
// carries a chhataNumber (چھٹہ نمبر, stack/heap number, e.g. 6).
const STOCK_LOCATIONS = ['main', 'hodi', 'shed'];
function normLocation(v) {
  const x = String(v || '').trim().toLowerCase();
  if (['hodi', 'ہودی'].includes(x)) return 'hodi';
  if (['godam','گودام','main'].includes(x)) return 'main';
  if (['shed', 'شیڈ', 'شیڈ کے نیچے'].includes(x)) return 'shed';
  if (x && x!=='main') return String(v).trim().slice(0,60); // far/custom place Shan adds
  return 'main';
}
// چھٹہ نمبر: keep as entered (number or short text), empty -> null.
function normChhata(v) {
  if (v === undefined || v === null) return null;
  const x = String(v).trim();
  if (!x) return null;
  const n = Number(x);
  return Number.isFinite(n) && String(n) === x ? n : x.slice(0, 20);
}
function stockMoves() { return items('stockmoves'); }
function stockLots() {
  return items('stock').filter(r => r.variety || r.gatePassId)
    .sort((a, b) => String(a.date || '').localeCompare(String(b.date || '')) || a.id - b.id);
}
function remainingBags(variety, excludeMoveId = null) {
  const inn = items('stock').filter(r => (r.variety || r.name) === variety)
    .reduce((a, r) => a + (+(r.bags ?? r.qty) || 0), 0);
  const used = stockMoves()
    .filter(m => m.variety === variety && m.id !== excludeMoveId && m.kind !== 'transfer')
    .reduce((a, m) => a + (+m.bags || 0), 0);
  return inn - used;
}
// Replay every movement over the gate/stock lots (oldest lot first) so
// each gate number knows where its bags are, how many crushed/went out
// and how many remain. A movement may name one lot (stockLotId) or a
// whole variety; variety movements are allocated FIFO across lots.
function lotStates() {
  const states = stockLots().map(lot => ({ lot,
    locations: { main: 0, hodi: 0, shed: 0 }, // custom places added dynamically
    // چھٹہ نمبر breakdown of the shed bags: { "6": bags, "": no number }
    chhatas: {},
    crushed: 0, out: 0 }));
  const addChhata = (st, no, bags) => {
    const k = no === null || no === undefined || no === '' ? '' : String(no);
    st.chhatas[k] = (st.chhatas[k] || 0) + bags;
    if (Math.abs(st.chhatas[k]) < 1e-9) delete st.chhatas[k];
  };
  for (const st of states) {
    const bags = +(st.lot.bags ?? st.lot.qty) || 0;
    const loc = normLocation(st.lot.location);
    st.locations[loc] = (st.locations[loc] || 0) + bags;
    if (loc === 'shed') addChhata(st, normChhata(st.lot.chhataNumber), bags);
  }
  const byId = new Map(states.map(st => [st.lot.id, st]));
  const moves = stockMoves().slice()
    .sort((a, b) => String(a.date || '').localeCompare(String(b.date || '')) || a.id - b.id);
  for (const m of moves) {
    let need = +m.bags || 0;
    if (!(need > 0)) continue;
    const from = m.fromLocation ? normLocation(m.fromLocation) : null;
    const to = m.kind === 'transfer' ? normLocation(m.toLocation) : null;
    const fromChhata = normChhata(m.fromChhataNumber ?? m.chhataNumber);
    const toChhata = normChhata(m.toChhataNumber ?? m.chhataNumber);
    // Only lots that already existed when the movement was recorded can be
    // consumed by it — a later arrival must never be eaten by an old
    // crushing/nikasi entry (ids are global and increase with creation).
    let targets = m.stockLotId && byId.has(m.stockLotId)
      ? [byId.get(m.stockLotId)]
      : states.filter(st => (st.lot.variety || st.lot.name) === m.variety && st.lot.id < m.id);
    for (const st of targets) {
      if (need <= 0) break;
      // Places to take from: the named place, else shed/hodi/main order
      // (stock nearest the plant is crushed first).
      const places = from ? [from]
        : m.kind === 'crush' ? ['hodi', 'shed', 'main', ...Object.keys(st.locations)]
        : ['shed', 'hodi', 'main', ...Object.keys(st.locations)];
      for (const place of places) {
        if (need <= 0) break;
        let avail = Math.max(0, st.locations[place] || 0);
        if (place === 'shed' && fromChhata !== null)
          avail = Math.min(avail, Math.max(0, st.chhatas[String(fromChhata)] || 0));
        const take = Math.min(need, avail);
        if (!(take > 0)) continue;
        st.locations[place] = (st.locations[place] || 0) - take;
        if (place === 'shed') {
          if (fromChhata !== null) addChhata(st, fromChhata, -take);
          else { // drain chhata buckets in number order
            let left = take;
            for (const k of Object.keys(st.chhatas).sort()) {
              if (left <= 0) break;
              const t = Math.min(left, Math.max(0, st.chhatas[k]));
              if (t > 0) { addChhata(st, k, -t); left -= t; }
            }
            if (left > 0) addChhata(st, null, -left);
          }
        }
        if (m.kind === 'transfer') {
          st.locations[to] = (st.locations[to] || 0) + take;
          if (to === 'shed') addChhata(st, toChhata, take);
        }
        else if (m.kind === 'crush') st.crushed += take;
        else st.out += take;
        need -= take;
      }
    }
    // Legacy/over movements with no lot balance left: keep the totals
    // honest on the first matching lot instead of dropping them.
    if (need > 0 && targets.length) {
      const st = targets[0];
      const place = from || 'main';
      st.locations[place] -= need;
      if (place === 'shed') addChhata(st, fromChhata, -need);
      if (m.kind === 'transfer') {
        st.locations[to] += need;
        if (to === 'shed') addChhata(st, toChhata, need);
      }
      else if (m.kind === 'crush') st.crushed += need;
      else st.out += need;
    }
  }
  for (const st of states) {
    st.remaining = Object.values(st.locations).reduce((a, v) => a + v, 0);
    st.total = +(st.lot.bags ?? st.lot.qty) || 0;
    st.status = st.remaining > 0
      ? STOCK_LOCATIONS.reduce((a, l) => st.locations[l] > st.locations[a] ? l : a, 'main')
      : (st.crushed > 0 && st.out > 0 ? 'crushed_out'
        : st.crushed > 0 ? 'crushed' : st.out > 0 ? 'out' : 'main');
    // Dominant chhata (largest shed bucket with a number), for display.
    const numbered = Object.entries(st.chhatas)
      .filter(([k, v]) => k !== '' && v > 0).sort((a, b) => b[1] - a[1]);
    st.chhataNumber = numbered.length ? normChhata(numbered[0][0])
      : normChhata(st.lot.chhataNumber);
  }
  return states;
}
function chhataBalances(variety = null) {
  const bal = {};
  for (const st of lotStates()) {
    if (variety && (st.lot.variety || st.lot.name) !== variety) continue;
    for (const [k, v] of Object.entries(st.chhatas))
      if (v) bal[k] = (bal[k] || 0) + v;
  }
  return bal;
}
function locationBalances(variety = null) {
  const bal = { main: 0, hodi: 0, shed: 0 };
  for (const st of lotStates()) {
    if (variety && (st.lot.variety || st.lot.name) !== variety) continue;
    for (const [l, v] of Object.entries(st.locations))
      bal[l] = (bal[l] || 0) + v;
  }
  return bal;
}
function addStockMove(user, { date, variety, category, kind, bags, bagSizeKg,
    source, workId, gatePassId, stockLotId, fromLocation, toLocation,
    fromChhataNumber, toChhataNumber, chhataNumber, note,
    contractor, contractorId, riceType, paddyKg, outputs, workType }) {
  const def = ensureVariety(variety, category);
  const totalKg = bagSizeKg ? bags * bagSizeKg : 0;
  const move = addItem('stockmoves', { date, variety: def.name, varietyId: def.id,
    category: category || def.category || 'paddy', kind, bags, qty: bags,
    bagSizeKg: bagSizeKg || null, totalKg, maund: maundOf(totalKg),
    source: source || 'manual', workId: workId || null,
    gatePassId: gatePassId || null, stockLotId: stockLotId || null,
    fromLocation: fromLocation ? normLocation(fromLocation) : null,
    toLocation: kind === 'transfer' ? normLocation(toLocation) : null,
    fromChhataNumber: normChhata(fromChhataNumber ?? chhataNumber),
    toChhataNumber: kind === 'transfer'
      ? normChhata(toChhataNumber ?? chhataNumber) : null,
    chhataNumber: normChhata(toChhataNumber ?? fromChhataNumber ?? chhataNumber),
    // fix61: crushing/shifting report names contractor + chhatta number
    contractor: String(contractor || '').trim(),
    contractorId: contractorId ? Number(contractorId) : null,
    reportUr: kind === 'crush'
      ? `کرشنگ ہودی سے کم ہوئی${contractor ? ' — ٹھیکیدار: ' + contractor : ''}`
      : kind === 'transfer' && fromChhataNumber != null && fromChhataNumber !== ''
        ? `مال چھٹہ نمبر ${fromChhataNumber} سے شفٹ ہوا${contractor ? ' — ٹھیکیدار: ' + contractor : ''}`
        : '',
    riceType: String(riceType || '').trim().slice(0,60),
    paddyKg: kind === 'crush' ? round3(num(paddyKg) || totalKg || bags * 65) : 0,
    paddyMaund: kind === 'crush' ? maundOf(round3(num(paddyKg) || totalKg || bags * 65)) : 0,
    outputs: Array.isArray(outputs) ? outputs : [],
    workType: String(workType || '').trim().slice(0,80),
    note: note || '', createdBy: user.username, createdAt: nowISO() });
  // Shan 2026-12-18: shifting / crushing work auto -> contractor
  // khata. Crushing qty = 65kg bags; shifting qty = bags shifted.
  if (contractor && ['transfer','crush'].includes(kind) && bags > 0 &&
      source !== 'work') {
    try {
      const c = contractorId ? itemById('contractors', contractorId)
        : ensureContractorName(contractor);
      if (c) {
        const work = String(workType || '').trim() ||
          (kind === 'crush' ? 'ہودی چلائی / کرشنگ' : 'شفٹنگ');
        const preset = appConfig().lists.paddyWork.find(x => x.name === work);
        const rate = preset ? (+preset.rate || 0) : 0;
        const qty = kind === 'crush'
          ? round3((num(paddyKg) || totalKg || bags * 65) / 65) : bags;
        addItem('khatagates', { type: 'labour', date,
          contractorId: c.id, contractor: c.name, mobile: c.phone || '',
          khataKey: 'id:' + c.id,
          note: kind === 'crush' ? 'کرشنگ سے خودکار' : 'شفٹنگ سے خودکار',
          gateNo: claimKhataGateNo('labour', 'id:' + c.id),
          items: [{ name: `دھان ${work} — ${def.name}` +
              (kind === 'transfer'
                ? ` (${fromLocation || ''} سے ${toLocation || ''})` : ''),
            qty, unit: kind === 'crush' ? 'بیگ (65 کلو)' : 'بوری',
            rate, amount: round3(qty * rate), category: 'paddy',
            work, variety: def.name, riceType: String(riceType || '') }],
          dateRows: [], total: round3(qty * rate), image: null,
          sourceStockMoveId: move.id,
          createdBy: user.username, createdAt: nowISO() });
      }
    } catch (e) { /* labour sync must not lose the movement */ }
  }
  return move;
}
function syncWorkStockMove(user, work) {
  const old = stockMoves().find(m => m.workId === work.id);
  const kind = work.type === 'processing' ? 'crush'
    : work.type === 'loading' ? 'out' : null;
  if (!kind || !work.variety || work.deductStock === false || !(work.qty > 0)) {
    if (old) db.prepare('DELETE FROM items WHERE id=?').run(old.id);
    return null;
  }
  if (old) db.prepare('DELETE FROM items WHERE id=?').run(old.id);
  return addStockMove(user, { date: work.date, variety: work.variety,
    kind, bags: work.qty, bagSizeKg: work.bagSizeKg,
    fromLocation: work.stockLocation || null,
    fromChhataNumber: work.chhataNumber ?? null,
    stockLotId: work.stockLotId || null,
    source: 'work', workId: work.id, note: work.note });
}
// Main stock board: per-variety + per-party totals (bags/kg/maund,
// today/previous/total) and the gate-wise register behind them.
function stockBoard() {
  const lots = items('stock').filter(r => r.variety || r.gatePassId);
  const agg = (rows, keyOf) => {
    const map = {};
    for (const r of rows) {
      const k = keyOf(r) || '—';
      map[k] = map[k] || [];
      map[k].push(r);
    }
    return Object.entries(map).map(([name, rs]) => ({ name,
      lots: rs.length, bags: tpt(rs, 'qty'), kg: tpt(rs, 'totalKg'),
      maund: tpt(rs, 'maund') }));
  };
  const byVarietyMap = new Map(agg(lots, r => r.variety).map(x => [x.name, x]));
  for (const v of items('varieties'))
    if (!byVarietyMap.has(v.name))
      byVarietyMap.set(v.name, { name: v.name, lots: 0,
        bags: tpt([], 'qty'), kg: tpt([], 'totalKg'), maund: tpt([], 'maund') });
  const moves = stockMoves();
  const states = lotStates();
  const lotsOut = states.map(st => ({ id: st.lot.id,
    stockLotId: st.lot.id, gateNo: st.lot.gateNo ?? null,
    gatePassId: st.lot.gatePassId ?? null, date: st.lot.date || null,
    party: st.lot.party || '', partyNumber: st.lot.partyNumber || '',
    variety: st.lot.variety || st.lot.name || '',
    category: st.lot.category || 'paddy', totalBags: st.total,
    bags: st.total, remainingBags: st.remaining,
    crushedBags: st.crushed, outBags: st.out,
    locations: st.locations, chhatas: st.chhatas,
    chhataNumber: st.chhataNumber ?? null,
    location: st.status, status: st.status,
    bagSizeKg: st.lot.bagSizeKg ?? null, totalKg: st.lot.totalKg ?? 0,
    maund: st.lot.maund ?? maundOf(st.lot.totalKg),
    warehouse: st.lot.warehouse || '', locked: !!st.lot.locked }));
  const byVariety = [...byVarietyMap.values()].map(x => {
    const def = findVariety(x.name);
    const mv = moves.filter(m => m.variety === x.name);
    const crushed = tpt(mv.filter(m => m.kind === 'crush'), 'bags');
    const out = tpt(mv.filter(m => m.kind === 'out'), 'bags');
    const remaining = x.bags.total - crushed.total - out.total;
    return { variety: x.name, nameEn: def ? def.nameEn : '',
      category: def ? def.category : 'paddy', lots: x.lots,
      bags: x.bags, kg: x.kg, maund: x.maund,
      inBags: x.bags, crushedBags: crushed, outBags: out,
      remainingBags: remaining,
      locations: states.filter(st => (st.lot.variety || st.lot.name) === x.name)
        .reduce((a, st) => { for (const [l, v] of Object.entries(st.locations)) a[l] = (a[l] || 0) + v; return a; },
          { main: 0, hodi: 0, shed: 0 }),
      chhatas: chhataBalances(x.name),
      remainingBeforeToday: x.bags.previous - crushed.previous - out.previous };
  }).sort((a, b) => b.maund.total - a.maund.total);
  const byParty = agg(lots, r => r.party)
    .map(x => ({ party: x.name, lots: x.lots, bags: x.bags, kg: x.kg, maund: x.maund }))
    .sort((a, b) => b.maund.total - a.maund.total);
  const gates = items('gate')
    .sort((a, b) => String(b.date).localeCompare(String(a.date)) ||
      (+b.gateNo || 0) - (+a.gateNo || 0))
    .map(g => ({ id: g.id, gateNo: g.gateNo ?? null, passId: g.passId || null,
      date: g.date, direction: g.direction, party: g.party || '',
      partyNumber: g.partyNumber || '',
      goods: g.goods, variety: g.variety || '', vehicles: g.vehicles || [],
      bags: g.bags ?? g.qty ?? 0, bagSizeKg: g.bagSizeKg ?? null,
      totalKg: g.totalKg ?? 0, maund: g.maund ?? maundOf(g.totalKg),
      locked: !!g.locked, createdBy: g.createdBy || '',
      stockLotId: g.stockLotId ?? null, location: g.location ?? null,
      chhataNumber: normChhata(g.chhataNumber),
      ...(lotsOut.find(l => l.stockLotId === g.stockLotId)
        ? { lotRemainingBags: lotsOut.find(l => l.stockLotId === g.stockLotId).remainingBags,
            lotCrushedBags: lotsOut.find(l => l.stockLotId === g.stockLotId).crushedBags,
            lotOutBags: lotsOut.find(l => l.stockLotId === g.stockLotId).outBags,
            lotLocations: lotsOut.find(l => l.stockLotId === g.stockLotId).locations,
            lotChhatas: lotsOut.find(l => l.stockLotId === g.stockLotId).chhatas,
            lotChhataNumber: lotsOut.find(l => l.stockLotId === g.stockLotId).chhataNumber,
            lotStatus: lotsOut.find(l => l.stockLotId === g.stockLotId).status }
        : {}) }));
  return { today: todayStr(0), kgPerMaund: KG_PER_MAUND, byVariety, byParty, gates,
    stockFlow: stockFlow(todayStr(0)),
    lots: lotsOut, locations: locationBalances(), chhatas: chhataBalances(),
    locationDefs: items('stocklocations'),
    movements: moves.slice().sort((a, b) =>
      String(b.date).localeCompare(String(a.date)) || b.id - a.id),
    totals: { bags: tpt(lots, 'qty'), kg: tpt(lots, 'totalKg'),
      maund: tpt(lots, 'maund'), lots: lots.length,
      crushedBags: tpt(moves.filter(m => m.kind === 'crush'), 'bags'),
      outBags: tpt(moves.filter(m => m.kind === 'out'), 'bags'),
      inBags: tpt(lots, 'qty'),
      locations: locationBalances(), chhatas: chhataBalances(),
      remainingBags: tpt(lots, 'qty').total
        - moves.filter(m => m.kind !== 'transfer')
          .reduce((a, m) => a + (+m.bags || 0), 0) } };
}
// One-time migration for pre-Phase-3 gate rows: number them per date in
// entry order, lock them, and seed variety/maund fields.
function migrateGatePasses() {
  const rows = db.prepare("SELECT * FROM items WHERE module='gate' ORDER BY id").all();
  const perDate = {};
  for (const row of rows) {
    const d = JSON.parse(row.data);
    if (d.gateNo) { perDate[d.date] = Math.max(perDate[d.date] || 0, +d.gateNo); continue; }
    const gateNo = (perDate[d.date] = (perDate[d.date] || 0) + 1);
    const norm = normalizeVehicles(d);
    Object.assign(d, { gateNo, passId: passIdOf(d.date, gateNo), locked: true,
      createdBy: d.createdBy || 'system', party: d.party || '',
      variety: d.variety || '', vehicles: typeof norm === 'string' ? [] : norm.vehicles,
      bags: typeof norm === 'string' ? (Number(d.qty) || 0) : norm.bags,
      totalKg: typeof norm === 'string' ? 0 : norm.totalKg,
      maund: typeof norm === 'string' ? 0 : norm.maund });
    db.prepare('UPDATE items SET data=?,updated=? WHERE id=?')
      .run(JSON.stringify(d), nowISO(), row.id);
  }
  for (const [date, max] of Object.entries(perDate)) {
    const row = db.prepare('SELECT v FROM meta WHERE k=?').get('gate_seq_' + date);
    if (!row || Number(row.v) < max)
      db.prepare('INSERT INTO meta(k,v) VALUES(?,?) ON CONFLICT(k) DO UPDATE SET v=excluded.v')
        .run('gate_seq_' + date, String(max));
  }
}

// ---- factory cameras (DVR/NVR, Shan 2026-12-16) ----
// Admin attaches each camera: name/location + stream URL (RTSP / HLS /
// MJPEG / ONVIF address). Username/password are stored AES-256-GCM
// encrypted with a key derived from the server secret and are NEVER
// returned as fields; a permitted viewer only gets a playUrl (with
// credentials embedded when the stream needs them). Write = admin
// only; view = 'cameras' permission tick, which admin gives per user.
const CAM_KEY = crypto.createHash('sha256')
  .update('al-ittefaq-cameras:' + SECRET).digest();
function encryptCamPass(plain) {
  if (!plain) return '';
  const iv = crypto.randomBytes(12);
  const cipher = crypto.createCipheriv('aes-256-gcm', CAM_KEY, iv);
  const enc = Buffer.concat([cipher.update(String(plain), 'utf8'),
    cipher.final()]);
  return [iv, cipher.getAuthTag(), enc]
    .map(b => b.toString('base64url')).join('.');
}
function decryptCamPass(stored) {
  try {
    const [iv, tag, enc] = String(stored || '').split('.')
      .map(x => Buffer.from(x, 'base64url'));
    const decipher = crypto.createDecipheriv('aes-256-gcm', CAM_KEY, iv);
    decipher.setAuthTag(tag);
    return Buffer.concat([decipher.update(enc), decipher.final()])
      .toString('utf8');
  } catch { return ''; }
}
const CAM_TYPES = ['hls','mjpeg','rtsp','onvif','other'];
const camTypeOf = (url, given) => CAM_TYPES.includes(given) ? given
  : /^rtsp:/i.test(url) ? 'rtsp'
  : /\.m3u8(\?|$)/i.test(url) ? 'hls'
  : /mjpeg|\.mjpg/i.test(url) ? 'mjpeg' : 'other';
function validateCamera(b, old = {}) {
  const name = cleanStr(b.name ?? old.name);
  const location = cleanStr(b.location ?? old.location);
  const url = String(b.url ?? old.url ?? '').trim().slice(0, 600);
  if (!name) return 'camera name required';
  if (!/^(rtsp|https?):\/\//i.test(url))
    return 'camera url must start with rtsp:// or http(s)://';
  return { name, location, url,
    type: camTypeOf(url, b.type ?? old.type),
    username: cleanStr(b.username ?? old.username, 64),
    // password: only replaced when a new one is sent; '' clears it
    passEnc: b.password === undefined ? (old.passEnc || '')
      : encryptCamPass(String(b.password || '')),
    enabled: b.enabled === undefined ? old.enabled !== false
      : b.enabled !== false,
    note: cleanStr(b.note ?? old.note, 200) };
}
function publicCamera(r) {
  const pass = decryptCamPass(r.passEnc);
  let playUrl = r.url;
  try {
    const u = new URL(r.url);
    if (!u.username && r.username) {
      u.username = encodeURIComponent(r.username);
      if (pass) u.password = encodeURIComponent(pass);
      playUrl = u.toString();
    }
  } catch { /* keep raw url */ }
  const { passEnc, ...rest } = r;
  return { ...rest, hasPassword: !!passEnc, playUrl,
    // HLS/MJPEG play inside app/web; RTSP/ONVIF open in a player app.
    playableInApp: ['hls','mjpeg'].includes(r.type) };
}

// ---------- seed ----------
function seedRoles() {
  if (db.prepare('SELECT COUNT(*) c FROM roles').get().c > 0) return;
  const ins = db.prepare('INSERT INTO roles(key,name_ur,name_en,permissions,custom,created) VALUES(?,?,?,?,0,?)');
  for (const [key, r] of Object.entries(PRESET_ROLES))
    ins.run(key, r.nameUr, r.nameEn, JSON.stringify(r.permissions), nowISO());
}
function seed() {
  seedRoles();
  if (db.prepare('SELECT COUNT(*) c FROM users').get().c > 0) return;
  const mk = (username, name, role, permissions, linkedType = null, linkedId = null) =>
    db.prepare(`INSERT INTO users(username,name,role,pass,permissions,active,must_change,created,overrides,linked_type,linked_id)
      VALUES(?,?,?,?,?,1,1,?,?,?,?)`)
      .run(username, name, role, hashPass('1234'),
        JSON.stringify(permissions ?? rolePerms(role)), nowISO(),
        permissions ? JSON.stringify(permissions) : null, linkedType, linkedId);
  mk('shan', 'شان', 'admin');
  mk('zahid', 'زاہد صاحب', 'owner');
  mk('imran', 'عمران چیمہ صاحب', 'owner',
    P({ dashboard:'v', stock:'v', work:'v', reports:'v', messages:'va' }));
  mk('bahar', 'سیٹھ بہار', 'owner',
    P({ dashboard:'v', bills:'v', payments:'v', attendance:'v', gate:'v', messages:'va' }));

  const DEMO = process.env.SEED_DEMO==='1'; // fix83 zero fake unless tests
  if (DEMO) {
  const stock = [['paddy','سپر باسمتی',1200],['paddy','1121',800],['paddy','IRRI-6',600],
    ['rice','سپر کرنل',450],['rice','1121 اسٹیم',300],['rice','IRRI-6 چاول',250],
    ['byproduct','چوکر',180],['byproduct','ٹوٹا چاول',90],['byproduct','بھوسی',400],
    ['other','خالی باردانہ',5000],['other','ڈیزل',800]];
  for (const [category, name, qty] of stock)
    addItem('stock', { category, name, qty, unit: 'بوری', warehouse: 'گودام 1' });

  }
  // contractor hierarchy: main contractors with own rates, sub below main
  const khan = addItem('contractors', { name: 'خان محمود', phone: '', username: 'khan',
    parentId: null, level: 'main',
    rates: process.env.SEED_DEMO==='1' ? { unloading: 20, loading: 20, processing: 30, packing: 10, bori: 5, other: 0 } : { unloading: 0, loading: 0, processing: 0, packing: 0, bori: 0, other: 0 } }); // fix83 zero
  mk('khan', 'خان محمود', 'contractor', null, 'contractor', khan.id);
  let aslam, ali, boriGrp;
  if (DEMO) {
  aslam = addItem('contractors', { name: 'اسلم', phone: '', username: 'aslam',
    parentId: null, level: 'main',
    rates: { unloading: 18, loading: 18, processing: 28, packing: 10, bori: 5, other: 0 } });
  const ahmad = addItem('contractors', { name: 'احمد (چھوٹا ٹھیکیدار)', phone: '', username: 'ahmad',
    parentId: khan.id, level: 'sub',
    rates: { unloading: 12, loading: 12, processing: 18, packing: 6, bori: 3, other: 0 } });
  mk('aslam', 'اسلم', 'contractor', null, 'contractor', aslam.id);
  mk('ahmad', 'احمد (چھوٹا ٹھیکیدار)', 'contractor', null, 'contractor', ahmad.id);

  ali = addItem('labourers', { name: 'مزدور علی', contractor: 'خان محمود',
    contractorId: khan.id, phone: '', rate: 4, workType: 'processing', username: 'ali' });
  addItem('labourers', { name: 'مزدور رمضان', contractor: 'خان محمود',
    contractorId: khan.id, phone: '', rate: 4, workType: 'processing', username: '' });
  mk('ali', 'مزدور علی', 'labour', null, 'labour', ali.id);

  boriGrp = addItem('boriworkers', { name: 'بوری مرمت گروپ', group: 'مرمت',
    rate: 5, username: 'bori1' });
  mk('bori1', 'بوری مرمت گروپ', 'bori', null, 'bori', boriGrp.id);

  }
  mk('guard', 'سیکیورٹی گارڈ', 'guard');
  mk('gatekeeper', 'گیٹ کیپر', 'gatekeeper');
  mk('accounts', 'اکاؤنٹس', 'accounts');
  mk('storekeeper', 'اسٹور کیپر', 'storekeeper');
  mk('electrician', 'الیکٹریشن', 'electrician');
  mk('kitchen', 'کچن انچارج', 'kitchen');

  if (DEMO) {
  const work = [
    { date: todayStr(-1), contractor: 'خان محمود', contractorId: khan.id, type: 'processing', qty: 400, workers: 18, rate: 0, amount: 0 },
    { date: todayStr(0),  contractor: 'خان محمود', contractorId: khan.id, type: 'processing', qty: 200, workers: 12, rate: 0, amount: 0 },
    { date: todayStr(-2), contractor: 'خان محمود', contractorId: khan.id, type: 'unloading', qty: 300, workers: 10, rate: 0, amount: 0 },
    { date: todayStr(0),  contractor: 'خان محمود', contractorId: khan.id, type: 'unloading', qty: 150, workers: 8, rate: 0, amount: 0 },
    { date: todayStr(-1), contractor: 'خان محمود', contractorId: khan.id, type: 'loading', qty: 300, workers: 10, rate: 0, amount: 0 },
    { date: todayStr(0),  contractor: 'اسلم', contractorId: aslam.id, type: 'packing', qty: 500, workers: 6, rate: 0, amount: 0, bagSizeKg: 50, totalKg: 25000 }];
  work.forEach(w => addItem('work', w));
  addItem('bills', { date: todayStr(-1), contractor: 'خان محمود', title: 'پروسیسنگ بل', amount: 0, status: 'unpaid' });
  addItem('payments', { date: todayStr(0), contractor: 'خان محمود', amount: 0, method: 'cash', note: '' });
  addItem('attendance', { date: todayStr(0), person: 'خان محمود', kind: 'arrival', time: '08:00', note: '' });
  // No seeded gate entry: the first real entry of the day is Gate No. 1.
  }
  ensureVarieties();

  // accounts / store / labour / kitchen / maintenance / bori samples
  addItem('accountdefs', { name: 'نقد (Cash)', kind: 'cash' });
  addItem('accountdefs', { name: 'بینک', kind: 'bank', bankName: '', accountTitle: '', accountNumber: '' });
  if (DEMO) {
  addItem('accounts', { date: todayStr(-1), account: 'نقد (Cash)', type: 'in', category: 'فروخت', amount: 0, person: '', note: '' });
  addItem('accounts', { date: todayStr(0), account: 'نقد (Cash)', type: 'out', category: 'مزدوری', amount: 0, person: 'خان محمود', note: '' });
  addItem('accounts', { date: todayStr(0), account: 'بینک', type: 'in', category: 'فروخت', amount: 0, person: '', note: '' });
  addItem('storeitems', { name: 'ڈیزل فلٹر', unit: 'عدد', opening: 20, lowLevel: 5 });
  addItem('storeitems', { name: 'بیلٹ', unit: 'عدد', opening: 6, lowLevel: 2 });
  addItem('store', { date: todayStr(0), item: 'ڈیزل فلٹر', kind: 'issue', qty: 3, issuedTo: 'الیکٹریشن', note: '' });
  addItem('labour', { date: todayStr(-1), labourer: 'مزدور علی', labourerId: ali.id,
    contractor: 'خان محمود', present: true, wage: 0, advance: 0, workType: 'processing', qty: 400, rate: 0, amount: 0 });
  addItem('labour', { date: todayStr(0), labourer: 'مزدور علی', labourerId: ali.id,
    contractor: 'خان محمود', present: true, wage: 0, advance: 0, workType: 'processing', qty: 200, rate: 0, amount: 0 });
  addItem('kitchenitems', { name: 'آٹا', unit: 'کلو' });
  addItem('kitchen', { date: todayStr(0), item: 'آٹا', kind: 'ration', qty: 25, amount: 0, meals: 0, note: '' });
  addItem('kitchen', { date: todayStr(0), item: 'دوپہر کھانا', kind: 'meal', qty: 0, amount: 0, meals: 40, note: '' });
  addItem('maintenance', { date: todayStr(0), location: 'پلانٹ 1', problem: 'موٹر آواز',
    status: 'pending', assignedTo: 'الیکٹریشن', cost: 0, parts: '', note: '' });
  addItem('bori', { date: todayStr(-1), worker: 'بوری مرمت گروپ', workerId: boriGrp.id, qty: 300, rate: 0, amount: 0 });
  addItem('bori', { date: todayStr(0), worker: 'بوری مرمت گروپ', workerId: boriGrp.id, qty: 200, rate: 0, amount: 0 });
  }
  audit('system', 'seed', { note: 'fix83 zero fake data; accounts only, must change password' });
}
seed();
{ // preset roles added later (e.g. worker) reach existing databases;
  // admin-edited roles are never overwritten.
  const ins = db.prepare(`INSERT OR IGNORE INTO roles
    (key,name_ur,name_en,permissions,custom,created) VALUES(?,?,?,?,0,?)`);
  for (const [key, r] of Object.entries(PRESET_ROLES))
    ins.run(key, r.nameUr, r.nameEn, JSON.stringify(r.permissions), nowISO());
}
ensureVarieties();
// Shan 2026-12-15: contractor system separate; currently ONE main
// labour contractor خان محمود with his own khata. Existing databases
// get him if missing; admin adds more contractors later, each own khata.
if (!items('contractors').some(c => c.name === 'خان محمود'))
  addItem('contractors', { name: 'خان محمود', phone: '', username: '',
    parentId: null, level: 'main', type: 'main',
    rates: { unloading: 0, loading: 0, processing: 0, packing: 0, bori: 0, other: 0 } });      // existing databases get the seed varieties too
ensureRates();          // existing databases get the seed ticker rates too
// fix28: storekeeper adds nikasi (pending accountant OK) — grant gate:add
// once on existing databases; admin can untick afterwards.
if (!db.prepare("SELECT v FROM meta WHERE k='storekeeper_gate_add'").get()) {
  const r = roleRow('storekeeper');
  if (r) { const perms = parsePerms(JSON.parse(r.permissions || '{}'));
    perms.gate = [...new Set([...(perms.gate || []), 'view', 'add'])];
    db.prepare('UPDATE roles SET permissions=? WHERE id=?')
      .run(JSON.stringify(perms), r.id); }
  db.prepare("INSERT INTO meta(k,v) VALUES('storekeeper_gate_add','1')").run();
}
migrateGatePasses();    // number + lock any pre-Phase-3 gate rows
// Phase 4: gallery starter folders (once) + owners gain gallery view on
// pre-Phase-4 databases (admin can untick it per owner afterwards).
{
  if (!db.prepare("SELECT v FROM meta WHERE k='gallery_seeded'").get()) {
    if (!items('galleryfolders').length) {
      addItem('galleryfolders', { name: 'مہمان', note: 'Guests', createdBy: 'system', createdAt: nowISO() });
      addItem('galleryfolders', { name: 'کمپنی ریکارڈ', note: 'Company Record', createdBy: 'system', createdAt: nowISO() });
    }
    db.prepare("INSERT INTO meta(k,v) VALUES('gallery_seeded','1')").run();
  }
  if (!db.prepare("SELECT v FROM meta WHERE k='gallery_migrated'").get()) {
    const addGalleryView = json => { const perms = parsePerms(JSON.parse(json || '{}'));
      if (!(perms.gallery || []).includes('view'))
        perms.gallery = [...(perms.gallery || []), 'view'];
      return JSON.stringify(perms); };
    const ownerRole = roleRow('owner');
    if (ownerRole) db.prepare('UPDATE roles SET permissions=? WHERE id=?')
      .run(addGalleryView(ownerRole.permissions), ownerRole.id);
    for (const u of db.prepare("SELECT * FROM users WHERE role='owner'").all())
      db.prepare('UPDATE users SET permissions=?, overrides=? WHERE id=?')
        .run(addGalleryView(u.permissions),
          u.overrides ? addGalleryView(u.overrides) : null, u.id);
    db.prepare("INSERT INTO meta(k,v) VALUES('gallery_migrated','1')").run();
  }
}

// Contacts box (workers' mobile numbers): owners gain contacts view on
// pre-contacts databases (admin can untick it per owner afterwards).
// Guard/contractor/labour do NOT get contacts by default.
{
  if (!db.prepare("SELECT v FROM meta WHERE k='contacts_migrated'").get()) {
    const addContactsView = json => { const perms = parsePerms(JSON.parse(json || '{}'));
      if (!(perms.contacts || []).includes('view'))
        perms.contacts = [...(perms.contacts || []), 'view'];
      return JSON.stringify(perms); };
    const ownerRole = roleRow('owner');
    if (ownerRole) db.prepare('UPDATE roles SET permissions=? WHERE id=?')
      .run(addContactsView(ownerRole.permissions), ownerRole.id);
    for (const u of db.prepare("SELECT * FROM users WHERE role='owner'").all())
      db.prepare('UPDATE users SET permissions=?, overrides=? WHERE id=?')
        .run(addContactsView(u.permissions),
          u.overrides ? addContactsView(u.overrides) : null, u.id);
    db.prepare("INSERT INTO meta(k,v) VALUES('contacts_migrated','1')").run();
  }
}

// Demo modules (misc/dailymazdoori/packing/kachra): merge preset ticks
// into existing role rows + users without individual overrides; owners
// with overrides gain view of the new modules. Admin can untick after.
{
  if (!db.prepare("SELECT v FROM meta WHERE k='demo_modules_migrated'").get()) {
    const NEW_MODS = ['misc','dailymazdoori','packing','kachra'];
    const merge = (json, preset) => { const perms = parsePerms(JSON.parse(json || '{}'));
      for (const m of NEW_MODS)
        if (!perms[m] && preset && preset[m]) perms[m] = preset[m];
      return perms; };
    for (const r of db.prepare('SELECT * FROM roles WHERE custom=0').all()) {
      const preset = (PRESET_ROLES[r.key] || {}).permissions;
      if (preset) db.prepare('UPDATE roles SET permissions=? WHERE id=?')
        .run(JSON.stringify(merge(r.permissions, preset)), r.id);
    }
    for (const u of db.prepare('SELECT * FROM users').all()) {
      const preset = (PRESET_ROLES[u.role] || {}).permissions;
      if (!preset) continue;
      if (!u.overrides)
        db.prepare('UPDATE users SET permissions=? WHERE id=?')
          .run(JSON.stringify(merge(u.permissions, preset)), u.id);
      else if (u.role === 'owner') {
        const perms = merge(u.permissions, preset);
        db.prepare('UPDATE users SET permissions=?, overrides=? WHERE id=?')
          .run(JSON.stringify(perms), JSON.stringify(perms), u.id);
      }
    }
    db.prepare("INSERT INTO meta(k,v) VALUES('demo_modules_migrated','1')").run();
  }
}

// Petrol + bardana-arrival modules: merge preset ticks into existing
// role rows + users (owners gain view). Admin can untick after.
{
  if (!db.prepare("SELECT v FROM meta WHERE k='petrol_bardana_migrated'").get()) {
    const NEW_MODS = ['petrol','bardanaArrival'];
    const merge = (json, preset) => { const perms = parsePerms(JSON.parse(json || '{}'));
      for (const m of NEW_MODS)
        if (!perms[m] && preset && preset[m]) perms[m] = preset[m];
      return perms; };
    for (const r of db.prepare('SELECT * FROM roles WHERE custom=0').all()) {
      const preset = (PRESET_ROLES[r.key] || {}).permissions;
      if (preset) db.prepare('UPDATE roles SET permissions=? WHERE id=?')
        .run(JSON.stringify(merge(r.permissions, preset)), r.id);
    }
    for (const u of db.prepare('SELECT * FROM users').all()) {
      const preset = (PRESET_ROLES[u.role] || {}).permissions;
      if (!preset) continue;
      if (!u.overrides)
        db.prepare('UPDATE users SET permissions=? WHERE id=?')
          .run(JSON.stringify(merge(u.permissions, preset)), u.id);
      else if (u.role === 'owner') {
        const perms = merge(u.permissions, preset);
        db.prepare('UPDATE users SET permissions=?, overrides=? WHERE id=?')
          .run(JSON.stringify(perms), JSON.stringify(perms), u.id);
      }
    }
    db.prepare("INSERT INTO meta(k,v) VALUES('petrol_bardana_migrated','1')").run();
  }
}

// Kanta (weighbridge) module: merge preset ticks into existing roles/users.
{
  if (!db.prepare("SELECT v FROM meta WHERE k='kanta_migrated'").get()) {
    const merge = (json, preset) => { const perms = parsePerms(JSON.parse(json || '{}'));
      if (!perms.kanta && preset && preset.kanta) perms.kanta = preset.kanta;
      return perms; };
    for (const r of db.prepare('SELECT * FROM roles WHERE custom=0').all()) {
      const preset = (PRESET_ROLES[r.key] || {}).permissions;
      if (preset) db.prepare('UPDATE roles SET permissions=? WHERE id=?')
        .run(JSON.stringify(merge(r.permissions, preset)), r.id);
    }
    for (const u of db.prepare('SELECT * FROM users').all()) {
      const preset = (PRESET_ROLES[u.role] || {}).permissions;
      if (!preset) continue;
      if (!u.overrides)
        db.prepare('UPDATE users SET permissions=? WHERE id=?')
          .run(JSON.stringify(merge(u.permissions, preset)), u.id);
      else if (u.role === 'owner') {
        const perms = merge(u.permissions, preset);
        db.prepare('UPDATE users SET permissions=?, overrides=? WHERE id=?')
          .run(JSON.stringify(perms), JSON.stringify(perms), u.id);
      }
    }
    db.prepare("INSERT INTO meta(k,v) VALUES('kanta_migrated','1')").run();
  }
}

// Lab detail + repair register: merge preset ticks into existing DBs.
{
  if (!db.prepare("SELECT v FROM meta WHERE k='lab_repair_migrated'").get()) {
    const merge = (json, preset) => { const perms = parsePerms(JSON.parse(json || '{}'));
      for (const m of ['lab','repair'])
        if (!perms[m] && preset && preset[m]) perms[m] = preset[m];
      return perms; };
    for (const r of db.prepare('SELECT * FROM roles WHERE custom=0').all()) {
      const preset = (PRESET_ROLES[r.key] || {}).permissions;
      if (preset) db.prepare('UPDATE roles SET permissions=? WHERE id=?')
        .run(JSON.stringify(merge(r.permissions, preset)), r.id);
    }
    for (const u of db.prepare('SELECT * FROM users').all()) {
      const preset = (PRESET_ROLES[u.role] || {}).permissions;
      if (!preset) continue;
      if (!u.overrides)
        db.prepare('UPDATE users SET permissions=? WHERE id=?')
          .run(JSON.stringify(merge(u.permissions, preset)), u.id);
      else if (u.role === 'owner') {
        const perms = merge(u.permissions, preset);
        db.prepare('UPDATE users SET permissions=?, overrides=? WHERE id=?')
          .run(JSON.stringify(perms), JSON.stringify(perms), u.id);
      }
    }
    db.prepare("INSERT INTO meta(k,v) VALUES('lab_repair_migrated','1')").run();
  }
}

// fix61 evening redesign: accounts sees all + edit-only-with-approval
// ticks; cameras permission removed from guard. Existing DBs updated once.
{
  if (!db.prepare("SELECT v FROM meta WHERE k='fix61_migrated'").get()) {
    const preset = PRESET_ROLES.accounts.permissions;
    db.prepare("UPDATE roles SET permissions=? WHERE key='accounts' AND custom=0")
      .run(JSON.stringify(preset));
    for (const u of db.prepare('SELECT * FROM users').all()) {
      const perms = parsePerms(JSON.parse(u.permissions || '{}'));
      let changed = false;
      if (u.role === 'accounts' && !u.overrides) {
        db.prepare('UPDATE users SET permissions=? WHERE id=?')
          .run(JSON.stringify(preset), u.id);
        continue;
      }
      if (perms.cameras) { delete perms.cameras; changed = true; }
      if (changed)
        db.prepare('UPDATE users SET permissions=? WHERE id=?')
          .run(JSON.stringify(perms), u.id);
    }
    db.prepare("INSERT INTO meta(k,v) VALUES('fix61_migrated','1')").run();
  }
}

// Udhaar register: merge preset ticks into existing DBs.
{
  if (!db.prepare("SELECT v FROM meta WHERE k='udhaar_migrated'").get()) {
    const merge = (json, preset) => { const perms = parsePerms(JSON.parse(json || '{}'));
      if (!perms.udhaar && preset && preset.udhaar) perms.udhaar = preset.udhaar;
      return perms; };
    for (const r of db.prepare('SELECT * FROM roles WHERE custom=0').all()) {
      const preset = (PRESET_ROLES[r.key] || {}).permissions;
      if (preset) db.prepare('UPDATE roles SET permissions=? WHERE id=?')
        .run(JSON.stringify(merge(r.permissions, preset)), r.id);
    }
    for (const u of db.prepare('SELECT * FROM users').all()) {
      const preset = (PRESET_ROLES[u.role] || {}).permissions;
      if (!preset || u.overrides) continue;
      db.prepare('UPDATE users SET permissions=? WHERE id=?')
        .run(JSON.stringify(merge(u.permissions, preset)), u.id);
    }
    db.prepare("INSERT INTO meta(k,v) VALUES('udhaar_migrated','1')").run();
  }
}

// ---------- validation ----------
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const num = v => v === undefined || v === '' || v === null ? 0 : Number(v);
function cleanRates(r) {
  const out = {};
  if (r && typeof r === 'object')
    for (const t of WORK_TYPES) if (r[t] !== undefined && num(r[t]) >= 0) out[t] = num(r[t]);
  return out;
}
// Kanta parchi + party/company weight + cut + sample, shared by gate/stock.
// Cut: units = companyWeightKg / cutPerKg (40 or 60); cutTotalKg =
// units * cutKgPerUnit; netWeightKg = company - cutTotal. Rice keeps
// company weight only: partyWeightKg is stripped to null.
function weightFields(b, category) {
  const optNum = v => v === undefined || v === '' || v === null ? null : Number(v);
  const companyWeightKg = optNum(b.companyWeightKg);
  let partyWeightKg = category === 'rice' ? null : optNum(b.partyWeightKg);
  const cutPerKg = optNum(b.cutPerKg), cutKgPerUnit = optNum(b.cutKgPerUnit);
  for (const [k, v] of [['companyWeightKg', companyWeightKg],
      ['partyWeightKg', partyWeightKg], ['kantaWeight', optNum(b.kantaWeight)]])
    if (v !== null && !(v >= 0)) return k + ' must be >= 0';
  if (cutPerKg !== null && !(cutPerKg > 0))
    return 'cutPerKg must be > 0'; // 40 / 60 / admin-added unit
  if (cutKgPerUnit !== null && !(cutKgPerUnit >= 0))
    return 'cutKgPerUnit must be >= 0';
  // fix81: admin taps company OR party weight (green); cut applies to
  // THAT selected weight: selected / unit(40|60|added) * cutPerUnit.
  const selectedWeight = ['company','party'].includes(b.selectedWeight)
    ? b.selectedWeight
    : (b.forwardWeight === 'party' ? 'party' : 'company');
  const selectedWeightKg = selectedWeight === 'party'
    ? (partyWeightKg ?? companyWeightKg) : companyWeightKg;
  let cutTotalKg = optNum(b.cutTotalKg), netWeightKg = optNum(b.netWeightKg);
  if (selectedWeightKg !== null && cutPerKg && cutKgPerUnit !== null) {
    cutTotalKg = round3(selectedWeightKg / cutPerKg * cutKgPerUnit);
    netWeightKg = round3(selectedWeightKg - cutTotalKg);
  } else if (selectedWeightKg !== null && cutTotalKg !== null && netWeightKg === null)
    netWeightKg = round3(selectedWeightKg - cutTotalKg);
  const forwardWeight = (cutPerKg && cutKgPerUnit !== null && cutKgPerUnit > 0)
    ? 'afterCut' : selectedWeight;
  const forwardWeightKg = forwardWeight === 'afterCut' ? netWeightKg
    : selectedWeightKg;
  const finalWeightKg = forwardWeightKg; // Shan: admin-selected final weight
  const finalWeightMaund = finalWeightKg === null ? null : round3(finalWeightKg / 40);
  const smp = (b.sample && typeof b.sample === 'object') ? b.sample : {};
  const samplePhotos = (Array.isArray(smp.photos) ? smp.photos
    : Array.isArray(b.samplePhotos) ? b.samplePhotos : [])
    .filter(x => typeof x === 'string' && x.length < 8e6).slice(0, 8);
  const sample = { moisture: smp.moisture ?? b.sampleMoisture ?? null,
    cut: smp.cut ?? b.sampleCut ?? null,
    chilka: smp.chilka ?? b.sampleChilka ?? null,
    dagiDhan: smp.dagiDhan ?? b.sampleDagiDhan ?? null,
    chawal: smp.chawal ?? b.sampleChawal ?? null,
    kamzorDane: smp.kamzorDane ?? b.sampleKamzorDane ?? null,
    choba: smp.choba ?? b.sampleChoba ?? null,
    sabzDane: smp.sabzDane ?? b.sampleSabzDane ?? null,
    extra: (smp.extra && typeof smp.extra === 'object') ? smp.extra : {},
    note: String(smp.note ?? b.sampleNote ?? ''),
    photos: samplePhotos,
    image: samplePhotos[0] ||
      (typeof (smp.image ?? b.sampleImage) === 'string' &&
      (smp.image ?? b.sampleImage).length < 8e6 ? (smp.image ?? b.sampleImage) : null) };
  return { kantaParchiNo: String(b.kantaParchiNo ?? '').trim().slice(0, 40),
    kantaWeight: optNum(b.kantaWeight), partyWeightKg, companyWeightKg,
    cutPerKg, cutKgPerUnit, cutTotalKg, netWeightKg,
    cutReason: String(b.cutReason || '').trim().slice(0, 300),
    selectedWeight, selectedWeightKg,
    packs65: finalWeightKg === null ? null : round3(finalWeightKg / 65),
    bags40: finalWeightKg === null ? null : round3(finalWeightKg / 40),
    forwardWeight, forwardWeightKg, finalWeightKg, finalWeightMaund,
    sample: { ...sample, categories: (smp.categories && typeof smp.categories==='object') ? smp.categories : (b.sampleCategories||{}) } };
}
function validateItem(mod, b) {
  const dateOk = DATE_RE.test(b.date || '');
  if (mod === 'stock') {
    if (!STOCK_CATS.includes(b.category)) return 'category must be paddy|rice|byproduct|other';
    if (!String(b.name || b.variety || '').trim()) return 'name required';
    if (b.date && !DATE_RE.test(b.date)) return 'date must be YYYY-MM-DD';
    const norm = normalizeVehicles(b);
    if (typeof norm === 'string') return norm;
    const qty = b.vehicles || b.bags !== undefined ? norm.bags : num(b.qty ?? b.quantity);
    if (!(qty >= 0)) return 'qty must be >= 0';
    const wf = weightFields(b, b.category);
    if (typeof wf === 'string') return wf;
    return { ...wf, category: b.category,
      name: String(b.name || b.variety).trim(), qty, bags: qty,
      unit: String(b.unit || 'بوری'), warehouse: String(b.warehouse || ''),
      goodsDate: b.goodsDate || b.date || null,
      entryDate: b.entryDate || b.date || null,
      contractor: String(b.contractor || '').trim(),
      unloadingPlace: String(b.unloadingPlace || '').trim().slice(0, 60),
      location: normLocation(b.location || b.unloadingPlace),
      chhataNumber: normChhata(b.chhataNumber),
      variety: String(b.variety || '').trim(),
      varietyId: b.varietyId ? Number(b.varietyId) : null,
      party: String(b.party || '').trim(), partyNumber: partyNumberOf(b),
      date: b.date || null,
      gateNo: b.gateNo ? Number(b.gateNo) : null,
      gatePassId: b.gatePassId ? Number(b.gatePassId) : null,
      vehicles: norm.vehicles, bagSizeKg: norm.bagSizeKg,
      totalKg: norm.totalKg, maund: norm.maund,
      riceType: String(b.riceType || '').trim(), grade: String(b.grade || '').trim(),
      stockSource: String(b.stockSource || '').trim().slice(0,60),
      packingType: String(b.packingType || '').trim().slice(0,60),
      locked: !!b.locked, note: String(b.note || '') };
  }
  if (mod === 'stocklocations') {
    if (!String(b.name || '').trim()) return 'location name required';
    return { name: String(b.name).trim().slice(0,60),
      category: ['paddy','rice'].includes(b.category) ? b.category : 'paddy',
      note: String(b.note || '') };
  }
  if (mod === 'varieties') {
    if (!String(b.name || '').trim()) return 'variety name required';
    if (b.category && !STOCK_CATS.includes(b.category))
      return 'category must be paddy|rice|byproduct|other';
    return { name: String(b.name).trim(), nameEn: String(b.nameEn || '').trim(),
      category: b.category || 'paddy', grade: String(b.grade || '').trim(),
      parent: String(b.parent || '').trim(),
      riceType: String(b.riceType || '').trim(),
      active: b.active !== false };
  }
  if (mod === 'work' || mod === 'requests') {
    if (!dateOk) return 'date must be YYYY-MM-DD';
    if (!WORK_TYPES.includes(b.type)) return 'type must be ' + WORK_TYPES.join('|');
    if (!String(b.contractor || '').trim() && !b.mainContractorId && !b.contractorId)
      return 'contractor required';
    const qty = num(b.qty), rate = num(b.rate);
    if (!(qty >= 0) || !(rate >= 0)) return 'qty/rate must be >= 0';
    const amount = b.amount === undefined || b.amount === '' ? qty * rate : num(b.amount);
    if (!(amount >= 0)) return 'amount must be >= 0';
    // bag size: preset 25/50/100 kg or any custom kg; absent = no size
    let bagSizeKg = null;
    if (b.bagSizeKg !== undefined && b.bagSizeKg !== '' && b.bagSizeKg !== null) {
      bagSizeKg = num(b.bagSizeKg);
      if (!(bagSizeKg > 0)) return 'bagSizeKg must be > 0';
    }
    return { date: b.date, contractor: String(b.contractor || '').trim(),
      contractorId: b.contractorId ? Number(b.contractorId) : null,
      type: b.type, qty, workers: num(b.workers), rate, amount,
      bagSizeKg, totalKg: bagSizeKg ? qty * bagSizeKg : null,
      variety: String(b.variety || '').trim(),
      deductStock: b.deductStock === undefined ? !!String(b.variety || '').trim()
        : b.deductStock !== false && b.deductStock !== 'false',
      stockLocation: b.stockLocation ? normLocation(b.stockLocation) : null,
      chhataNumber: normChhata(b.chhataNumber),
      stockLotId: b.stockLotId ? Number(b.stockLotId) : null,
      note: String(b.note || ''),
      ...(mod === 'requests' ? { status: 'pending' } : {}) };
  }
  if (mod === 'contractors') {
    if (!String(b.name || '').trim()) return 'name required';
    const level = b.level === 'sub' ? 'sub' : 'main';
    return { name: String(b.name).trim(), phone: String(b.phone || ''),
      username: String(b.username || ''), level,
      parentId: level === 'sub' && b.parentId ? Number(b.parentId) : null,
      rates: cleanRates(b.rates) };
  }
  if (mod === 'bills') {
    if (!dateOk) return 'date must be YYYY-MM-DD';
    if (!(num(b.amount) >= 0)) return 'amount must be >= 0';
    return { date: b.date, contractor: String(b.contractor || ''), title: String(b.title || ''),
      amount: num(b.amount), status: b.status === 'paid' ? 'paid' : 'unpaid' };
  }
  if (mod === 'payments') {
    if (!dateOk) return 'date must be YYYY-MM-DD';
    if (!(num(b.amount) >= 0)) return 'amount must be >= 0';
    return { date: b.date, contractor: String(b.contractor || ''), amount: num(b.amount),
      method: String(b.method || 'cash'), note: String(b.note || '') };
  }
  if (mod === 'attendance') {
    if (!dateOk) return 'date must be YYYY-MM-DD';
    if (!['arrival','departure','break_start','break_end','present','absent','leave']
      .includes(b.kind)) return 'kind invalid';
    if (!String(b.person || '').trim() && !b.staffId) return 'person required';
    const status = ['absent','leave'].includes(b.kind) ? b.kind
      : ['present','arrival'].includes(b.kind) ? 'present'
      : String(b.status || '');
    return { date: b.date, person: String(b.person || '').trim(), kind: b.kind,
      staffId: b.staffId ? Number(b.staffId) : null, status,
      time: String(b.time || ''), note: String(b.note || '') };
  }
  if (mod === 'gate') {
    if (!dateOk) return 'date must be YYYY-MM-DD';
    if (!['in','out'].includes(b.direction)) return 'direction must be in|out';
    const variety = String(b.variety || '').trim();
    const goods = String(b.goods || b.item || '').trim() || variety;
    if (!goods) return 'goods required';
    const party = String(b.party || '').trim();
    if (variety && !party) return 'party required for stock (variety) entry';
    if (b.category && !STOCK_CATS.includes(b.category))
      return 'category must be paddy|rice|byproduct|other';
    const norm = normalizeVehicles(b);
    if (typeof norm === 'string') return norm;
    const kind = ['stock','goods','tool'].includes(b.kind) ? b.kind
      : (variety ? 'stock' : 'goods');
    const wf = weightFields(b, b.category || 'paddy');
    if (typeof wf === 'string') return wf;
    // Rate kis rate pe aayi/gayi: per maund (40kg) and/or per kg;
    // amount = weight x rate auto (forward/net/total weight basis).
    let ratePerMaund = num(b.ratePerMaund ?? b.rate);
    let ratePerKg = num(b.ratePerKg);
    if (!(ratePerMaund >= 0) || !(ratePerKg >= 0)) return 'rate must be >= 0';
    if (!ratePerMaund && ratePerKg) ratePerMaund = round3(ratePerKg * 40);
    if (!ratePerKg && ratePerMaund) ratePerKg = round3(ratePerMaund / 40);
    const weightKg = wf.forwardWeightKg ?? wf.netWeightKg ?? norm.totalKg;
    const amount = b.amount === undefined || b.amount === '' || b.amount === null
      ? round3(weightKg / 40 * ratePerMaund) : num(b.amount);
    if (!(amount >= 0) || !(num(b.paidAmount) >= 0)) return 'amount/paidAmount must be >= 0';
    if (b.goodsDate && !DATE_RE.test(b.goodsDate))
      return 'goodsDate must be YYYY-MM-DD';
    if (b.entryDate && !DATE_RE.test(b.entryDate))
      return 'entryDate must be YYYY-MM-DD';
    return { ...wf, ratePerMaund, ratePerKg, amount,
      paidAmount: num(b.paidAmount),
      paymentAccount: String(b.paymentAccount || '').trim(),
      date: b.date, direction: b.direction, kind, goods,
      // fix61 paddy khata: goods date vs entry date, contractor selectable,
      // unloading place (shed-ke-neeche/hodi/addable)
      goodsDate: b.goodsDate || b.date,
      entryDate: b.entryDate || b.date,
      contractor: String(b.contractor || b.contractorName || '').trim(),
      contractorId: b.contractorId ? Number(b.contractorId) : null,
      unloadingPlace: String(b.unloadingPlace || '').trim().slice(0, 60),
      party, partyNumber: partyNumberOf(b), variety,
      varietyId: b.varietyId ? Number(b.varietyId) : null,
      category: b.category || 'paddy',
      riceType: String(b.riceType || '').trim(),
      supervisor: String(b.supervisor || '').trim().slice(0, 80),
      labourWork: String(b.labourWork || '').trim().slice(0, 80),
      bagName: String(b.bagName || b.brand || '').trim().slice(0, 80),
      brand: String(b.brand || b.bagName || '').trim().slice(0, 80),
      bardanaType: String(b.bardanaType || '').trim().slice(0, 80),
      samplePhoto: wf.sample && wf.sample.image ? wf.sample.image : null,
      samplePhotos: wf.sample ? (wf.sample.photos || []) : [],
      nikasiType: String(b.nikasiType || b.itemType || '').trim().slice(0,60),
      grade: String(b.grade || '').trim(),
      // Shan 2026-12-18: rice nikasi ONE gate, MANY items
      // (varieties / B1 B2 B3 etc), totals separate by packing.
      riceItems: (Array.isArray(b.riceItems) ? b.riceItems : []).slice(0,40)
        .map(it => ({ variety: String(it.variety || '').trim(),
          riceType: String(it.riceType || '').trim(),
          grade: gradeUr(String(it.grade || '').trim()),
          bags: num(it.bags), sizeKg: num(it.sizeKg) || null,
          totalKg: round3(num(it.totalKg) || num(it.bags) * (num(it.sizeKg) || 0)),
          bagName: String(it.bagName || it.brand || '').trim().slice(0,80),
          bardanaType: String(it.bardanaType || '').trim().slice(0,80),
          location: it.location ? normLocation(it.location) : null,
          chhataNumber: normChhata(it.chhataNumber) }))
        .filter(it => it.variety && it.bags > 0),
      vehicles: norm.vehicles, bags: norm.bags, qty: norm.bags,
      bagSizeKg: norm.bagSizeKg, totalKg: norm.totalKg, maund: norm.maund,
      vehicle: norm.vehicles.map(v => v.vehicle).filter(Boolean).join(', ') ||
        String(b.vehicle || ''),
      warehouse: String(b.warehouse || ''),
      location: b.location ? normLocation(b.location)
        : (b.unloadingPlace ? normLocation(b.unloadingPlace) : null),
      chhataNumber: normChhata(b.chhataNumber ?? b.chhattaNo),
      photo: typeof b.photo === 'string' && b.photo.length < 8e6 ? b.photo : null,
      // Admin-added extra fields (config lists.customFields), free-form.
      extraFields: (b.extraFields && typeof b.extraFields === 'object' &&
        !Array.isArray(b.extraFields)) ? Object.fromEntries(
          Object.entries(b.extraFields).slice(0, 30)
            .map(([k, v]) => [String(k).slice(0, 60), String(v ?? '').slice(0, 200)])) : {},
      note: String(b.note || '') };
  }
  if (mod === 'accountdefs') {
    if (!String(b.name || '').trim()) return 'name required';
    const kind = b.kind === 'bank' ? 'bank' : 'cash';
    return { name: String(b.name).trim(), kind,
      bankName: kind === 'bank' ? String(b.bankName || '').trim().slice(0, 80) : '',
      accountTitle: kind === 'bank' ? String(b.accountTitle || '').trim().slice(0, 80) : '',
      accountNumber: kind === 'bank'
        ? String(b.accountNumber || '').trim().slice(0, 40) : '' };
  }
  if (mod === 'accounts') {
    if (!dateOk) return 'date must be YYYY-MM-DD';
    if (!['in','out'].includes(b.type)) return 'type must be in|out';
    if (!String(b.account || '').trim()) return 'account required';
    if (!(num(b.amount) >= 0)) return 'amount must be >= 0';
    return { date: b.date, account: String(b.account).trim(), type: b.type,
      category: String(b.category || ''), amount: num(b.amount),
      person: String(b.person || ''), note: String(b.note || ''),
      gatePassId: b.gatePassId ? Number(b.gatePassId) : null,
      gateNo: b.gateNo ? Number(b.gateNo) : null,
      bankName: String(b.bankName || ''), accountTitle: String(b.accountTitle || ''),
      bankAccountNumber: String(b.bankAccountNumber || b.accountNumber || ''),
      gatePayment: !!b.gatePayment };
  }
  if (mod === 'storeitems') {
    if (!String(b.name || '').trim()) return 'name required';
    return { name: String(b.name).trim(), unit: String(b.unit || 'عدد'),
      opening: num(b.opening), lowLevel: num(b.lowLevel) };
  }
  if (mod === 'store') {
    if (!dateOk) return 'date must be YYYY-MM-DD';
    if (!['in','issue','return'].includes(b.kind)) return 'kind must be in|issue|return';
    if (!String(b.item || '').trim()) return 'item required';
    if (!(num(b.qty) > 0)) return 'qty must be > 0';
    return { date: b.date, item: String(b.item).trim(), kind: b.kind, qty: num(b.qty),
      issuedTo: String(b.issuedTo || ''), note: String(b.note || '') };
  }
  if (mod === 'lab') {
    if (!dateOk) return 'date must be YYYY-MM-DD';
    const pct = v => { const n = num(v); return n >= 0 && n <= 100 ? n : -1; };
    const kind = ['paddy','rice'].includes(b.sampleKind || b.kind)
      ? (b.sampleKind || b.kind) : 'paddy';
    const fields = { moisture: pct(b.moisture), cut: pct(b.cut),
      dana: pct(b.dana), kharab: pct(b.kharab),
      mittiKankar: pct(b.mittiKankar ?? b.mitti), kacha: pct(b.kacha),
      // paddy detail
      khaliDana: pct(b.khaliDana), lalDana: pct(b.lalDana),
      peelaDana: pct(b.peelaDana), foreignMatter: pct(b.foreignMatter),
      // rice detail
      broken: pct(b.broken), chalky: pct(b.chalky), polish: pct(b.polish),
      phak: pct(b.phak), toot: pct(b.toot) };
    if (Object.values(fields).some(v => v < 0))
      return 'lab percentages must be 0-100';
    if (!(num(b.bags) >= 0) || !(num(b.kg) >= 0) || !(num(b.lengthMm) >= 0))
      return 'lab bags/kg/length must be >= 0';
    const loc = ['hodi','shed','godown','other'].includes(b.location)
      ? b.location : (b.location ? 'other' : '');
    const percentages = (b.percentages && typeof b.percentages === 'object'
      && !Array.isArray(b.percentages)) ? Object.fromEntries(
        Object.entries(b.percentages).slice(0, 40)
          .map(([k, v]) => [String(k).slice(0, 60), num(v)])
          .filter(([, v]) => v >= 0 && v <= 100)) : {};
    return { date: b.date, sampleKind: kind,
      sampleTime: String(b.sampleTime || '').trim().slice(0, 20),
      sampler: String(b.sampler || b.labPerson || '').trim(),
      percentages,
      vehicle: String(b.vehicle || '').trim(),
      zamindar: String(b.zamindar || b.party || '').trim(),
      cutKg: num(b.cutKg ?? b.cutTotalKg),
      gateNo: b.gateNo ? Number(b.gateNo) : null,
      gateId: b.gateId ? Number(b.gateId) : null,
      party: String(b.party || '').trim(),
      variety: String(b.variety || '').trim(),
      riceType: kind === 'rice'
        ? (['sela','steam','other'].includes(b.riceType) ? b.riceType
           : String(b.riceType || '').trim()) : '',
      grade: String(b.grade || b.resultGrade || '').trim(), ...fields,
      lengthMm: num(b.lengthMm), aroma: String(b.aroma || '').trim(),
      lotNo: String(b.lotNo || '').trim(), location: loc,
      locationNote: String(b.locationNote || '').trim(),
      chhattaNo: loc === 'shed' ? String(b.chhattaNo || '').trim() : '',
      bags: num(b.bags), kg: num(b.kg),
      resultGrade: String(b.resultGrade || b.grade || '').trim(),
      labPerson: String(b.labPerson || '').trim(),
      chilka: pct(b.chilka), dagiDhan: pct(b.dagiDhan),
      chawal: pct(b.chawal), kamzorDane: pct(b.kamzorDane),
      choba: pct(b.choba), sabzDane: pct(b.sabzDane),
      packs65: b.kg ? round3(num(b.kg) / 65) : null,
      reportKind: ['gate','daily','variety','nikasi'].includes(b.reportKind)
        ? b.reportKind : (kind === 'rice' && b.direction === 'out' ? 'nikasi' : 'daily'),
      photos: (Array.isArray(b.photos) ? b.photos : [])
        .filter(x => typeof x === 'string' && x.length < 8e6).slice(0, 8),
      photo: typeof b.photo === 'string' && b.photo.length < 8e6 ? b.photo : null,
      note: String(b.note || '') };
  }
  if (mod === 'repair') {
    // One gate = everything that went out together (Shan): gate number
    // auto, party, taker, destination, items list with qty. Return
    // gate MUST match the out gate number.
    if (!dateOk) return 'date must be YYYY-MM-DD';
    let list = [];
    if (Array.isArray(b.items))
      list = b.items.map(x => ({ name: String((x && x.name) || '').trim(),
        qty: num(x && x.qty) })).filter(x => x.name && x.qty > 0).slice(0, 50);
    if (!list.length && String(b.item || '').trim())
      list = [{ name: String(b.item).trim(), qty: num(b.qty) || 1 }];
    if (!list.length) return 'item required';
    if (b.expectedReturn && !DATE_RE.test(b.expectedReturn))
      return 'expectedReturn must be YYYY-MM-DD';
    if (b.returnDate && !DATE_RE.test(b.returnDate))
      return 'returnDate must be YYYY-MM-DD';
    if (!(num(b.cost) >= 0)) return 'cost must be >= 0';
    const gateNo = b.gateNo ? Number(b.gateNo) : null;
    if (gateNo !== null && !(gateNo > 0)) return 'gateNo must be > 0';
    const returned = b.status === 'returned' || !!b.returnDate;
    if (returned && b.returnGateNo && gateNo &&
        Number(b.returnGateNo) !== gateNo)
      return 'return gate must match out gate number';
    return { date: b.date, gateNo,
      item: list.map(x => x.name).join('، '),
      qty: list.reduce((a, x) => a + x.qty, 0), items: list,
      party: String(b.party || '').trim(),
      takenBy: String(b.takenBy || '').trim(),
      workshop: String(b.workshop || b.vendor || b.destination || '').trim(),
      destination: String(b.destination || b.workshop || b.vendor || '').trim(),
      reason: String(b.reason || '').trim(),
      expectedReturn: b.expectedReturn || '',
      status: returned ? 'returned' : 'pending',
      returnDate: returned ? (b.returnDate || todayStr(0)) : '',
      returnGateNo: returned ? (gateNo || Number(b.returnGateNo) || null) : null,
      returnNote: String(b.returnNote || '').trim(),
      cost: num(b.cost), paid: !!b.paid,
      storeItem: String(b.storeItem || '').trim(),
      photo: typeof b.photo === 'string' && b.photo.length < 8e6 ? b.photo : null,
      adjusted: !!b.adjusted, note: String(b.note || '') };
  }
  if (mod === 'udhaar') {
    // Udhaar register: who took what (thing or money), when back.
    if (!dateOk) return 'date must be YYYY-MM-DD';
    const person = String(b.person || b.party || '').trim();
    if (!person) return 'person required';
    const kind = b.kind === 'money' ? 'money' : 'thing';
    if (kind === 'thing' && !String(b.item || '').trim())
      return 'item required';
    if (kind === 'money' && !(num(b.amount) > 0))
      return 'amount must be > 0';
    if (b.expectedReturn && !DATE_RE.test(b.expectedReturn))
      return 'expectedReturn must be YYYY-MM-DD';
    if (b.returnDate && !DATE_RE.test(b.returnDate))
      return 'returnDate must be YYYY-MM-DD';
    const gateNo = b.gateNo ? Number(b.gateNo) : null;
    if (gateNo !== null && !(gateNo > 0)) return 'gateNo must be > 0';
    const returned = b.status === 'returned' || !!b.returnDate;
    if (returned && b.returnGateNo && gateNo &&
        Number(b.returnGateNo) !== gateNo)
      return 'return gate must match out gate number';
    return { date: b.date, gateNo, person, party: person,
      mobile: String(b.mobile || '').trim(), kind,
      item: String(b.item || '').trim(),
      qty: kind === 'thing' ? (num(b.qty) || 1) : 0,
      amount: kind === 'money' ? num(b.amount) : num(b.amount),
      takenBy: String(b.takenBy || '').trim(),
      destination: String(b.destination || '').trim(),
      expectedReturn: b.expectedReturn || '',
      status: returned ? 'returned' : 'pending',
      returnDate: returned ? (b.returnDate || todayStr(0)) : '',
      returnGateNo: returned ? (gateNo || Number(b.returnGateNo) || null) : null,
      returnNote: String(b.returnNote || '').trim(),
      photo: typeof b.photo === 'string' && b.photo.length < 8e6 ? b.photo : null,
      note: String(b.note || '') };
  }
  if (mod === 'labourers') {
    if (!String(b.name || '').trim()) return 'name required';
    return { name: String(b.name).trim(), contractor: String(b.contractor || ''),
      contractorId: b.contractorId ? Number(b.contractorId) : null,
      phone: String(b.phone || ''), rate: num(b.rate),
      workType: WORK_TYPES.includes(b.workType) ? b.workType : 'other',
      username: String(b.username || '') };
  }
  if (mod === 'labour') {
    if (!dateOk) return 'date must be YYYY-MM-DD';
    if (!String(b.labourer || '').trim() && !b.labourerId) return 'labourer required';
    const qty = num(b.qty), rate = num(b.rate);
    const amount = b.amount === undefined || b.amount === '' ? qty * rate : num(b.amount);
    const wage = b.wage === undefined || b.wage === '' ? amount : num(b.wage);
    if (!(wage >= 0) || !(num(b.advance) >= 0)) return 'wage/advance must be >= 0';
    return { date: b.date, labourer: String(b.labourer || '').trim(),
      labourerId: b.labourerId ? Number(b.labourerId) : null,
      contractor: String(b.contractor || ''), present: b.present !== false && b.present !== 'false',
      wage, advance: num(b.advance),
      workType: WORK_TYPES.includes(b.workType) ? b.workType : 'other',
      qty, rate, amount };
  }
  if (mod === 'kitchenitems') {
    if (!String(b.name || '').trim()) return 'name required';
    return { name: String(b.name).trim(), unit: String(b.unit || 'کلو') };
  }
  if (mod === 'kitchen') {
    if (!dateOk) return 'date must be YYYY-MM-DD';
    if (!['ration','expense','meal'].includes(b.kind)) return 'kind must be ration|expense|meal';
    if (!String(b.item || '').trim()) return 'item required';
    if (!(num(b.amount) >= 0) || !(num(b.qty) >= 0) || !(num(b.meals) >= 0))
      return 'qty/amount/meals must be >= 0';
    return { date: b.date, item: String(b.item).trim(), kind: b.kind, qty: num(b.qty),
      amount: num(b.amount), meals: num(b.meals), note: String(b.note || '') };
  }
  if (mod === 'maintenance') {
    if (!dateOk) return 'date must be YYYY-MM-DD';
    if (!String(b.problem || '').trim()) return 'problem required';
    if (!['pending','in_progress','done'].includes(b.status || 'pending')) return 'status invalid';
    if (!(num(b.cost) >= 0)) return 'cost must be >= 0';
    return { date: b.date, location: String(b.location || ''),
      problem: String(b.problem).trim(), status: b.status || 'pending',
      assignedTo: String(b.assignedTo || ''), cost: num(b.cost),
      parts: String(b.parts || ''), note: String(b.note || '') };
  }
  if (mod === 'boriworkers') {
    if (!String(b.name || '').trim()) return 'name required';
    return { name: String(b.name).trim(), group: String(b.group || ''),
      rate: num(b.rate), username: String(b.username || '') };
  }
  if (mod === 'bori') {
    if (!dateOk) return 'date must be YYYY-MM-DD';
    if (!String(b.worker || '').trim() && !b.workerId) return 'worker required';
    const qty = num(b.qty), rate = num(b.rate);
    if (!(qty >= 0) || !(rate >= 0)) return 'qty/rate must be >= 0';
    const amount = b.amount === undefined || b.amount === '' ? qty * rate : num(b.amount);
    return { date: b.date, worker: String(b.worker || '').trim(),
      workerId: b.workerId ? Number(b.workerId) : null, qty, rate, amount,
      note: String(b.note || '') };
  }
  if (mod === 'contacts') {
    if (!String(b.name || '').trim()) return 'name required';
    const mobile = String(b.mobile || b.phone || '').trim();
    if (!mobile) return 'mobile required';
    if (mobile.replace(/[^0-9]/g, '').length < 7) return 'mobile number invalid';
    return { name: String(b.name).trim(), mobile,
      department: String(b.department || b.role || '').trim(),
      note: String(b.note || ''),
      createdBy: String(b.createdBy || ''), createdAt: b.createdAt || nowISO() };
  }
  if (mod === 'galleryfolders') {
    if (!String(b.name || '').trim()) return 'folder name required';
    return { name: String(b.name).trim(), note: String(b.note || ''),
      createdBy: String(b.createdBy || ''), createdAt: b.createdAt || nowISO() };
  }
  if (mod === 'gallery') {
    if (!b.folderId) return 'folderId required';
    const img = typeof b.image === 'string' ? b.image : '';
    if (!img) return 'image required';
    if (img.length >= 8e6) return 'image too large (max ~6 MB)';
    if (b.date && !DATE_RE.test(b.date)) return 'date must be YYYY-MM-DD';
    return { folderId: Number(b.folderId), title: String(b.title || '').trim(),
      note: String(b.note || ''), date: b.date || todayStr(0), image: img,
      createdBy: String(b.createdBy || ''), createdAt: b.createdAt || nowISO() };
  }
  if (mod === 'khatagates' || mod === 'khatapayments') {
    const type = khataType(b.type);
    if (!khataKnown(type)) return 'type must be ' +
      [...Object.keys(KHATA_PERM),
        ...appConfig().dashboard.custom.filter(x => x.kind === 'khata')
          .map(x => x.id)].join('|');
    const date = b.date || todayStr(0);
    if (!DATE_RE.test(date)) return 'date must be YYYY-MM-DD';
    // Misc khata (متفرق سامان) is factory goods only — no contractor,
    // no labour work, no contractor payments (those live in labour /
    // bardana / daily mazdoori). Gate pass numbers run in one sequence.
    const isMisc = khataGoodsOnly(type); // misc + goods-only custom
    if (isMisc && type !== 'kitchen' && mod === 'khatapayments')
      return 'misc khata has no contractor payments';
    const contractorId = isMisc ? null
      : (b.contractorId ? Number(b.contractorId) : null);
    const contractor = isMisc ? '' : String(b.contractor || '').trim();
    if (!isMisc && !contractorId && !contractor) return 'contractor required';
    const base = { type, date, contractorId, contractor,
      mobile: isMisc ? '' : String(b.mobile || b.phone || '').trim(),
      khataKey: isMisc ? type
        : contractorId ? 'id:' + contractorId : 'name:' + contractor.toLowerCase(),
      note: String(b.note || '') };
    if (mod === 'khatapayments') {
      if (!(num(b.amount) >= 0)) return 'amount must be >= 0';
      // fix60: advance/demand taken vs normal payment (old rows = payment)
      const kind = ['advance','demand'].includes(b.kind) ? 'advance'
        : b.kind === 'extra' ? 'extra' : 'payment';
      return { ...base, amount: num(b.amount), kind,
        method: String(b.method || 'cash') };
    }
    const list = Array.isArray(b.items) ? b.items : [];
    const outItems = [];
    for (const it of list) {
      const name = String((it && it.name) || '').trim();
      if (!name) continue;
      const qty = num(it.qty), rate = num(it.rate);
      if (!(qty >= 0) || !(rate >= 0)) return 'item qty/rate must be >= 0';
      const amount = it.amount === undefined || it.amount === '' || it.amount === null
        ? round3(qty * rate) : num(it.amount);
      if (!(amount >= 0)) return 'item amount must be >= 0';
      const category = ['paddy','rice'].includes(it.category)
        ? it.category : itemCategory(it);
      const packSizeKg = it.packSizeKg === undefined || it.packSizeKg === ''
        || it.packSizeKg === null ? null : num(it.packSizeKg);
      if (packSizeKg !== null && !(packSizeKg > 0))
        return 'packSizeKg must be > 0';
      outItems.push({ name, qty, unit: String(it.unit || ''), rate, amount,
        category, work: String(it.work || '').trim(),
        grade: String(it.grade || '').trim(), packSizeKg,
        variety: String(it.variety || '').trim(),
        riceType: String(it.riceType || '').trim(),
        bardanaType: String(it.bardanaType || '').trim(),
        // petrol: vehicle + parchi; bardana arrival: brand/size/picture
        vehicle: String(it.vehicle || '').trim(),
        party: String(it.party || '').trim(),
        parchiNo: String(it.parchiNo || '').trim(),
        brand: String(it.brand || '').trim(),
        sizeKg: it.sizeKg === undefined || it.sizeKg === '' ||
          it.sizeKg === null ? null : num(it.sizeKg),
        note: String(it.note || '').trim(),
        image: typeof it.image === 'string' && it.image.length < 2e6
          ? it.image : '' });
    }
    if (isMisc && !outItems.length) return 'khata items required';
    const dateRows = [];
    for (const dr of (isMisc ? [] : (Array.isArray(b.dateRows) ? b.dateRows : []))) {
      if (!dr || !DATE_RE.test(dr.date || '')) return 'dateRows date must be YYYY-MM-DD';
      const workers = num(dr.workers), rate = num(dr.rate);
      if (!(workers >= 0) || !(rate >= 0)) return 'dateRows workers/rate must be >= 0';
      const amount = dr.amount === undefined || dr.amount === '' || dr.amount === null
        ? round3(workers * rate) : num(dr.amount);
      dateRows.push({ date: dr.date, workers, rate, amount });
    }
    const total = round3(outItems.reduce((a, i) => a + i.amount, 0) +
      dateRows.reduce((a, i) => a + i.amount, 0));
    // fix60: one bill/gate may cover one day or many dates (3-4 din)
    const dateFrom = b.dateFrom || (dateRows.length ? dateRows.map(r=>r.date).sort()[0] : date);
    const dateTo = b.dateTo || (dateRows.length ? dateRows.map(r=>r.date).sort().slice(-1)[0] : date);
    if (!DATE_RE.test(dateFrom) || !DATE_RE.test(dateTo) || dateTo < dateFrom)
      return 'bill dateFrom/dateTo invalid';
    return { ...base, gateNo: b.gateNo ? Number(b.gateNo) : null,
      dateFrom, dateTo,
      billOk: b.billOk === true, billOkAt: b.billOkAt || null,
      billOkBy: String(b.billOkBy || ''),
      items: outItems, dateRows, total,
      image: typeof b.image === 'string' && b.image.length < 8e6 ? b.image : null };
  }
  if (mod === 'staff') {
    if (!String(b.name || '').trim()) return 'name required';
    if (!(num(b.monthlySalary) >= 0)) return 'monthlySalary must be >= 0';
    return { name: String(b.name).trim(), role: String(b.role || '').trim(),
      mobile: String(b.mobile || b.phone || '').trim(),
      monthlySalary: num(b.monthlySalary), note: String(b.note || '') };
  }
  if (mod === 'staffsalary') {
    const date = b.date || todayStr(0);
    if (!DATE_RE.test(date)) return 'date must be YYYY-MM-DD';
    if (!b.staffId && !String(b.staff || '').trim()) return 'staffId required';
    if (!['advance','payment'].includes(b.kind)) return 'kind must be advance|payment';
    if (!(num(b.amount) >= 0) || !(num(b.advanceDeducted) >= 0))
      return 'amount/advanceDeducted must be >= 0';
    return { date, staffId: b.staffId ? Number(b.staffId) : null,
      staff: String(b.staff || '').trim(), kind: b.kind, amount: num(b.amount),
      advanceDeducted: num(b.advanceDeducted), note: String(b.note || '') };
  }
  if (mod === 'kanta') {
    const date = b.date || todayStr(0);
    if (!DATE_RE.test(date)) return 'date must be YYYY-MM-DD';
    if (!['in','out'].includes(b.direction || 'in'))
      return 'direction must be in|out';
    const vehicle = String(b.vehicle || '').trim();
    if (!vehicle) return 'vehicle required';
    const party = String(b.party || '').trim();
    if (!party) return 'party required';
    const variety = String(b.variety || '').trim();
    const product = String(b.product || b.goods || '').trim() || variety;
    if (!product) return 'product/variety required';
    if (b.category && !STOCK_CATS.includes(b.category))
      return 'category must be paddy|rice|byproduct|other';
    const first = num(b.firstWeightKg ?? b.firstWeight);
    if (!(first > 0)) return 'firstWeightKg must be > 0';
    const hasSecond = !(b.secondWeightKg === undefined ||
      b.secondWeightKg === '' || b.secondWeightKg === null) ||
      !(b.secondWeight === undefined || b.secondWeight === '' ||
        b.secondWeight === null);
    const second = hasSecond ? num(b.secondWeightKg ?? b.secondWeight) : null;
    if (second !== null && !(second >= 0))
      return 'secondWeightKg must be >= 0';
    const kgPerMaund = [37.324, 40].includes(Number(b.kgPerMaund))
      ? Number(b.kgPerMaund) : 37.324;
    const driverWith = b.driverWith === true || b.driverWith === 'true' ||
      b.withDriver === true || b.withDriver === 'true';
    const driverWeightKg = driverWith ? num(b.driverWeightKg ?? b.driverWeight) : 0;
    if (!(driverWeightKg >= 0)) return 'driverWeightKg must be >= 0';
    const grossNet = second === null ? null : Math.abs(first - second);
    if (grossNet !== null && driverWeightKg > grossNet)
      return 'driverWeightKg exceeds net weight';
    const net = grossNet === null ? null : round3(grossNet - driverWeightKg);
    const bags = num(b.bags ?? b.qty);
    if (!(bags >= 0)) return 'bags must be >= 0';
    return { date, time: String(b.time || '').slice(0, 20),
      secondDate: b.secondDate && DATE_RE.test(b.secondDate) ? b.secondDate : null,
      secondTime: String(b.secondTime || '').slice(0, 20),
      direction: b.direction || 'in', vehicle, party,
      productCode: String(b.productCode || b.code || '').trim().slice(0, 40),
      partyCode: String(b.partyCode || '').trim().slice(0, 40),
      driverWith, driverWeightKg: round3(driverWeightKg),
      operator: String(b.operator || '').trim().slice(0, 80),
      partyNumber: partyNumberOf(b), product, variety,
      category: b.category || 'paddy', bags,
      bagSizeKg: b.bagSizeKg ? num(b.bagSizeKg) : null,
      firstWeightKg: round3(first),
      secondWeightKg: second === null ? null : round3(second),
      netWeightKg: net, kgPerMaund,
      maund: net === null ? null : round3(net / kgPerMaund),
      location: b.location ? normLocation(b.location) : null,
      chhataNumber: normLocation(b.location)==='shed' ? normChhata(b.chhataNumber) : null,
      clientId: String(b.clientId || '').slice(0, 80),
      note: String(b.note || '') };
  }
  if (mod === 'packing') {
    const date = b.date || todayStr(0);
    if (!DATE_RE.test(date)) return 'date must be YYYY-MM-DD';
    const bags = num(b.bags ?? b.qty);
    if (!(bags >= 0)) return 'bags must be >= 0';
    const customSize = b.customSize === undefined || b.customSize === '' || b.customSize === null
      ? null : num(b.customSize);
    const sizeKg = customSize ?? (b.sizeKg === undefined || b.sizeKg === '' || b.sizeKg === null
      ? null : num(b.sizeKg));
    if (sizeKg !== null && !(sizeKg > 0)) return 'sizeKg must be > 0';
    const totalKg = b.totalKg === undefined || b.totalKg === '' || b.totalKg === null
      ? (sizeKg ? round3(bags * sizeKg) : 0) : num(b.totalKg);
    if (!(totalKg >= 0)) return 'totalKg must be >= 0';
    return { date, variety: String(b.variety || '').trim(),
      riceType: String(b.riceType || '').trim(), grade: String(b.grade || '').trim(),
      sizeKg, customSize, bags, totalKg, totalMaund: maundOf(totalKg),
      bardanaType: String(b.bardanaType || '').trim(),
      brand: String(b.brand || '').trim(), bagName: String(b.bagName || b.brand || '').trim(),
      contractorId: b.contractorId ? Number(b.contractorId) : null,
      contractor: String(b.contractor || '').trim(),
      // Khan Mahmood bharai rate (per bag); 0 = use grade preset rate.
      labourRate: num(b.labourRate), packingRate: num(b.packingRate),
      sourceKhataGateId: b.sourceKhataGateId ? Number(b.sourceKhataGateId) : null,
      crushingId: b.crushingId ? Number(b.crushingId) : null,
      outputKind: ['rice','kachra'].includes(b.outputKind) ? b.outputKind : null,
      gateNo: b.gateNo ? Number(b.gateNo) : null,
      location: String(b.location || 'godam').trim().slice(0, 60),
      chhataNumber: normChhata(b.chhataNumber ?? b.chhattaNo),
      bagName: String(b.bagName || b.brand || '').trim().slice(0, 80),
      image: typeof b.image === 'string' && b.image.length < 8e6 ? b.image : null,
      note: String(b.note || '') };
  }
  if (mod === 'trainer') {
    const date = b.date || todayStr(0);
    if (!DATE_RE.test(date)) return 'date must be YYYY-MM-DD';
    const variety = String(b.variety || b.name || '').trim();
    if (!variety) return 'variety/name required';
    const info = String(b.info || '').trim();
    if (!info && !b.photo) return 'info required';
    return { date, kind: ['variety','rice','paddy','bag','other'].includes(b.kind) ? b.kind : 'variety',
      variety, name: variety, info, note: String(b.note || ''),
      photo: typeof b.photo === 'string' && b.photo.length < 8e6 ? b.photo : null };
  }
  if (mod === 'officedocs') return cleanOfficeDoc(b);
  return 'unknown module';
}

// ---------- scoping (own-data isolation) ----------
const PERM_OF = { accountdefs:'accounts', storeitems:'store', labourers:'labour',
  kitchenitems:'kitchen', boriworkers:'bori', varieties:'stock',
  galleryfolders:'gallery', staff:'attendance', staffsalary:'attendance',
  officedocs:'accounts', trainer:'lab', stocklocations:'stock',
  requests:'work', stockmoves:'stock' };
// Permission module for a khata row/body (type decides), else generic map.
const khataPermOf = row => KHATA_PERM[khataType(row && row.type)] ||
  (customBox(row && row.type) ? customBox(row.type).perm : 'misc');
const canAnyKhata = (user, action = 'view') =>
  [...Object.values(KHATA_PERM),
    ...appConfig().dashboard.custom.filter(x => x.kind === 'khata')
      .map(x => x.perm)].some(m => can(user, m, action));
// Salary fields never leave the server for non-admins.
const stripRow = (user, mod, r) => {
  if (isAdmin(user)) return r;
  if (mod === 'staff') { const { monthlySalary, ...rest } = r; return rest; }
  if (mod === 'staffsalary') { const { amount, advanceDeducted, ...rest } = r; return rest; }
  return r;
};
const permModule = mod => PERM_OF[mod] || mod;
function scopeRows(user, mod, rows) {
  if (isAdmin(user)) return rows;
  // Gatekeeper/guard see their own gate entries; owners/admin see the
  // whole register when gate view is ticked for them.
  if (mod === 'gate' && ['gatekeeper','guard'].includes(user.role))
    return rows.filter(r => r.createdBy === user.username);
  if (user.role === 'contractor') {
    if (['work','bills','payments','requests'].includes(mod))
      return rows.filter(r => r.contractor === user.name ||
        (user.linked_id && r.contractorId === user.linked_id));
    if (mod === 'labour') return rows.filter(r => r.contractor === user.name);
    if (mod === 'labourers') return rows.filter(r => r.contractor === user.name ||
      (user.linked_id && r.contractorId === user.linked_id));
    if (mod === 'contractors') return rows.filter(r => r.name === user.name ||
      (user.linked_id && (r.id === user.linked_id || r.parentId === user.linked_id)));
  }
  if (user.role === 'labour') {
    if (mod === 'labour') return rows.filter(r => r.labourer === user.name ||
      (user.linked_id && r.labourerId === user.linked_id));
    if (mod === 'labourers') return rows.filter(r => r.name === user.name ||
      (user.linked_id && r.id === user.linked_id));
  }
  if (user.role === 'bori') {
    if (mod === 'bori') return rows.filter(r => r.worker === user.name ||
      (user.linked_id && r.workerId === user.linked_id));
    if (['bills','payments'].includes(mod)) return rows.filter(r => r.contractor === user.name);
    if (mod === 'boriworkers') return rows.filter(r => r.name === user.name ||
      (user.linked_id && r.id === user.linked_id));
  }
  if (['worker','staff','labour','bori'].includes(user.role)) {
    // Own dashboard only: a worker never sees another person's
    // staff record, salary rows or attendance.
    if (mod === 'staff')
      return rows.filter(r => r.name === user.name ||
        (user.linked_type === 'staff' && user.linked_id &&
          r.id === user.linked_id));
    if (mod === 'staffsalary')
      return rows.filter(r => r.staff === user.name ||
        (user.linked_type === 'staff' && user.linked_id &&
          r.staffId === user.linked_id));
    if (mod === 'attendance')
      return rows.filter(r => r.person === user.name ||
        (user.linked_type === 'staff' && user.linked_id &&
          r.staffId === user.linked_id));
  }
  if (['khatagates','khatapayments'].includes(mod)) {
    // Only khata types this user may view; contractor/bori/labour own only.
    let out = rows.filter(r => can(user, khataPermOf(r)));
    if (['contractor','bori','labour'].includes(user.role))
      // Misc is goods only (no contractor): visible only via its tick.
      out = out.filter(r => khataGoodsOnly(khataType(r.type)) ||
        r.contractor === user.name ||
        (user.linked_id && r.contractorId === user.linked_id));
    return out;
  }
  return rows;
}
function ownShares(user) {
  return items('workshares').filter(s =>
    s.person === user.name ||
    (user.linked_id && s.personId === user.linked_id &&
     ((user.role === 'contractor' && s.personType === 'contractor') ||
      (user.role === 'labour' && s.personType === 'labour'))));
}

// ---------- khata gates / staff salary / owner dashboard ----------
const khataKeyOf = r => r.khataKey || (r.contractorId ? 'id:' + r.contractorId
  : 'name:' + String(r.contractor || '').toLowerCase());
// Next continuous gate number per type + contractor (never resets daily,
// never reuses a deleted number: meta counter like the main gate).
function nextKhataGateNo(type, key) {
  const metaKey = 'khata_seq_' + type + '_' + key;
  const row = db.prepare('SELECT v FROM meta WHERE k=?').get(metaKey);
  const counter = row ? Number(row.v) || 0 : 0;
  const maxExisting = items('khatagates')
    .filter(g => khataType(g.type) === type &&
      (khataGoodsOnly(type) || khataKeyOf(g) === key))
    .reduce((m, g) => Math.max(m, +g.gateNo || 0), 0);
  return Math.max(counter, maxExisting) + 1;
}
function claimKhataGateNo(type, key) {
  const n = nextKhataGateNo(type, key);
  db.prepare('INSERT INTO meta(k,v) VALUES(?,?) ON CONFLICT(k) DO UPDATE SET v=excluded.v')
    .run('khata_seq_' + type + '_' + key, String(n));
  return n;
}
function khataSummary(user, type, contractorId) {
  let gates = scopeRows(user, 'khatagates', items('khatagates'))
    .filter(g => khataType(g.type) === type);
  let pays = khataGoodsOnly(type) && type !== 'kitchen' ? [] // goods only
    : scopeRows(user, 'khatapayments', items('khatapayments'))
      .filter(g => khataType(g.type) === type);
  if (contractorId) {
    gates = gates.filter(g => g.contractorId === Number(contractorId));
    pays = pays.filter(g => g.contractorId === Number(contractorId));
  }
  const total = round3(gates.reduce((a, g) => a + (+g.total || 0), 0));
  const paid = round3(pays.reduce((a, g) => a + (+g.amount || 0), 0));
  // fix60: advance/demand taken, work done till now, date-wise work
  const advance = round3(pays.filter(p => p.kind === 'advance')
    .reduce((a, p) => a + (+p.amount || 0), 0));
  const perDateMap = {};
  for (const g of gates) {
    const rows = (g.dateRows && g.dateRows.length)
      ? g.dateRows.map(r => ({ date: r.date, amount: +r.amount || 0 }))
      : [{ date: g.date, amount: +g.total || 0 }];
    for (const r of rows) {
      perDateMap[r.date] = perDateMap[r.date] ||
        { date: r.date, total: 0, gates: [] };
      perDateMap[r.date].total = round3(perDateMap[r.date].total + r.amount);
      if (!perDateMap[r.date].gates.includes(g.gateNo))
        perDateMap[r.date].gates.push(g.gateNo);
    }
  }
  const perDate = Object.values(perDateMap)
    .sort((a, b) => String(b.date).localeCompare(String(a.date)));
  const bills = gates.map(g => ({ id: g.id, gateNo: g.gateNo ?? null,
    date: g.date, dateFrom: g.dateFrom || g.date, dateTo: g.dateTo || g.date,
    contractor: g.contractor || '', contractorId: g.contractorId ?? null,
    total: +g.total || 0, billOk: g.billOk === true,
    billOkAt: g.billOkAt || null }))
    .sort((a, b) => String(b.date).localeCompare(String(a.date)) ||
      (+b.gateNo || 0) - (+a.gateNo || 0));
  const perItemMap = {};
  for (const g of gates) for (const it of (g.items || [])) {
    const k = it.name + '|' + (it.unit || '');
    perItemMap[k] = perItemMap[k] || { name: it.name, unit: it.unit || '',
      qty: 0, amount: 0, count: 0 };
    perItemMap[k].qty = round3(perItemMap[k].qty + (+it.qty || 0));
    perItemMap[k].amount = round3(perItemMap[k].amount + (+it.amount || 0));
    perItemMap[k].count++;
  }
  const keys = khataGoodsOnly(type) ? []
    : [...new Set([...gates, ...pays].map(khataKeyOf))];
  const perContractor = keys.map(key => {
    const gs = gates.filter(g => khataKeyOf(g) === key);
    const ps = pays.filter(g => khataKeyOf(g) === key);
    const t = round3(gs.reduce((a, g) => a + (+g.total || 0), 0));
    const pd = round3(ps.reduce((a, g) => a + (+g.amount || 0), 0));
    const ref = gs[0] || ps[0] || {};
    return { contractorId: ref.contractorId ?? null,
      contractor: ref.contractor || '', mobile: ref.mobile || '',
      gates: gs.length, total: t, workTotal: t, paid: pd,
      advance: round3(ps.filter(p => p.kind === 'advance')
        .reduce((a, p) => a + (+p.amount || 0), 0)),
      extra: round3(Math.max(pd - t, 0)), baqaya: round3(Math.max(t - pd, 0)),
      nextGateNo: nextKhataGateNo(type, key) };
  }).sort((a, b) => b.baqaya - a.baqaya);
  // Paddy vs rice labour split (Khan Mahmood): separate subtotals,
  // work-wise / grade-wise / packing-size-wise, grand total overall.
  let labourSplit = null;
  if (type === 'labour') {
    labourSplit = { paddy: { total: 0, perWork: {} },
      rice: { total: 0, perGrade: {}, perPacking: {} },
      presets: { paddyWorkTypes: appConfig().lists.paddyWork,
        riceGrades: appConfig().lists.riceGrades,
        ricePackSizes: appConfig().lists.packSizes } };
    const bump = (map, k, it) => { map[k] = map[k] || { name: k, qty: 0, amount: 0 };
      map[k].qty = round3(map[k].qty + (+it.qty || 0));
      map[k].amount = round3(map[k].amount + (+it.amount || 0)); };
    for (const g of gates) for (const it of (g.items || [])) {
      if (itemCategory(it) === 'rice') {
        labourSplit.rice.total = round3(labourSplit.rice.total + (+it.amount || 0));
        if (it.work === 'پیکنگ' || it.packSizeKg)
          bump(labourSplit.rice.perPacking,
            (it.packSizeKg || '?') + ' کلو' +
            (it.bardanaType ? ' — ' + it.bardanaType : ''), it);
        else bump(labourSplit.rice.perGrade, it.grade || it.name, it);
      } else {
        labourSplit.paddy.total = round3(labourSplit.paddy.total + (+it.amount || 0));
        bump(labourSplit.paddy.perWork, it.work || it.name, it);
      }
    }
    labourSplit.paddy.perWork = Object.values(labourSplit.paddy.perWork);
    labourSplit.rice.perGrade = Object.values(labourSplit.rice.perGrade);
    labourSplit.rice.perPacking = Object.values(labourSplit.rice.perPacking);
  }
  // Petrol: litres + amount, vehicle-wise totals.
  let petrol = null;
  if (type === 'petrol') {
    petrol = { totalLitres: 0, byVehicle: {} };
    for (const g of gates) for (const it of (g.items || [])) {
      petrol.totalLitres = round3(petrol.totalLitres + (+it.qty || 0));
      const v = it.vehicle || g.vehicle || '—';
      petrol.byVehicle[v] = petrol.byVehicle[v] ||
        { vehicle: v, litres: 0, amount: 0, count: 0 };
      petrol.byVehicle[v].litres = round3(petrol.byVehicle[v].litres + (+it.qty || 0));
      petrol.byVehicle[v].amount = round3(petrol.byVehicle[v].amount + (+it.amount || 0));
      petrol.byVehicle[v].count++;
    }
    petrol.byVehicle = Object.values(petrol.byVehicle)
      .sort((a, b) => b.litres - a.litres);
  }
  // Bardana arrival stock: size -> brand/type arrived, used in packing,
  // remaining. Packing entries deduct by size+brand automatically.
  let bardanaStock = null;
  let bardanaBySize = null;
  if (type === 'bardanaArrival') {
    const map = {};
    const keyOf = (size, brand, btype) =>
      [size || '', brand || '', btype || ''].join('|');
    for (const g of gates) for (const it of (g.items || [])) {
      const k = keyOf(it.sizeKg, it.brand, it.bardanaType);
      map[k] = map[k] || { sizeKg: it.sizeKg ?? null, brand: it.brand || '', name: it.name || it.brand || '',
        bardanaType: it.bardanaType || '', arrived: 0, used: 0,
        remaining: 0, amount: 0, image: '' };
      map[k].arrived = round3(map[k].arrived + (+it.qty || 0));
      map[k].amount = round3(map[k].amount + (+it.amount || 0));
      if (it.image) map[k].image = it.image;
    }
    // Purana bardana: repair khata completed qty auto-adds to stock.
    for (const g of items('khatagates')
        .filter(x => khataType(x.type) === 'bardana'))
      for (const it of (g.items || [])) {
        const k = keyOf(it.sizeKg, it.brand, it.bardanaType || it.name);
        map[k] = map[k] || { sizeKg: it.sizeKg ?? null,
          brand: it.brand || '', bardanaType: it.bardanaType || it.name || '',
          arrived: 0, used: 0, remaining: 0, amount: 0, image: '',
          repaired: 0, nikasi: 0 };
        map[k].repaired = round3((map[k].repaired || 0) + (+it.qty || 0));
      }
    // Khali bori nikasi gates auto-deduct from main bardana stock.
    for (const g of items('khatagates')
        .filter(x => khataType(x.type) === 'bardanaNikasi'))
      for (const it of (g.items || [])) {
        const k = keyOf(it.sizeKg, it.brand, it.bardanaType || it.name);
        map[k] = map[k] || { sizeKg: it.sizeKg ?? null,
          brand: it.brand || '', bardanaType: it.bardanaType || it.name || '',
          arrived: 0, used: 0, remaining: 0, amount: 0, image: '',
          repaired: 0, nikasi: 0 };
        map[k].nikasi = round3((map[k].nikasi || 0) + (+it.qty || 0));
      }
    for (const pk of items('packing')) {
      const bags = +pk.bags || 0; if (!(bags > 0)) continue;
      // match same size+brand (any type), else same size
      let row = Object.values(map).find(r =>
        String(r.sizeKg) === String(pk.sizeKg ?? pk.packSizeKg ?? '') &&
        ((r.brand || '') === (pk.brand || '') || (pk.bagName && (r.name || r.brand || '') === pk.bagName)));
      if (!row) row = Object.values(map).find(r =>
        String(r.sizeKg) === String(pk.sizeKg ?? pk.packSizeKg ?? ''));
      if (row) row.used = round3(row.used + bags);
    }
    for (const r of Object.values(map)) {
      r.repaired = r.repaired || 0; r.nikasi = r.nikasi || 0;
      // baqi = naya aya + marammat shuda - nikasi - packing mein laga
      r.remaining = round3(r.arrived + r.repaired - r.nikasi - r.used);
    }
    for (const r of Object.values(map)) r.usedDetail = items('packing')
      .filter(pk => (+pk.bags || 0) > 0 &&
        String(pk.sizeKg ?? pk.packSizeKg ?? '') === String(r.sizeKg ?? '') &&
        ((r.brand || '') === (pk.brand || '') || !r.brand ||
         (pk.bagName && (r.name || r.brand || '') === pk.bagName)))
      .map(pk => ({ date: pk.date, variety: pk.variety || '',
        riceType: pk.riceType || '', bags: pk.bags, sizeKg: pk.sizeKg ?? null,
        brand: pk.brand || pk.bagName || '', bardanaType: pk.bardanaType || '',
        gateNo: pk.gateNo ?? null, chhataNumber: pk.chhataNumber ?? null,
        note: 'پیکنگ میں گیا اس لیے باردانہ اسٹاک سے گھٹا' }))
      .sort((a, b) => String(b.date).localeCompare(String(a.date)));
    bardanaStock = Object.values(map).sort((a, b) =>
      (+a.sizeKg || 0) - (+b.sizeKg || 0) ||
      String(a.brand).localeCompare(String(b.brand)));
    // fix67: total per bag size (25 / 50 plastic / 100 bori / custom)
    const bySize = {};
    for (const r of bardanaStock) {
      const k = String(r.sizeKg ?? '');
      bySize[k] = bySize[k] || { sizeKg: r.sizeKg ?? null, arrived: 0, used: 0, remaining: 0 };
      bySize[k].arrived = round3(bySize[k].arrived + r.arrived);
      bySize[k].used = round3(bySize[k].used + r.used);
      bySize[k].remaining = round3(bySize[k].remaining + r.remaining);
    }
    bardanaBySize = Object.values(bySize).sort((a,b)=>(+a.sizeKg||0)-(+b.sizeKg||0));
  }
  const singleKey = khataGoodsOnly(type) ? type
    : contractorId ? 'id:' + Number(contractorId)
    : (keys.length === 1 ? keys[0] : null);
  return { type, gates: gates.length, total, workTotal: total, paid,
    advance, demand: advance, perDate, bills,
    extra: khataGoodsOnly(type) ? 0 : round3(Math.max(paid - total, 0)),
    baqaya: khataGoodsOnly(type) ? 0 : round3(Math.max(total - paid, 0)),
    nextGateNo: singleKey ? nextKhataGateNo(type, singleKey)
      : gates.reduce((m, g) => Math.max(m, +g.gateNo || 0), 0) + 1,
    perItem: Object.values(perItemMap).sort((a, b) => b.amount - a.amount),
    labourSplit, petrol, bardanaStock, bardanaBySize,
    perContractor };
}
function staffDetail(user, staffRow, month) {
  const att = items('attendance').filter(a =>
    (a.staffId && a.staffId === staffRow.id) || a.person === staffRow.name);
  const presentDates = [...new Set(att.filter(a =>
    ['present','arrival'].includes(a.kind) || a.status === 'present')
    .map(a => a.date))].sort();
  const chuttiDates = [...new Set(att.filter(a =>
    ['absent','leave'].includes(a.kind) || ['absent','leave'].includes(a.status))
    .map(a => a.date))].sort();
  const out = { staff: stripRow(user, 'staff', staffRow),
    hazri: presentDates.length, presentDates,
    chutti: chuttiDates.length, chuttiDates, month,
    attendance: att };
  const ownStaff = !isAdmin(user) && (staffRow.name === user.name ||
    (user.linked_type === 'staff' && user.linked_id &&
      staffRow.id === user.linked_id));
  const selfAllow = resolveLayout(user).self;
  if (isAdmin(user) || (ownStaff &&
      (selfAllow.salary || selfAllow.advance || selfAllow.baqaya))) {
    const entries = items('staffsalary').filter(e =>
      (e.staffId && e.staffId === staffRow.id) || e.staff === staffRow.name);
    const salary = +staffRow.monthlySalary || 0;
    const leavesThisMonth = chuttiDates.filter(d => d.startsWith(month)).length;
    const earnedThisMonth = round3(Math.max(0, salary / 30 * (30 - leavesThisMonth)));
    const advanceTotal = round3(entries.filter(e => e.kind === 'advance')
      .reduce((a, e) => a + (+e.amount || 0), 0));
    const deducted = round3(entries.reduce((a, e) => a + (+e.advanceDeducted || 0), 0));
    const remainingAdvance = round3(advanceTotal - deducted);
    const paidThisMonth = round3(entries.filter(e =>
      e.kind === 'payment' && (e.date || '').startsWith(month))
      .reduce((a, e) => a + (+e.amount || 0), 0));
    out.salary = { monthlySalary: salary, leavesThisMonth, earnedThisMonth,
      advanceTotal, deducted, remainingAdvance, paidThisMonth,
      payable: round3(earnedThisMonth - paidThisMonth - remainingAdvance),
      entries };
    if (!isAdmin(user)) { // admin toggles each own-money section
      if (!selfAllow.salary) { out.salary.monthlySalary = null;
        out.salary.earnedThisMonth = null; out.salary.paidThisMonth = null; }
      if (!selfAllow.advance) { out.salary.advanceTotal = null;
        out.salary.deducted = null; out.salary.remainingAdvance = null; }
      if (!selfAllow.baqaya) out.salary.payable = null;
      out.salary.entries = entries.filter(e =>
        e.kind === 'advance' ? selfAllow.advance : selfAllow.salary);
    }
  } else out.salary = null;
  return out;
}
// ---- my dashboard: every person's own dashboard (Shan 2026-12-16) ----
// Worker (e.g. مالی) sees own profile, hazriyan, chuttiyan, salary
// earned, advance, baqaya and own messages — each section only if
// admin allowed it for him (per-user layout, else per-role, else
// role default). Sections admin hid are absent from the response.
function ownStaffRow(user) {
  return items('staff').find(r =>
    (user.linked_type === 'staff' && user.linked_id &&
      r.id === user.linked_id) || r.name === user.name) || null;
}
function myDashboard(user, month) {
  const layout = resolveLayout(user);
  const allow = isAdmin(user)
    ? Object.fromEntries(SELF_KEYS.map(k => [k, true])) : layout.self;
  const staffRow = ownStaffRow(user);
  const out = { date: todayStr(0), month, layout,
    user: pubUser(user) };
  if (allow.profile) out.profile = { name: user.name,
    username: user.isSuper ? 'admin' : user.username, role: user.role,
    staffRole: staffRow ? (staffRow.role || '') : '',
    mobile: staffRow ? (staffRow.mobile || '') : '',
    department: staffRow ? (staffRow.department || '') : '' };
  const att = items('attendance').filter(a =>
    (staffRow && a.staffId === staffRow.id) || a.person === user.name ||
    (staffRow && a.person === staffRow.name));
  const presentDates = [...new Set(att.filter(a =>
    ['present','arrival'].includes(a.kind) || a.status === 'present')
    .map(a => a.date))].sort();
  const chuttiDates = [...new Set(att.filter(a =>
    ['absent','leave'].includes(a.kind) ||
    ['absent','leave'].includes(a.status)).map(a => a.date))].sort();
  if (allow.attendance) out.attendance = {
    hazri: presentDates.length,
    hazriThisMonth: presentDates.filter(d => d.startsWith(month)).length,
    presentDates: presentDates.slice(-62),
    today: att.filter(a => a.date === todayStr(0))
      .map(a => ({ kind: a.kind, status: a.status || '', time: a.time || '' })) };
  if (allow.leaves) out.leaves = { chutti: chuttiDates.length,
    chuttiThisMonth: chuttiDates.filter(d => d.startsWith(month)).length,
    chuttiDates: chuttiDates.slice(-62) };
  // Money: staff salary/advance/baqaya, else labour wage/advance,
  // else contractor khata total/paid/baqaya. Each toggle enforced.
  if (allow.salary || allow.advance || allow.baqaya) {
    const money = {};
    if (staffRow) {
      const d = staffDetail(user, staffRow, month).salary || {};
      if (allow.salary) { money.monthlySalary = d.monthlySalary ?? null;
        money.earnedThisMonth = d.earnedThisMonth ?? null;
        money.paidThisMonth = d.paidThisMonth ?? null; }
      if (allow.advance) { money.advanceTotal = d.advanceTotal ?? null;
        money.remainingAdvance = d.remainingAdvance ?? null; }
      if (allow.baqaya) money.baqaya = d.payable ?? null;
      money.entries = d.entries || [];
    } else if (user.role === 'labour' || user.role === 'bori') {
      const rows = scopeRows(user, user.role === 'bori' ? 'bori' : 'labour',
        items(user.role === 'bori' ? 'bori' : 'labour'));
      const earned = round3(rows.reduce((a, r) =>
        a + (+(r.amount ?? r.wage) || 0), 0));
      const advance = round3(rows.reduce((a, r) => a + (+r.advance || 0), 0));
      if (allow.salary) money.earnedTotal = earned;
      if (allow.advance) money.advanceTotal = advance;
      if (allow.baqaya) money.baqaya = round3(earned - advance);
    } else if (user.role === 'contractor') {
      const sum = khataSummary(user, 'labour', user.linked_id || null);
      const mine = (sum.perContractor || [])
        .find(c => c.contractor === user.name) || sum;
      if (allow.salary) money.earnedTotal = mine.total ?? sum.total;
      if (allow.advance) money.advanceTotal = mine.paid ?? sum.paid;
      if (allow.baqaya) { money.baqaya = mine.baqaya ?? sum.baqaya;
        money.extra = mine.extra ?? sum.extra; }
    }
    out.money = money;
  }
  if (allow.messages) {
    const mine = items('messages').filter(m =>
      m.from === user.username || m.to === user.username)
      .sort((a, b) => b.id - a.id);
    out.messages = { count: mine.length,
      unreadNotifications: db.prepare(
        'SELECT COUNT(*) c FROM notifications WHERE username=? AND is_read=0')
        .get(user.username).c,
      latest: mine.slice(0, 20).map(m => ({ id: m.id, from: m.from,
        fromName: m.fromName || '', to: m.to, toName: m.toName || '',
        kind: m.kind, text: m.text || '', date: m.date || '' })) };
  }
  return out;
}
// ---- rice grade stock + Khan Mahmood bharai auto-accounting ----
// Shan: variety/type run (e.g. سیلا چلایا) shows grade-wise output
// مین/B1/B2/B3/شارٹ گرین/نکو (+ admin-added grades) for EVERY
// variety/type. Bharai/packing entry adds grade stock AND Khan
// Mahmood's rice-labour amount; nikasi auto-deducts grade stock.
const GRADE_UR = { main: 'مین چاول', short: 'شارٹ گرین',
  discolor: 'داغی چاول', nakko: 'نکو' };
const gradeUr = g => GRADE_UR[g] || String(g || '').trim() || 'مین چاول';
const gradeRate = g => (appConfig().lists.riceGrades.find(x => x.name === gradeUr(g)) || {}).rate || 0;
function khanMahmood() {
  return items('contractors').find(c => c.name === 'خان محمود') || null;
}
// Packing/bharai -> Khan Mahmood labour khata gate (linked, resynced
// on edit, removed on delete). Skipped when packing came FROM khata.
function syncPackingLabour(user, pk) {
  const old = items('khatagates').find(g => g.sourcePackingId === pk.id);
  if (pk.sourceKhataGateId || !(pk.bags > 0)) {
    if (old) db.prepare('DELETE FROM items WHERE id=?').run(old.id);
    return null;
  }
  const khan = pk.contractorId
    ? itemById('contractors', pk.contractorId) : khanMahmood();
  if (!khan) return null;
  const grade = gradeUr(pk.grade);
  const rate = pk.labourRate > 0 ? pk.labourRate : gradeRate(pk.grade);
  const label = [pk.variety, pk.riceType === 'steam' ? 'اسٹیم'
    : pk.riceType === 'sela' ? 'سیلا' : pk.riceType].filter(Boolean).join(' ');
  const itemsOut = [{ name: `چاول بھرائی — ${grade}${label ? ' (' + label + ')' : ''}`,
    qty: pk.bags, unit: 'بوری', rate, amount: round3(pk.bags * rate),
    category: 'rice', work: 'بھرائی', grade, packSizeKg: pk.sizeKg || null,
    bardanaType: pk.bardanaType || '', variety: pk.variety || '',
    riceType: pk.riceType || '' }];
  if (pk.packingRate > 0) itemsOut.push({
    name: `چاول پیکنگ — ${grade}، ${pk.sizeKg || '?'} کلو`,
    qty: pk.bags, unit: 'بوری', rate: pk.packingRate,
    amount: round3(pk.bags * pk.packingRate), category: 'rice',
    work: 'پیکنگ', grade, packSizeKg: pk.sizeKg || null,
    bardanaType: pk.bardanaType || '', variety: pk.variety || '',
    riceType: pk.riceType || '' });
  const data = { type: 'labour', date: pk.date, contractorId: khan.id,
    contractor: khan.name, mobile: khan.phone || '',
    khataKey: 'id:' + khan.id, note: 'بھرائی/پیکنگ سے خودکار',
    gateNo: old ? old.gateNo : claimKhataGateNo('labour', 'id:' + khan.id),
    items: itemsOut, dateRows: [],
    total: round3(itemsOut.reduce((a, i) => a + i.amount, 0)),
    image: null, sourcePackingId: pk.id,
    createdBy: user.username, createdAt: old ? old.createdAt : nowISO() };
  if (old) { updateItem('khatagates', old.id, data);
    return { id: old.id, ...data }; }
  return addItem('khatagates', data);
}
// Khan rice bharai in labour khata -> packing/stock entry (linked).
// Only bharai items naming variety or grade; skipped if gate itself
// came from packing (no loop).
function syncKhataBharaiStock(user, gate) {
  const olds = items('packing').filter(pk => pk.sourceKhataGateId === gate.id);
  for (const o of olds) db.prepare('DELETE FROM items WHERE id=?').run(o.id);
  if (gate.type !== 'labour' || gate.sourcePackingId) return [];
  const out = [];
  for (const it of (gate.items || [])) {
    if (itemCategory(it) !== 'rice' || it.work !== 'بھرائی' || !(it.qty > 0))
      continue;
    const sizeKg = it.packSizeKg || null;
    out.push(addItem('packing', { date: gate.date,
      variety: it.variety || '', riceType: it.riceType || '',
      grade: gradeUr(it.grade), sizeKg, customSize: null, bags: it.qty,
      totalKg: sizeKg ? round3(it.qty * sizeKg) : 0,
      totalMaund: maundOf(sizeKg ? it.qty * sizeKg : 0),
      bardanaType: it.bardanaType || '', brand: '',
      contractorId: gate.contractorId || null,
      contractor: gate.contractor || '', labourRate: it.rate || 0,
      packingRate: 0, sourceKhataGateId: gate.id, image: null,
      note: 'خان محمود بھرائی سے خودکار اسٹاک' }));
  }
  return out;
}
// Grade-wise rice stock: made (bharai/packing) - nikasi = remaining,
// per variety + type (sela/steam) + grade. Nikasi = rice gate-out
// and rice stockmove-out naming grade/type.
function riceGradeStock() {
  const map = {};
  const row = (variety, riceType, grade) => {
    const k = [variety || '', riceType || '', gradeUr(grade)].join('|');
    map[k] = map[k] || { variety: variety || '', riceType: riceType || '',
      grade: gradeUr(grade), madeBags: 0, madeKg: 0, nikasiBags: 0,
      nikasiKg: 0, remainingBags: 0, remainingKg: 0, chhatas: {}, places: {}, gates: [] };
    return map[k];
  };
  for (const pk of items('packing')) {
    const r = row(pk.variety, pk.riceType, pk.grade);
    r.madeBags = round3(r.madeBags + (+pk.bags || 0));
    r.madeKg = round3(r.madeKg + (+pk.totalKg || 0));
    const ck = String(pk.chhataNumber ?? pk.location ?? 'godam');
    r.chhatas[ck] = round3((r.chhatas[ck] || 0) + (+pk.bags || 0));
    const place = [pk.location || 'godam', pk.chhataNumber ? 'چھٹہ ' + pk.chhataNumber : ''].filter(Boolean).join(' — ');
    r.places[place] = round3((r.places[place] || 0) + (+pk.bags || 0));
    if (pk.gateNo) r.gates.push({ gateNo: pk.gateNo, date: pk.date, bags: +pk.bags || 0,
      totalKg: +pk.totalKg || 0, location: pk.location || 'godam',
      chhataNumber: pk.chhataNumber ?? null, crushingId: pk.crushingId || null });
  }
  for (const g of items('gate')) {
    if (g.direction !== 'out' || g.category !== 'rice') continue;
    if (Array.isArray(g.riceItems) && g.riceItems.length) {
      for (const it of g.riceItems) {
        const r = row(it.variety, it.riceType, it.grade);
        r.nikasiBags = round3(r.nikasiBags + (+it.bags || 0));
        r.nikasiKg = round3(r.nikasiKg + (+it.totalKg || 0));
        const ck = String(it.chhataNumber ?? it.location ?? g.chhataNumber ?? 'godam');
        r.chhatas[ck] = round3((r.chhatas[ck] || 0) - (+it.bags || 0));
        const place = [it.location || g.location || 'godam',
          it.chhataNumber ? 'چھٹہ ' + it.chhataNumber : ''].filter(Boolean).join(' — ');
        r.places[place] = round3((r.places[place] || 0) - (+it.bags || 0));
      }
      continue;
    }
    const r = row(g.variety, g.riceType, g.grade);
    r.nikasiBags = round3(r.nikasiBags + (+g.bags || 0));
    r.nikasiKg = round3(r.nikasiKg + (+g.totalKg || 0));
    const ck = String(g.chhataNumber ?? g.location ?? 'godam');
    r.chhatas[ck] = round3((r.chhatas[ck] || 0) - (+g.bags || 0));
    const place = [g.location || 'godam', g.chhataNumber ? 'چھٹہ ' + g.chhataNumber : ''].filter(Boolean).join(' — ');
    r.places[place] = round3((r.places[place] || 0) - (+g.bags || 0));
  }
  for (const m of stockMoves()) {
    if (m.kind !== 'out' || m.category !== 'rice' || !m.grade) continue;
    const r = row(m.variety, m.riceType, m.grade);
    r.nikasiBags = round3(r.nikasiBags + (+m.bags || 0));
    r.nikasiKg = round3(r.nikasiKg + (+m.totalKg || 0));
  }
  const grades = appConfig().lists.riceGrades.map(g => g.name);
  return Object.values(map).map(r => ({ ...r,
    remainingBags: round3(r.madeBags - r.nikasiBags),
    remainingKg: round3(r.madeKg - r.nikasiKg),
    remainingMaund: maundOf(round3(r.madeKg - r.nikasiKg)) }))
    .sort((a, b) => a.variety.localeCompare(b.variety) ||
      a.riceType.localeCompare(b.riceType) ||
      grades.indexOf(a.grade) - grades.indexOf(b.grade));
}

// fix82 percentage: hodi crushing (date/variety/riceType/paddy given)
// automatically feeds variety -> sela/steam/brown/add -> main rice +
// B1/B2/B3/discolor/short/add kachra outputs, each with gate + place.
const KACHRA_GRADES = ['B1','B2','B3','داغی چاول','ڈس کلر','شارٹ گرین'];
function percentageSummary() {
  const pct = (kg, paddyKg) => paddyKg > 0 ? round3(kg / paddyKg * 100) : null;
  const varieties = {};
  const ensure = (variety, riceType) => {
    const v = String(variety || '').trim() || '—';
    const t = String(riceType || '').trim() || 'sela';
    varieties[v] = varieties[v] || { variety: v, types: {} };
    varieties[v].types[t] = varieties[v].types[t] || { riceType: t,
      paddyKg: 0, paddyMaund: 0, paddyBags65: 0, crushingGates: [],
      grades: {}, riceKg: 0, kachraKg: 0, outputKg: 0 };
    return varieties[v].types[t];
  };
  for (const m of stockMoves().filter(x => x.kind === 'crush')) {
    const row = ensure(m.variety, m.riceType);
    const paddyKg = +m.paddyKg || +m.totalKg || (+m.bags || 0) * 65;
    row.paddyKg = round3(row.paddyKg + paddyKg);
    row.crushingGates.push({ id: m.id, date: m.date, bags: +m.bags || 0,
      paddyKg, fromLocation: m.fromLocation || 'hodi' });
  }
  for (const pk of items('packing')) {
    if (!pk.variety) continue;
    const row = ensure(pk.variety, pk.riceType);
    const grade = gradeUr(pk.grade);
    const kind = pk.outputKind || (KACHRA_GRADES.includes(grade) ? 'kachra' : 'rice');
    row.grades[grade] = row.grades[grade] || { grade, outputKind: kind,
      bags: 0, totalKg: 0, places: {}, gates: [] };
    const g = row.grades[grade], kg = +pk.totalKg || 0;
    g.bags = round3(g.bags + (+pk.bags || 0)); g.totalKg = round3(g.totalKg + kg);
    const place = [pk.location || 'godam',
      pk.chhataNumber ? 'چھٹہ ' + pk.chhataNumber : ''].filter(Boolean).join(' — ');
    g.places[place] = round3((g.places[place] || 0) + (+pk.bags || 0));
    if (pk.gateNo) g.gates.push({ gateNo: pk.gateNo, date: pk.date,
      bags: +pk.bags || 0, totalKg: kg, location: pk.location || 'godam',
      chhataNumber: pk.chhataNumber ?? null, crushingId: pk.crushingId || null });
    row.outputKg = round3(row.outputKg + kg);
    if (kind === 'kachra') row.kachraKg = round3(row.kachraKg + kg);
    else row.riceKg = round3(row.riceKg + kg);
  }
  const out = Object.values(varieties).map(v => ({ variety: v.variety,
    types: Object.values(v.types).map(t => ({ ...t,
      paddyMaund: maundOf(t.paddyKg), paddyBags65: round3(t.paddyKg / 65),
      ricePercentage: pct(t.riceKg, t.paddyKg),
      kachraPercentage: pct(t.kachraKg, t.paddyKg),
      totalPercentage: pct(t.outputKg, t.paddyKg),
      grades: Object.values(t.grades).map(g => ({ ...g,
        percentage: pct(g.totalKg, t.paddyKg) }))
        .sort((a,b) => b.totalKg - a.totalKg) }))
      .sort((a,b) => b.paddyKg - a.paddyKg) }))
    .sort((a,b) => a.variety.localeCompare(b.variety));
  const kachraStock = riceGradeStock().filter(r =>
    KACHRA_GRADES.includes(r.grade));
  return { varieties: out, kachraStock,
    kachraGrades: [...KACHRA_GRADES] };
}

// Auto stock flow (Shan): paddy آیا / کرش ہوا / نکاس ہوا / باقی پڑا and
// rice بنا / نکاس ہوا / باقی — totals + today + variety-wise, with
// low / negative stock warnings. Gate arrival adds lots, crushing and
// nikasi are stock moves, rice bharai is packing, rice nikasi gates
// deduct grade stock — all already automatic; this only reads them.
function stockFlow(date) {
  const states = lotStates();
  const moves = stockMoves();
  const lowAt = appConfig().lists.lowStockBags;
  const sum = (rows, f) => round3(rows.reduce((a, r) => a + (+f(r) || 0), 0));
  const paddyStates = states.filter(st =>
    (st.lot.category || 'paddy') === 'paddy');
  const paddyMoves = moves.filter(m => (m.category || 'paddy') === 'paddy');
  const crush = paddyMoves.filter(m => m.kind === 'crush');
  const pOut = paddyMoves.filter(m => m.kind === 'out');
  const arrived = sum(paddyStates, st => st.total);
  const crushed = sum(crush, m => m.bags);
  const nikasi = sum(pOut, m => m.bags);
  const remaining = sum(paddyStates, st => st.remaining);
  const varieties = [...new Set(paddyStates.map(st =>
    st.lot.variety || st.lot.name || '—'))];
  const byVariety = varieties.map(v => {
    const sts = paddyStates.filter(st => (st.lot.variety || st.lot.name) === v);
    const rem = sum(sts, st => st.remaining);
    return { variety: v, arrivedBags: sum(sts, st => st.total),
      crushedBags: sum(crush.filter(m => m.variety === v), m => m.bags),
      nikasiBags: sum(pOut.filter(m => m.variety === v), m => m.bags),
      remainingBags: rem,
      locations: sts.reduce((a, st) => {
        for (const [l, v] of Object.entries(st.locations))
          a[l] = (a[l] || 0) + v;
        return a;
      }, { main: 0, hodi: 0, shed: 0 }),
      chhatas: chhataBalances(v),
      low: rem >= 0 && rem <= lowAt && sum(sts, st => st.total) > 0,
      negative: rem < 0 };
  }).sort((a, b) => b.remainingBags - a.remainingBags);
  const gradeStock = riceGradeStock();
  const riceLotRemaining = sum(states.filter(st =>
    st.lot.category === 'rice'), st => Math.max(0, st.remaining));
  const made = sum(gradeStock, r => r.madeBags);
  const riceNikasi = sum(gradeStock, r => r.nikasiBags);
  const riceRemaining = round3(made - riceNikasi + riceLotRemaining);
  const gates = items('gate');
  const warnings = [];
  for (const v of byVariety) {
    if (v.negative) warnings.push({ kind: 'negative', category: 'paddy',
      variety: v.variety, remainingBags: v.remainingBags });
    else if (v.low) warnings.push({ kind: 'low', category: 'paddy',
      variety: v.variety, remainingBags: v.remainingBags });
  }
  for (const r of gradeStock) {
    if (r.remainingBags < 0) warnings.push({ kind: 'negative',
      category: 'rice', variety: r.variety, grade: r.grade,
      remainingBags: r.remainingBags });
    else if (r.madeBags > 0 && r.remainingBags <= lowAt)
      warnings.push({ kind: 'low', category: 'rice', variety: r.variety,
        grade: r.grade, remainingBags: r.remainingBags });
  }
  // Bardana low/out: red mark + reminder (Shan: khaas taur par bardana).
  let bardana = [];
  try { bardana = khataSummary(null, 'bardanaArrival').bardanaStock || []; }
  catch { bardana = []; }
  for (const b of bardana) {
    const arrivedB = (+b.arrived || 0) + (+b.repaired || 0);
    if (arrivedB <= 0) continue;
    if (b.remaining < 0) warnings.push({ kind: 'negative', category: 'bardana',
      variety: [b.sizeKg ? b.sizeKg + 'kg' : '', b.brand, b.bardanaType]
        .filter(Boolean).join(' '), remainingBags: b.remaining });
    else if (b.remaining <= lowAt) warnings.push({ kind: b.remaining === 0 ? 'out' : 'low',
      category: 'bardana',
      variety: [b.sizeKg ? b.sizeKg + 'kg' : '', b.brand, b.bardanaType]
        .filter(Boolean).join(' '), remainingBags: b.remaining });
  }
  return {
    bardana,
    paddy: { arrivedBags: arrived, crushedBags: crushed,
      nikasiBags: nikasi, remainingBags: remaining,
      arrivedKg: sum(paddyStates, st => st.lot.totalKg),
      remainingKg: sum(paddyStates, st => st.total > 0
        ? (+st.lot.totalKg || 0) * st.remaining / st.total : 0),
      locations: locationBalances(), chhatas: chhataBalances(),
      today: {
        arrivedBags: sum(paddyStates.filter(st => st.lot.date === date),
          st => st.total),
        crushedBags: sum(crush.filter(m => m.date === date), m => m.bags),
        nikasiBags: sum(pOut.filter(m => m.date === date), m => m.bags) },
      byVariety },
    rice: { madeBags: made, nikasiBags: riceNikasi,
      remainingBags: riceRemaining,
      madeKg: sum(gradeStock, r => r.madeKg),
      nikasiKg: sum(gradeStock, r => r.nikasiKg),
      remainingKg: sum(gradeStock, r => r.remainingKg),
      today: {
        madeBags: sum(items('packing').filter(pk => pk.date === date),
          pk => pk.bags),
        nikasiBags: sum(gates.filter(g => g.direction === 'out' &&
          g.category === 'rice' && g.date === date), g => g.bags) },
      byGrade: gradeStock },
    lowStockBags: lowAt, warnings };
}

// Low stock / bardana reminder: notify admins once per day per item.
function checkLowStockNotify() {
  try {
    const flow = stockFlow(todayStr(0));
    const date = todayStr(0);
    for (const w of flow.warnings) {
      const key = `lowWarn:${date}:${w.category}:${w.variety}:${w.grade || ''}`;
      if (db.prepare('SELECT v FROM meta WHERE k=?').get(key)) continue;
      db.prepare('INSERT INTO meta(k,v) VALUES(?,?)').run(key, '1');
      const label = w.category === 'bardana' ? 'باردانہ کم/ختم'
        : w.kind === 'negative' ? 'منفی اسٹاک' : 'اسٹاک کم ہے';
      notifyAdmins('🔴 ' + label,
        `${w.variety}${w.grade ? ' ' + w.grade : ''} — باقی ${w.remainingBags} بوریاں (${date})`);
    }
  } catch { /* reminder must never break entry */ }
}
// Lab lot register: which lot lying where, latest sample per lot.
function labLots() {
  const rows = items('lab').filter(r => r.lotNo)
    .sort((a,b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : a.id - b.id));
  const byLot = {};
  for (const r of rows) {
    const key = `${r.sampleKind || 'paddy'}:${String(r.lotNo).toLowerCase()}`;
    const prev = byLot[key];
    byLot[key] = { lotNo: r.lotNo, sampleKind: r.sampleKind || 'paddy',
      variety: r.variety || '', riceType: r.riceType || '',
      grade: r.grade || r.resultGrade || '', party: r.party || '',
      gateNo: r.gateNo ?? null, location: r.location || '',
      locationNote: r.locationNote || '', chhattaNo: r.chhattaNo || '',
      bags: +r.bags || 0, kg: +r.kg || 0, moisture: r.moisture ?? null,
      broken: r.broken ?? null, resultGrade: r.resultGrade || '',
      labPerson: r.labPerson || '', lastDate: r.date,
      samples: (prev ? prev.samples : 0) + 1, lastSampleId: r.id };
  }
  const lots = Object.values(byLot).sort((a,b) =>
    a.lastDate < b.lastDate ? 1 : -1);
  return { lots, totalLots: lots.length,
    totalBags: lots.reduce((a,l) => a + l.bags, 0),
    totalKg: lots.reduce((a,l) => a + l.kg, 0),
    paddyLots: lots.filter(l => l.sampleKind === 'paddy').length,
    riceLots: lots.filter(l => l.sampleKind === 'rice').length };
}
const stripPhoto = r => { const { photo, ...rest } = r; return rest; };
function repairSummary() {
  const rows = items('repair');
  const today = todayStr(0);
  const pending = rows.filter(r => r.status !== 'returned');
  const returned = rows.filter(r => r.status === 'returned');
  return { total: rows.length, pending: pending.length,
    returned: returned.length,
    overdue: pending.filter(r => r.expectedReturn &&
      r.expectedReturn < today).length,
    totalCost: round3(rows.reduce((a,r) => a + (+r.cost || 0), 0)),
    pendingCost: round3(pending.reduce((a,r) => a + (+r.cost || 0), 0)),
    nextGateNo: rows.reduce((a,r) => Math.max(a, +r.gateNo || 0), 0) + 1,
    pendingList: pending.map(stripPhoto),
    returnedList: returned.map(stripPhoto) };
}
function qabliReminders() {
  // Shan: expected days written; if not back 3 days after expected,
  // remind main admin every 2 days; admin may allow others (settings
  // qabliNotifyUsernames). Deduped per 2-day bucket via notifications.
  const today = todayStr(0); const out = [];
  const rows = [...items('repair'), ...items('udhaar')]
    .filter(r => r.status !== 'returned' && r.expectedReturn);
  for (const r of rows) {
    const days = Math.floor((Date.parse(today) - Date.parse(r.expectedReturn)) / 864e5);
    if (days < 3) continue;
    const bucket = Math.floor((days - 3) / 2);
    const key = `qabli-${r.id}-${bucket}`;
    const exists = db.prepare("SELECT id FROM notifications WHERE body LIKE ?").get('%'+key+'%');
    if (exists) continue;
    const title = 'قابلی واپسی — چیز واپس نہیں آئی';
    const body = `${r.item || r.name || ''} گیٹ ${r.gateNo || ''} — ${days} دن اوپر ہو گئے [${key}]`;
    notifyAdmins(title, body);
    for (const u of (getSettings().qabliNotifyUsernames || [])) notify(u, title, body);
    out.push({ id: r.id, gateNo: r.gateNo, daysOver: days });
  }
  return out;
}
function packingStockSummary() {
  // Shan dashboard: which packing, how much rice lying in it now.
  const map = {};
  for (const pk of items('packing')) {
    const size = pk.bagSizeKg || pk.packingSizeKg || 0;
    const key = [pk.variety||'', pk.riceType||'', pk.grade||'', size, pk.brand||pk.bardanaBrand||''].join('|');
    map[key] = map[key] || { variety: pk.variety||'', riceType: pk.riceType||'',
      grade: pk.grade||'', bagSizeKg: size, brand: pk.brand||pk.bardanaBrand||'',
      bags: 0, kg: 0 };
    map[key].bags += +pk.bags || 0;
    map[key].kg = round3(map[key].kg + (+pk.totalKg || (+pk.bags||0) * size));
  }
  for (const g of items('gate').filter(g => g.direction === 'out')) {
    const size = g.bagSizeKg || 0;
    const key = [g.variety||'', g.riceType||'', g.grade||'', size, g.brand||''].join('|');
    if (map[key]) { map[key].bags -= +g.bags || 0;
      map[key].kg = round3(map[key].kg - (+g.finalWeightKg || +g.companyWeightKg || (+g.bags||0)*size)); }
  }
  const rows = Object.values(map).map(r => ({ ...r, maund: round3(r.kg/40) }));
  return { rows, totalBags: rows.reduce((a,r)=>a+r.bags,0),
    totalKg: round3(rows.reduce((a,r)=>a+r.kg,0)) };
}
function labReportSummary() {
  // fix61: paddy gate-wise (sample/photo/bags/weight/cut/zamindar/vehicle
  // only) + rice daily-wise & variety-wise (time/sampler/%/photo).
  const lab = items('lab');
  const paddyGates = items('gate')
    .filter(g => (g.category || 'paddy') === 'paddy' && g.direction !== 'out')
    .map(g => {
      const row = lab.find(r => r.sampleKind === 'paddy' &&
        ((r.gateId && r.gateId === g.id) ||
         (r.gateNo && r.gateNo === g.gateNo && r.date === g.date)));
      return { gateId: g.id, gateNo: g.gateNo, date: g.date,
        goodsDate: g.goodsDate || g.date, entryDate: g.entryDate || g.date,
        variety: g.variety || '', bags: g.bags ?? g.qty ?? 0,
        weightKg: g.finalWeightKg ?? g.totalKg ?? 0,
        cutKg: g.cutTotalKg ?? (row ? row.cutKg : null),
        zamindar: g.party || '', vehicle: g.vehicle || '',
        sample: g.sample || {}, photo: (row && row.photo) || g.samplePhoto || null,
        labId: row ? row.id : null };
    }).sort((a, b) => String(b.date).localeCompare(String(a.date)) ||
      (+a.gateNo || 0) - (+b.gateNo || 0));
  const rice = lab.filter(r => r.sampleKind === 'rice');
  const groupBy = (rows, key) => {
    const m = {};
    for (const r of rows) (m[r[key] || '—'] = m[r[key] || '—'] || []).push(r);
    return m;
  };
  const gates = items('gate').map(g => ({ gateNo: g.gateNo, date: g.date,
    variety: g.variety||'', category: g.category||'', party: g.party||'',
    sample: g.sample || {} }));
  const byVariety = {};
  for (const g of gates) (byVariety[g.variety] = byVariety[g.variety] || []).push(g);
  const nikasi = lab.filter(r => r.reportKind === 'nikasi' ||
    (r.sampleKind === 'rice' && items('gate').some(g =>
      g.id === r.sourceGateId && g.direction === 'out')));
  const paddyLab = lab.filter(r => r.sampleKind !== 'rice');
  return { paddy: { gates: paddyGates,
      byVariety: groupBy(paddyLab, 'variety'), rows: paddyLab },
    rice: { daily: groupBy(rice, 'date'), byVariety: groupBy(rice, 'variety'),
      nikasi, rows: rice },
    labItems: appConfig().lists.labItems,
    gates, byVariety, lab };
}
function qabliWapsiSummary() {
  const r = repairSummary(), u = udhaarSummary();
  return { name: 'قابلی واپسی کھاتہ', reminders: qabliReminders(), repair: r, udhaar: u,
    pending: (r.pending||0)+(u.pending||0),
    returned: (r.returned||0)+(u.returned||0),
    overdue: (r.overdue||0)+(u.overdue||0) };
}
function udhaarSummary() {
  const rows = items('udhaar');
  const today = todayStr(0);
  const pending = rows.filter(r => r.status !== 'returned');
  const returned = rows.filter(r => r.status === 'returned');
  const amt = list => round3(list.reduce((a,r) => a + (+r.amount || 0), 0));
  return { total: rows.length, pending: pending.length,
    returned: returned.length,
    overdue: pending.filter(r => r.expectedReturn &&
      r.expectedReturn < today).length,
    pendingAmount: amt(pending), returnedAmount: amt(returned),
    totalAmount: amt(rows),
    nextGateNo: rows.reduce((a,r) => Math.max(a, +r.gateNo || 0), 0) + 1,
    pendingList: pending.map(stripPhoto),
    returnedList: returned.map(stripPhoto) };
}
const udhaarVisibleTo = user => user.role !== 'owner' ||
  getSettings().udhaarOwnerVisible;
// Repair return: auto store adjustment once + notify admins/owners.
function syncRepairReturn(user, item) {
  if (!item || item.status !== 'returned' || item.adjusted) return item;
  if (item.storeItem) addItem('store', { date: item.returnDate || todayStr(0),
    item: item.storeItem, kind: 'in', qty: item.qty || 1,
    issuedTo: '', note: `مرمت سے واپس — ${item.item}` });
  const v = { ...item, adjusted: true };
  delete v.id;
  db.prepare('UPDATE items SET data=?,updated=? WHERE id=?')
    .run(JSON.stringify(v), nowISO(), item.id);
  if (!user.isSuper) {
    notifyAdmins('مرمت سے واپس آ گیا',
      `${item.item} — ${item.takenBy || ''} ${item.workshop || ''}`.trim());
    for (const o of visibleUsers(db.prepare(
        "SELECT username FROM users WHERE role='owner' AND active=1").all()))
      notify(o.username, 'مرمت سے واپس آ گیا', item.item);
  }
  return { id: item.id, ...v };
}
// Daily auto report summary (Urdu text ready for WhatsApp + in-app).
function dailyReportSummary(date) {
  const flow = stockFlow(date);
  const gates = items('gate').filter(g => g.date === date);
  const gin = gates.filter(g => g.direction !== 'out');
  const gout = gates.filter(g => g.direction === 'out');
  const sum = (rows, f) => round3(rows.reduce((a, r) => a + (+f(r) || 0), 0));
  const packing = items('packing').filter(x => x.date === date);
  const att = items('attendance').filter(a => a.date === date &&
    (['present','arrival'].includes(a.kind) || a.status === 'present'));
  const data = { date,
    gateIn: gin.length, gateOut: gout.length,
    arrivedBags: sum(gin, g => g.bags), nikasiBags: sum(gout, g => g.bags),
    crushedBags: flow.paddy.today.crushedBags,
    packedBags: sum(packing, x => x.bags),
    paddyRemaining: flow.paddy.remainingBags,
    riceRemaining: flow.rice.remainingBags,
    present: new Set(att.map(a => a.staffId || a.person)).size,
    storeIn: items('store').filter(x => x.date === date && x.kind === 'in').length,
    storeIssue: items('store').filter(x => x.date === date && x.kind === 'issue').length,
    storeReturn: items('store').filter(x => x.date === date && x.kind === 'return').length,
    labTests: items('lab').filter(x => x.date === date).length,
    labLots: labLots(), repair: repairSummary(),
    warnings: flow.warnings,
    bardana: flow.bardana || [] };
  const lines = [
    `السلام علیکم — الاتفاق رائس مل روزانہ رپورٹ (${date})`,
    `دھان آمد: ${data.gateIn} گیٹ، ${data.arrivedBags} بوریاں`,
    `کرشنگ: ${data.crushedBags} بوریاں • چاول پیکنگ: ${data.packedBags} بوریاں`,
    `نکاسی: ${data.gateOut} گیٹ، ${data.nikasiBags} بوریاں`,
    `باقی دھان: ${data.paddyRemaining} بوریاں • باقی چاول: ${data.riceRemaining} بوریاں`,
    `حاضری: ${data.present} • اسٹور آیا ${data.storeIn}، جاری ${data.storeIssue}، واپس ${data.storeReturn} • لیب ٹیسٹ ${data.labTests}`,
    `لیب لاٹ: کل ${data.labLots.totalLots} لاٹ، ${data.labLots.totalBags} بوریاں (دھان ${data.labLots.paddyLots}، چاول ${data.labLots.riceLots})`,
    ...data.labLots.lots.slice(0,10).map(l => `لاٹ ${l.lotNo}: ${l.variety} ${l.grade} — ${l.bags} بوریاں، ${l.location === 'hodi' ? 'ہودی پر' : l.location === 'shed' ? 'شیڈ کے نیچے چھٹہ ' + l.chhattaNo : l.location === 'godown' ? 'گودام' : l.locationNote || '—'}`),
    `مرمت: باقی ${data.repair.pending}، دیر شدہ ${data.repair.overdue}`];
  for (const w of flow.warnings)
    lines.push(`🔴 ${w.category === 'bardana' ? 'باردانہ کم/ختم' : 'اسٹاک کم'}: ${w.variety}${w.grade ? ' ' + w.grade : ''} باقی ${w.remainingBags}`);
  data.textUr = lines.join('\n');
  data.textEn = `Al Ittefaq Rice Mill daily report (${date})\nArrivals: ${data.gateIn} gates, ${data.arrivedBags} bags\nCrushing: ${data.crushedBags} • Packing: ${data.packedBags}\nNikasi: ${data.gateOut} gates, ${data.nikasiBags} bags\nRemaining paddy: ${data.paddyRemaining} • rice: ${data.riceRemaining}\nPresent: ${data.present}` +
    flow.warnings.map(w => `\n🔴 Low ${w.category}: ${w.variety} remaining ${w.remainingBags}`).join('');
  data.whatsappUrl = 'https://wa.me/?text=' + encodeURIComponent(data.textUr);
  return data;
}
function dashboardOwner(date, user = null) {
  const states = lotStates();
  const generic = items('stock').filter(r => !r.variety && !r.gatePassId);
  const rows = [
    ...states.map(st => ({ category: st.lot.category || 'paddy',
      name: st.lot.variety || st.lot.name || '—',
      riceType: st.lot.riceType || '', grade: st.lot.grade || '',
      bags: Math.max(0, st.remaining),
      kg: st.total > 0 ? round3((+st.lot.totalKg || 0) *
        Math.max(0, st.remaining) / st.total) : 0 })),
    ...generic.map(r => ({ category: r.category || 'other',
      name: r.name || '—', riceType: r.riceType || '', grade: r.grade || '',
      bags: +(r.bags ?? r.qty) || 0, kg: +r.totalKg || 0 })),
  ];
  const gradeStock = riceGradeStock();
  const packRows = gradeStock.map(r => ({ category: 'rice',
    name: [r.variety, r.riceType === 'steam' ? 'اسٹیم'
      : r.riceType === 'sela' ? 'سیلا' : r.riceType, r.grade]
      .filter(Boolean).join(' ') || 'چاول',
    riceType: r.riceType, grade: r.grade,
    bags: r.remainingBags, kg: r.remainingKg }));
  const group = list => {
    const map = {};
    for (const r of list) {
      map[r.name] = map[r.name] || { name: r.name, riceType: r.riceType || '',
        grade: r.grade || '', bags: 0, kg: 0 };
      map[r.name].bags += r.bags; map[r.name].kg = round3(map[r.name].kg + r.kg);
    }
    return Object.values(map).map(x => ({ ...x, maund: maundOf(x.kg) }))
      .sort((a, b) => b.bags - a.bags);
  };
  const totals = list => { const bags = list.reduce((a, r) => a + r.bags, 0);
    const kg = round3(list.reduce((a, r) => a + r.kg, 0));
    return { totalBags: bags, totalKg: kg, totalMaund: maundOf(kg),
      breakdown: group(list) }; };
  const paddyRows = rows.filter(r => r.category === 'paddy');
  const riceRows = [...rows.filter(r => r.category === 'rice'), ...packRows];
  const gates = items('gate');
  const inGates = gates.filter(g => g.direction === 'in');
  const companyKg = round3(inGates.reduce((a, g) =>
    a + (+(g.companyWeightKg ?? g.totalKg) || 0), 0));
  const partyKg = round3(inGates.reduce((a, g) => a + (+g.partyWeightKg || 0), 0));
  const afterCutKg = round3(inGates.reduce((a, g) =>
    a + (+(g.netWeightKg ?? g.companyWeightKg ?? g.totalKg) || 0), 0));
  const moves = stockMoves();
  const workRows = items('work');
  const crushToday = moves.filter(m => m.kind === 'crush' && m.date === date)
    .reduce((a, m) => a + (+m.bags || 0), 0);
  const packToday = items('packing').filter(pk => pk.date === date)
    .reduce((a, pk) => a + (+pk.bags || 0), 0);
  const selectedWeight = getSettings().selectedWeight;
  // Accounts-wise khata totals for the dashboard. Money amounts are
  // ADMIN ONLY (existing no-money-on-dashboard rule for owners);
  // permitted non-admins see gate counts only.
  const khataBoxes = [];
  if (user) {
    const types = [...Object.keys(KHATA_PERM),
      ...appConfig().dashboard.custom.filter(x => x.kind === 'khata')
        .map(x => x.id)];
    for (const type of types) {
      if (!can(user, khataPermOf({ type }))) continue;
      const gates = scopeRows(user, 'khatagates', items('khatagates'))
        .filter(g => khataType(g.type) === type);
      const box = { type, label: khataLabelOf(type), gates: gates.length,
        todayGates: gates.filter(g => g.date === date).length };
      if (isAdmin(user)) {
        box.todayTotal = round3(gates.filter(g => g.date === date)
          .reduce((a, g) => a + (+g.total || 0), 0));
        box.total = round3(gates.reduce((a, g) => a + (+g.total || 0), 0));
      }
      khataBoxes.push(box);
    }
  }
  // New-update glow (Shan): per dashboard box, latest entry stamps so
  // the app can shine a light slide + badge on boxes changed since
  // this user last opened them. Permission-gated + own-data scoped.
  const boxUpdates = {};
  if (user) {
    const rawRows = mod => scopeRows(user, mod,
      db.prepare('SELECT * FROM items WHERE module=? ORDER BY id').all(mod)
        .map(r => maskSuper({ id: r.id, ...JSON.parse(r.data),
          _created: r.created, _updated: r.updated })));
    const khataRows = rawRows('khatagates');
    const gateRows = rawRows('gate');
    const byType = t => khataRows.filter(g => khataType(g.type) === t);
    const defs = {
      paddy: ['gate', gateRows.filter(g => g.direction !== 'out' && (g.category || 'paddy') === 'paddy')],
      rice: ['stock', [...rawRows('packing'), ...gateRows.filter(g => g.direction === 'out')]],
      paddyArrival: ['gate', gateRows.filter(g => g.direction !== 'out' && g.kind !== 'goods')],
      riceNikas: ['gate', gateRows.filter(g => g.direction === 'out')],
      gateSaman: ['gate', gateRows.filter(g => g.kind === 'goods')],
      guard: ['attendance', [...rawRows('attendance'), ...rawRows('staff')]],
      hazriyan: ['attendance', [...rawRows('attendance'), ...rawRows('staff')]],
      gallery: ['gallery', rawRows('gallery')],
      contacts: ['contacts', rawRows('contacts')],
      kitchen: ['kitchen', byType('kitchen')],
      misc: ['misc', byType('misc')],
      labourKhata: ['labour', [...byType('labour'), ...byType('bardana'),
        ...byType('dailymazdoori'), ...rawRows('work'), ...rawRows('contractors')]],
      messages: ['messages', rawRows('messages')],
      crushing: ['packing', rawRows('stockmoves').filter(m => m.kind === 'crush')],
      packing: ['packing', rawRows('packing')],
      dailyReport: ['reports', [...gateRows, ...rawRows('packing')]],
      kachra: ['kachra', byType('kachra')],
      petrol: ['petrol', byType('petrol')],
      bardanaArrival: ['bardanaArrival', byType('bardanaArrival')],
      bardanaNikasi: ['bardanaArrival', byType('bardanaNikasi')],
      accountant: ['accounts', [...rawRows('accounts'), ...rawRows('bills'),
        ...rawRows('payments')]],
      lab: ['lab', rawRows('lab')],
      qabliWapsi: ['repair', [...rawRows('repair'), ...rawRows('udhaar')]],
      store: ['store', [...rawRows('store'), ...rawRows('storeitems')]],
    };
    for (const b of appConfig().dashboard.custom.filter(x => x.kind === 'khata'))
      defs[b.id] = [khataPermOf({ type: b.id }), byType(b.id)];
    for (const [boxId, [perm, rows]] of Object.entries(defs)) {
      if (!can(user, perm)) continue;
      const stamps = rows.map(r => String(r._updated || r._created || ''))
        .filter(Boolean).sort().reverse().slice(0, 50);
      if (stamps.length) boxUpdates[boxId] = { latestAt: stamps[0], stamps };
    }
  }
  return { date, selectedWeight, config: appConfig(), khataBoxes, boxUpdates,
    repair: repairSummary(),
    udhaar: user && udhaarVisibleTo(user) ? udhaarSummary() : null,
    udhaarOwnerVisible: getSettings().udhaarOwnerVisible,
    layout: user ? resolveLayout(user) : null,
    weights: { companyKg, partyKg, afterCutKg,
      selectedKg: selectedWeight === 'party' ? partyKg
        : selectedWeight === 'afterCut' ? afterCutKg : companyKg },
    paddy: totals(paddyRows), rice: totals(riceRows), riceGradeStock: gradeStock,
    stockFlow: stockFlow(date),
    today: { arrivalBags: inGates.filter(g => g.date === date)
        .reduce((a, g) => a + (+g.bags || 0), 0),
      crushingBags: crushToday || workRows.filter(w =>
        w.type === 'processing' && w.date === date)
        .reduce((a, w) => a + (+w.qty || 0), 0),
      packingBags: packToday || workRows.filter(w =>
        w.type === 'packing' && w.date === date)
        .reduce((a, w) => a + (+w.qty || 0), 0),
      nikasBags: gates.filter(g => g.direction === 'out' && g.date === date)
        .reduce((a, g) => a + (+g.bags || 0), 0) },
    crushing: { todayBags: crushToday,
      totalBags: moves.filter(m => m.kind === 'crush')
        .reduce((a, m) => a + (+m.bags || 0), 0) },
    boxes: { gateIn: inGates.filter(g => g.date === date).length,
      gateOut: gates.filter(g => g.direction === 'out' && g.date === date).length,
      contractors: items('contractors').length, staff: items('staff').length,
      packingEntries: items('packing').length,
      khataGates: items('khatagates').length,
      paddyBags: paddyRows.reduce((a, r) => a + r.bags, 0),
      riceBags: riceRows.reduce((a, r) => a + r.bags, 0) } };
}

// ---------- global search (permission-aware, own-data scoped) ----------
// GET /api/search?q=... — one box for everything: contractor name, gate
// number / pass id, vehicle number, party, variety, mobile number, item…
// A collection is searched only when the user may VIEW its module, and rows
// pass through the same scopeRows() isolation as the list endpoints
// (contractor/labour/bori see only their own, guard/gatekeeper only their
// own gate entries). Users are searchable by the main admin only.
const searchNorm = s => String(s ?? '').toLowerCase();
const searchCompact = s => searchNorm(s).replace(/[\s\-]+/g, '');
// Deep search rows carry when they were ADDED (items.created), so results
// can start from the last-added entry and go backwards (Shan: jo cheez
// last mein add hui, wahan se tarteeb shuru ho). Entry date is the
// tie-break, then id (newer row first).
const searchItems = mod => db.prepare(
  'SELECT * FROM items WHERE module=? ORDER BY id').all(mod)
  .map(r => maskSuper({ id: r.id, ...JSON.parse(r.data),
    _created: r.created, _updated: r.updated }));
const addedAt = r => String(r.createdAt || r._created || '');
const latestFirst = (a, b) =>
  addedAt(b).localeCompare(addedAt(a)) ||
  String(b.date || '').localeCompare(String(a.date || '')) ||
  (b.id || 0) - (a.id || 0);
const KHATA_LABEL = { kitchen: 'کچن کھاتہ', misc: 'متفرق سامان کھاتہ',
  labour: 'لیبر کھاتہ', bardana: 'باردانہ مرمت کھاتہ',
  dailymazdoori: 'روزانہ مزدوری کھاتہ', kachra: 'کچرہ نکاسی',
  petrol: 'پیٹرول کھاتہ', bardanaArrival: 'باردانہ آمد',
  bardanaNikasi: 'خالی بوری نکاسی' };
function globalSearch(user, rawQ) {
  const q = String(rawQ || '').trim();
  if (!q) return [];
  const qn = searchNorm(q), qc = searchCompact(q);
  const numeric = /^\d+$/.test(q);
  const hit = (...vals) => vals.some(v => v !== null && v !== undefined && v !== '' &&
    (searchNorm(v).includes(qn) || (qc && searchCompact(v).includes(qc))));
  const gateHit = r => (numeric && r.gateNo != null &&
      String(r.gateNo).startsWith(q)) || hit(r.passId);
  const vehiclesOf = r => [...(r.vehicles || []).map(v => v.vehicle), r.vehicle];
  const join = parts => parts.filter(x => x !== null && x !== undefined && x !== '').join(' • ');
  // type, collection, tab module, match(row), title(row), subtitle(row)
  const SOURCES = [
    ['contractor', 'contractors', 'contractors',
      r => hit(r.name, r.phone, r.username),
      r => r.name,
      r => join([r.level === 'sub' ? 'ذیلی ٹھیکیدار' : 'مین ٹھیکیدار', r.phone,
        Object.entries(r.rates || {}).filter(([, v]) => v)
          .map(([k, v]) => `${k}: ${v}`).join(', ')])],
    ['gate', 'gate', 'gate',
      r => gateHit(r) || hit(r.party, r.partyNumber, r.variety, r.goods, r.warehouse, r.kantaParchiNo, r.note, r.sample && r.sample.note, ...vehiclesOf(r)),
      r => `گیٹ نمبر ${r.gateNo ?? '—'} — ${r.party || r.goods || ''}`,
      r => join([r.passId, r.variety || r.goods, vehiclesOf(r).filter(Boolean).join(', '),
        r.bags ? `${r.bags} بوری` : '', r.maund ? `${r.maund} من` : '',
        r.direction === 'out' ? 'باہر' : 'اندر'])],
    ['stock', 'stock', 'stock',
      r => gateHit(r) || hit(r.name, r.variety, r.party, r.partyNumber, r.warehouse, ...vehiclesOf(r)),
      r => r.variety || r.name || 'اسٹاک',
      r => join([r.party, r.gateNo ? `گیٹ نمبر ${r.gateNo}` : '',
        vehiclesOf(r).filter(Boolean).join(', '),
        r.qty ? `${r.qty} ${r.unit || 'بوری'}` : '', r.maund ? `${r.maund} من` : '',
        r.warehouse])],
    ['work', 'work', 'work',
      r => hit(r.contractor, r.type, r.note),
      r => `${r.contractor || ''} — ${r.type || ''}`,
      r => join([r.qty ? `${r.qty} بوری` : '', r.amount ? `رقم ${r.amount}` : '', r.note])],
    ['bill', 'bills', 'bills',
      r => hit(r.contractor, r.title),
      r => r.title || `بل — ${r.contractor || ''}`,
      r => join([r.contractor, r.amount ? `رقم ${r.amount}` : '',
        r.status === 'paid' ? 'ادا شدہ' : 'باقی'])],
    ['payment', 'payments', 'payments',
      r => hit(r.contractor, r.method, r.note),
      r => `ادائیگی — ${r.contractor || ''}`,
      r => join([r.amount ? `رقم ${r.amount}` : '', r.method, r.note])],
    ['labourer', 'labourers', 'labour',
      r => hit(r.name, r.contractor, r.phone, r.username),
      r => r.name,
      r => join([r.contractor ? `ٹھیکیدار: ${r.contractor}` : '', r.phone,
        r.rate ? `ریٹ ${r.rate}` : ''])],
    ['labour', 'labour', 'labour',
      r => hit(r.labourer, r.contractor),
      r => r.labourer || 'مزدوری',
      r => join([r.contractor, r.wage ? `مزدوری ${r.wage}` : '',
        r.advance ? `ایڈوانس ${r.advance}` : ''])],
    ['contact', 'contacts', 'contacts',
      r => hit(r.name, r.mobile, r.department, r.note),
      r => r.name,
      r => join([r.mobile, r.department])],
    ['attendance', 'attendance', 'attendance',
      r => hit(r.person, r.kind, r.note),
      r => r.person,
      r => join([r.kind, r.time])],
    ['storeitem', 'storeitems', 'store',
      r => hit(r.name),
      r => r.name,
      r => join([r.unit, r.opening ? `ابتدائی ${r.opening}` : ''])],
    ['store', 'store', 'store',
      r => hit(r.item, r.issuedTo, r.note),
      r => r.item,
      r => join([r.kind, r.qty ? `مقدار ${r.qty}` : '', r.issuedTo])],
    ['boriworker', 'boriworkers', 'bori',
      r => hit(r.name, r.group, r.username),
      r => r.name,
      r => join([r.group, r.rate ? `ریٹ ${r.rate}` : ''])],
    ['bori', 'bori', 'bori',
      r => hit(r.worker, r.note),
      r => r.worker || 'بوری مرمت',
      r => join([r.qty ? `${r.qty} بوری` : '', r.amount ? `رقم ${r.amount}` : ''])],
    ['accounts', 'accounts', 'accounts',
      r => hit(r.account, r.category, r.person, r.note),
      r => r.account,
      r => join([r.type === 'out' ? 'خرچ' : 'آمدنی', r.category, r.person,
        r.amount ? `رقم ${r.amount}` : ''])],
    ['kitchen', 'kitchen', 'kitchen',
      r => hit(r.item, r.note),
      r => r.item,
      r => join([r.kind, r.qty ? `مقدار ${r.qty}` : '',
        r.amount ? `رقم ${r.amount}` : ''])],
    ['maintenance', 'maintenance', 'maintenance',
      r => hit(r.problem, r.location, r.assignedTo, r.parts, r.note),
      r => r.problem,
      r => join([r.location, r.status, r.assignedTo])],
    ['variety', 'varieties', 'stock',
      r => hit(r.name, r.nameEn),
      r => r.name,
      r => join([r.nameEn, r.category])],
    ['khatagate', 'khatagates', 'misc',
      r => hit(r.contractor, r.mobile, r.type, r.gateNo,
        ...(r.items || []).map(i => i.name)),
      r => `${r.type} گیٹ ${r.gateNo ?? '—'} — ${r.contractor || ''}`,
      r => join([(r.items || []).map(i => `${i.name} ${i.qty}${i.unit || ''}`).join(', '),
        r.total ? `رقم ${r.total}` : '', r.mobile])],
    ['kanta', 'kanta', 'kanta',
      r => hit(r.parchiNo, r.gateNo, r.vehicle, r.party, r.product, r.productCode, r.partyCode, r.variety, r.operator, r.note),
      r => `کانٹا پرچی ${r.parchiNo ?? '—'} — ${r.party || ''}`,
      r => join([r.vehicle, r.product || r.variety,
        r.gateNo ? `گیٹ نمبر ${r.gateNo}` : '',
        r.netWeightKg != null ? `خالص ${r.netWeightKg} کلو` : 'دوسرا وزن باقی',
        r.maund != null ? `${r.maund} من` : ''])],
    ['packing', 'packing', 'packing',
      r => hit(r.brand, r.variety, r.riceType, r.grade, r.bardanaType, r.contractor, r.note, r.sizeKg),
      r => `پیکنگ — ${r.brand || r.riceType || r.variety || ''}`,
      r => join([r.riceType, r.grade, r.bags ? `${r.bags} بوری` : '',
        r.sizeKg ? `${r.sizeKg} کلو` : '', r.bardanaType])],
    ['lab', 'lab', 'lab',
      r => hit(r.gateNo, r.party, r.variety, r.resultGrade, r.labPerson, r.note,
        r.lotNo, r.grade, r.riceType, r.location, r.chhattaNo, r.aroma),
      r => `لیب ${r.sampleKind === 'rice' ? 'چاول' : 'دھان'} — لاٹ ${r.lotNo || '—'} گیٹ ${r.gateNo ?? '—'} ${r.party || ''}`,
      r => join([r.variety, r.riceType, r.grade,
        r.moisture != null ? `موئسچر ${r.moisture}%` : '',
        r.broken ? `ٹوٹا ${r.broken}%` : '', r.bags ? `${r.bags} بوریاں` : '',
        r.location, r.chhattaNo ? `چھٹہ ${r.chhattaNo}` : '', r.labPerson])],
    ['repair', 'repair', 'repair',
      r => hit(r.item, r.takenBy, r.workshop, r.party, r.destination,
        r.gateNo, r.reason, r.status, r.note,
        ...(r.items || []).map(x => x.name)),
      r => `مرمت گیٹ ${r.gateNo ?? '—'} — ${r.item}`,
      r => join([r.status === 'returned' ? 'واپس آ گیا' : 'باقی — مرمت پر ہے',
        r.party, r.takenBy, r.destination || r.workshop,
        r.expectedReturn ? `واپسی متوقع ${r.expectedReturn}` : '',
        r.cost ? `خرچ ${r.cost}` : ''])],
    ['udhaar', 'udhaar', 'udhaar',
      r => hit(r.person, r.item, r.mobile, r.gateNo, r.destination,
        r.status, r.note),
      r => `ادھار گیٹ ${r.gateNo ?? '—'} — ${r.person} ${r.item || ''}`,
      r => join([r.status === 'returned' ? 'واپس آ گیا' : 'باقی — ادھار ہے',
        r.amount ? `رقم ${r.amount}` : '', r.qty ? `تعداد ${r.qty}` : '',
        r.expectedReturn ? `واپسی متوقع ${r.expectedReturn}` : ''])],
    ['staff', 'staff', 'attendance',
      r => hit(r.name, r.mobile, r.role),
      r => r.name,
      r => join([r.role, r.mobile])],
    ['kitchenitem', 'kitchenitems', 'kitchen',
      r => hit(r.name, r.unit),
      r => r.name,
      r => join(['کچن چیز', r.unit])],
    ['khatapayment', 'khatapayments', 'misc',
      r => hit(r.contractor, r.mobile, r.type, r.method, r.note),
      r => `${khataLabelOf(khataType(r.type))} ادائیگی — ${r.contractor || ''}`,
      r => join([r.amount ? `رقم ${r.amount}` : '', r.method, r.mobile, r.note])],
    ['stockmove', 'stockmoves', 'stock',
      r => hit(r.variety, r.kind, r.party, r.note),
      r => `${r.variety || 'اسٹاک'} — ${r.kind === 'crush' ? 'کرشنگ' : r.kind === 'out' ? 'نکاس' : r.kind || ''}`,
      r => join([r.bags ? `${r.bags} بوری` : '', r.fromLocation, r.toLocation,
        r.chhataNumber ? `چھٹہ نمبر ${r.chhataNumber}` : ''])],
    ['request', 'requests', 'work',
      r => hit(r.contractor, r.type, r.note, r.status),
      r => `درخواست — ${r.contractor || ''} ${r.type || ''}`,
      r => join([r.qty ? `${r.qty} بوری` : '', r.status, r.note])],
    ['message', 'messages', 'messages',
      r => hit(r.text, r.fromName, r.toName, r.from, r.to),
      r => `پیغام — ${r.fromName || r.from || ''}`,
      r => join([r.toName || r.to, String(r.text || '').slice(0, 80)])],
    ['galleryfolder', 'galleryfolders', 'gallery',
      r => hit(r.name, r.note),
      r => r.name,
      r => r.note || ''],
    ['officedoc', 'officedocs', 'accounts',
      r => hit(r.title, r.kind, r.note,
        (r.paragraphs || []).map(x => x.text).join(' ')),
      r => r.title || 'دستاویز',
      r => r.kind === 'doc' ? 'Word دستاویز / Word Document'
        : 'Excel شیٹ / Excel Sheet'],
    ['gallery', 'gallery', 'gallery',
      r => hit(r.title, r.note),
      r => r.title || 'تصویر',
      r => r.note || ''],
  ];
  const results = [];
  const push = (type, module, r, title, subtitle, extra = {}) =>
    results.push({ type, module, id: r.id, title: String(title || ''),
      subtitle: String(subtitle || ''), date: r.date || null,
      gateNo: r.gateNo ?? null, createdAt: addedAt(r) || null,
      _sort: { createdAt: addedAt(r), date: r.date || '', id: r.id }, ...extra });
  for (const [type, collection, module, match, title, subtitle] of SOURCES) {
    if (collection === 'khatagates' || collection === 'khatapayments'
      ? !canAnyKhata(user) : !can(user, permModule(collection))) continue;
    if (collection === 'udhaar' && !udhaarVisibleTo(user)) continue;
    let rows = scopeRows(user, collection, searchItems(collection));
    // Messages are private: only own sent/received (admin sees all).
    if (collection === 'messages' && !isAdmin(user))
      rows = rows.filter(r => r.from === user.username || r.to === user.username);
    for (const r of rows) {
      if (collection === 'khatagates') {
        // Deep: every khata item is its own result (پیاز kab kab aaya,
        // kis gate par, kitna), latest added first after global sort.
        const label = khataLabelOf(khataType(r.type));
        let itemHit = false;
        for (const it of (r.items || [])) {
          if (!hit(it.name, it.vehicle, it.parchiNo, it.party,
              it.brand, it.bardanaType)) continue;
          itemHit = true;
          push('khataitem', khataPermOf(r), r, it.name, join([
            label, r.gateNo != null ? `گیٹ نمبر ${r.gateNo}` : '',
            it.vehicle || '', it.parchiNo ? `پرچی ${it.parchiNo}` : '',
            it.party || '', it.brand || '',
            it.sizeKg ? `${it.sizeKg} کلو` : '',
            it.qty ? `${it.qty} ${it.unit || ''}`.trim() : '',
            it.rate ? `ریٹ ${it.rate}` : '',
            it.amount ? `رقم ${it.amount}` : '',
            khataGoodsOnly(khataType(r.type)) ? '' : r.contractor]),
            { khataType: khataType(r.type), item: it.name,
              qty: it.qty ?? null, unit: it.unit || '',
              rate: it.rate ?? null, amount: it.amount ?? null });
        }
        // Gate-level result only when the gate itself matched (contractor,
        // gate number, mobile…), not merely one of its items.
        if (!itemHit && match(r))
          push(type, khataPermOf(r), r, title(r), subtitle(r),
            { khataType: khataType(r.type) });
        continue;
      }
      if (match(r))
        push(type, collection === 'khatapayments' ? khataPermOf(r) : module,
          r, title(r), subtitle(r),
          collection === 'khatapayments' ? { khataType: khataType(r.type) } : {});
    }
  }
  if (isAdmin(user)) {
    for (const u of visibleUsers(db.prepare('SELECT * FROM users ORDER BY id').all()))
      if (hit(u.name, u.username, u.role))
        results.push({ type: 'user', module: 'admin', id: u.id, title: u.name,
          subtitle: join([u.username, u.role, u.active ? '' : 'بند']),
          date: null, gateNo: null, createdAt: u.created || null,
          _sort: { createdAt: u.created || '', date: '', id: u.id } });
  }
  // Latest added first across EVERYTHING, then older — one tarteeb.
  results.sort((a, b) => latestFirst(a._sort, b._sort));
  return maskSuper(results.slice(0, 50).map(({ _sort, ...r }) => r));
}

// ---------- AI section: ask about mill data (local answers) ----------
// No external AI call and no API key needed for local answers: the
// answer is built from THIS mill's own data, permission-aware through
// dashboardOwner()/globalSearch()/pubRates(). Admin may later set a
// Muse/ChatGPT key on the server (settings.ai) for external AI.
function aiPrediction(user) {
  // Simple honest prediction from the last 14 days of actual movement:
  // remaining bags / average bags used per day = days left. No made-up
  // numbers: with no recent movement it says so plainly.
  const since = todayStr(-13);
  const moves = stockMoves().filter(m => (m.date || '') >= since);
  const gates = items('gate').filter(g => (g.date || '') >= since);
  const flow = stockFlow(todayStr(0));
  const perDay = rows => round3(rows.reduce((a, r) => a + (+r.bags || 0), 0) / 14);
  const paddyUse = perDay(moves.filter(m =>
    (m.category || 'paddy') === 'paddy' && ['crush','out'].includes(m.kind)));
  const riceOut = perDay(gates.filter(g =>
    g.direction === 'out' && g.category === 'rice'));
  const paddyIn = perDay(gates.filter(g =>
    g.direction === 'in' && (g.category || 'paddy') === 'paddy'));
  const days = (rem, use) => use > 0 ? Math.floor(rem / use) : null;
  const pd = days(flow.paddy.remainingBags, paddyUse);
  const rd = days(flow.rice.remainingBags, riceOut);
  const num = n => Number(n || 0).toLocaleString('en-US');
  const lineUr = (label, rem, use, d) => d === null
    ? `${label}: باقی ${num(rem)} بوریاں۔ پچھلے 14 دن میں استعمال درج نہیں، اس لیے دنوں کی پیش گوئی نہیں ہو سکتی۔`
    : `${label}: باقی ${num(rem)} بوریاں، روزانہ اوسط استعمال ${num(use)} بوریاں — اسی رفتار سے تقریباً ${num(d)} دن چلے گا۔`;
  const lineEn = (label, rem, use, d) => d === null
    ? `${label}: ${num(rem)} bags left. No use recorded in the last 14 days, so no day prediction.`
    : `${label}: ${num(rem)} bags left, average use ${num(use)} bags/day — about ${num(d)} days at this speed.`;
  return { source: 'local', prediction: {
      paddyRemainingBags: flow.paddy.remainingBags, paddyUsePerDay: paddyUse,
      paddyDaysLeft: pd, paddyArrivalPerDay: paddyIn,
      riceRemainingBags: flow.rice.remainingBags, riceOutPerDay: riceOut,
      riceDaysLeft: rd, basedOnDays: 14 },
    answerUr: 'پیش گوئی (پچھلے 14 دن کے اصل حساب سے):\n' +
      lineUr('دھان', flow.paddy.remainingBags, paddyUse, pd) + '\n' +
      lineUr('چاول', flow.rice.remainingBags, riceOut, rd) +
      `\nدھان آمد اوسط: روزانہ ${num(paddyIn)} بوریاں۔`,
    answerEn: 'Prediction (from the last 14 days of actual data):\n' +
      lineEn('Paddy', flow.paddy.remainingBags, paddyUse, pd) + '\n' +
      lineEn('Rice', flow.rice.remainingBags, riceOut, rd) +
      `\nAverage paddy arrival: ${num(paddyIn)} bags/day.` };
}
function aiAsk(user, rawQ) {
  const q = String(rawQ || '').trim();
  const ql = q.toLowerCase();
  const has = (...ws) => ws.some(w => ql.includes(w));
  const num = n => Number(n || 0).toLocaleString('en-US');
  const denied = kind => ({ source:'local', denied: kind,
    answerUr:'یہ معلومات آپ کے لیے بند ہیں۔ ایڈمن سے اجازت لیں۔',
    answerEn:'This information is not allowed for you. Ask the admin.' });
  if (!aiVisibleTo(user) || aiBlocked(user)) return denied('ai');
  if (!q) return { answerUr: 'سوال لکھیں یا بول کر پوچھیں۔', answerEn: 'Type or speak your question.', source: 'local' };
  if (has('پیش گوئی','prediction','predict','کب ختم','کتنے دن','days left','ختم ہو')) {
    if (!aiInfoAllowed(user,'prediction') || !can(user,'dashboard'))
      return denied('prediction');
    return aiPrediction(user);
  }
  if (has('پیسے','رقم','بقایا','money','balance','cash','نقد','بینک')) {
    if (!aiInfoAllowed(user,'money') || !can(user,'accounts'))
      return denied('money');
    const a = accountsSummary();
    return { source:'local',
      answerUr:`کل بیلنس ${num(a.balance)} روپے۔ آیا ${num(a.in.total)}، گیا ${num(a.out.total)}۔ آج آیا ${num(a.in.today)}، آج گیا ${num(a.out.today)}۔`,
      answerEn:`Total balance Rs ${num(a.balance)}. In ${num(a.in.total)}, out ${num(a.out.total)}. Today in ${num(a.in.today)}, today out ${num(a.out.today)}.` };
  }
  if (has('rate','ریٹ','نرخ','قیمت')) {
    if (!aiInfoAllowed(user,'rates')) return denied('rates');
    const r = pubRates();
    return { source:'local', answerUr: r.length
      ? 'آج کے ریٹ فی من: ' + r.map(x => `${x.name} ${num(x.rate)} روپے`).join('، ')
      : 'ابھی کوئی ریٹ درج نہیں ہے۔',
      answerEn: r.length ? 'Today rates per maund: ' + r.map(x => `${x.nameEn||x.name} Rs ${num(x.rate)}`).join(', ') : 'No rates entered yet.' };
  }
  if (has('stock','اسٹاک','دھان','paddy','چاول','rice','کتنا پڑا','بچا')) {
    if (!aiInfoAllowed(user,'stock')) return denied('stock');
    if (!can(user,'dashboard')) return { source:'local',
      answerUr:'آپ کو اسٹاک دیکھنے کی اجازت نہیں ہے۔', answerEn:'You do not have stock permission.' };
    const d = dashboardOwner(todayStr(0), user);
    const p=d.paddy||{}, r=d.rice||{};
    return { source:'local',
      answerUr:`دھان اسٹاک ${num(p.totalMaund)} من (${num(p.totalKg)} کلو، ${num(p.totalBags)} بوری)۔ چاول اسٹاک ${num(r.totalMaund)} من (${num(r.totalKg)} کلو، ${num(r.totalBags)} بوری)۔`,
      answerEn:`Paddy stock ${num(p.totalMaund)} maund (${num(p.totalKg)} kg). Rice stock ${num(r.totalMaund)} maund (${num(r.totalKg)} kg).` };
  }
  if (has('today','آج','روز','daily','رپورٹ')) {
    if (!aiInfoAllowed(user,'todayReport')) return denied('todayReport');
    const d = dailyReportSummary(todayStr(0));
    return { source:'local', answerUr: d.textUr || 'آج کی رپورٹ تیار نہیں۔',
      answerEn: d.textEn || d.textUr || 'Today report not ready.' };
  }
  if (!aiInfoAllowed(user,'search')) return denied('search');
  // Fallback: search mill data for the words in the question.
  const stop = new Set(['کتنا','کتنی','ہے','کا','کی','کے','میں','what','how','much','is','the','of','show','tell']);
  const terms = q.split(/\s+/).filter(w => w.length>2 && !stop.has(w.toLowerCase()));
  let results = [];
  for (const t of terms) { results = globalSearch(user, t); if (results.length) break; }
  if (results.length) return { source:'local', results: results.slice(0,10),
    answerUr:'یہ معلومات ملیں:\n' + results.slice(0,10).map(r=>`• ${r.title}${r.subtitle?' — '+r.subtitle:''}`).join('\n'),
    answerEn:'Found:\n' + results.slice(0,10).map(r=>`• ${r.title}${r.subtitle?' — '+r.subtitle:''}`).join('\n') };
  return { source:'local',
    answerUr:'اس سوال کا جواب مل کے ڈیٹا میں نہیں ملا۔ اسٹاک، آج کے ریٹ، آج کی رپورٹ، یا کسی پارٹی/گیٹ/گاڑی کا نام لکھ کر پوچھیں۔ بڑے سوال کے لیے Muse AI یا ChatGPT کھولیں۔',
    answerEn:'No answer found in mill data. Ask about stock, rates, today report, or a party/gate/vehicle name. For bigger questions open Muse AI or ChatGPT.' };
}

// ---------- AI data entry (voice / text / photo command) ----------
// Admin gave AI data-entry control (default ON, fix54). A spoken/typed
// command like "پارٹی احمد کائنات 100 بوری آمد ہودی پر" is parsed and
// entered as a real gate pass (stock auto-updates). A photo is attached
// to the entry; if details are missing the photo+command are saved as a
// pending AI draft and AI asks for the missing pieces — nothing fake is
// entered. Reading a photo by itself needs an external AI key later.
const urduDigits = t => String(t || '')
  .replace(/[۰-۹]/g, d => '۰۱۲۳۴۵۶۷۸۹'.indexOf(d))
  .replace(/[٠-٩]/g, d => '٠١٢٣٤٥٦٧٨٩'.indexOf(d))
  .replace(/,/g, '');
function parseAiEntry(body) {
  const cmd = urduDigits(body.command || body.text || '').trim();
  const low = cmd.toLowerCase();
  const numNear = re => { const m = cmd.match(re); return m ? Number(m[1]) : 0; };
  let variety = cleanStr(body.variety, 60);
  if (!variety) {
    const vars = items('varieties')
      .sort((a, b) => String(b.name).length - String(a.name).length);
    const hit = vars.find(v => (v.name && cmd.includes(v.name)) ||
      (v.nameEn && low.includes(String(v.nameEn).toLowerCase())));
    if (hit) variety = hit.name;
    else if (/کائنات|kainat/i.test(cmd)) variety = 'کائنات';
    else if (/سیلہ|sela/i.test(cmd)) variety = 'سیلہ';
    else if (/اسٹیم|steam/i.test(cmd)) variety = 'اسٹیم';
    else if (/سپر|super/i.test(cmd)) variety = 'سپر';
  }
  let party = cleanStr(body.party, 80);
  if (!party) {
    const m = cmd.match(/(?:پارٹی|party)\s*[:：]?\s*([^\d،,]+?)(?=\s+(?:\d|بوری|کلو|من|گاڑی|ہودی|شیڈ|ریٹ|دھان|چاول|آمد|نکاسی|آیا|آئی|گیا|گئی)|$)/i);
    if (m) party = m[1].trim().replace(/\s+(آیا|آئی|گیا|گئی|ہے)$/, '').trim();
  }
  let bags = Number(body.bags) || numNear(/(\d+(?:\.\d+)?)\s*(?:بوریاں|بوری|تھیلے|تھیلا|bags?)/i);
  let totalKg = Number(body.totalKg) || numNear(/(\d+(?:\.\d+)?)\s*(?:کلوگرام|کلو|kg)/i);
  const maund = numNear(/(\d+(?:\.\d+)?)\s*(?:من|maund)(?!\s*(?:ریٹ|روپے))/i);
  if (!totalKg && maund && !/فی\s*من/.test(cmd)) totalKg = maund * KG_PER_MAUND;
  if (!bags && totalKg) bags = round3(totalKg / KG_PER_MAUND);
  const ratePerMaund = Number(body.ratePerMaund) ||
    numNear(/ریٹ\s*[:：]?\s*(\d+(?:\.\d+)?)/) ||
    numNear(/(\d+(?:\.\d+)?)\s*روپے\s*فی\s*من/);
  const vehicle = cleanStr(body.vehicle, 30) ||
    (cmd.match(/\b[A-Za-z]{2,3}[- ]?\d{2,4}\b/) || [''])[0];
  const direction = ['in','out'].includes(body.direction) ? body.direction
    : /نکاسی|نکاس|بھیجا|گیا|گئی|nikasi|\bout\b/i.test(cmd) ? 'out' : 'in';
  const varRow = variety ? findVariety(variety) : null;
  const category = ['paddy','rice','byproduct','other'].includes(body.category)
    ? body.category
    : (/چاول|rice/i.test(cmd) || varRow?.category === 'rice') ? 'rice' : 'paddy';
  const location = body.location || (/ہودی|hodi/i.test(cmd) ? 'hodi'
    : /شیڈ|shed/i.test(cmd) ? 'shed' : null);
  const chhataNumber = body.chhataNumber ??
    (numNear(/چھٹہ\s*(?:نمبر)?\s*(\d+)/) || null);
  return { date: DATE_RE.test(body.date || '') ? body.date : todayStr(0),
    direction, category, variety, goods: cleanStr(body.goods, 80) || variety,
    party, bags, totalKg, ratePerMaund, vehicle, location, chhataNumber,
    bagSizeKg: Number(body.bagSizeKg) || (bags && totalKg ? round3(totalKg / bags) : 40),
    command: cmd };
}

// fix57: Google Gemini (free tier) reads a photo (parchi/gate slip)
// and extracts entry fields. Key lives only on server (ai_api_key).
async function geminiExtract(photo, command) {
  const key = db.prepare("SELECT v FROM meta WHERE k='ai_api_key'").get()?.v;
  if (!key || !photo) return null;
  const m = String(photo).match(/^data:([^;]+);base64,(.+)$/);
  if (!m) return null;
  try {
    const r = await fetch('https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'x-goog-api-key': key },
      body: JSON.stringify({ contents: [{ parts: [
        { text: 'Read this rice mill gate slip/parchi photo. Reply ONLY JSON: {"party":"","variety":"","bags":0,"totalKg":0,"vehicle":"","ratePerMaund":0}. Urdu names as written. Command: ' + (command || '') },
        { inline_data: { mime_type: m[1], data: m[2] } },
      ] }] }),
    });
    if (!r.ok) return null;
    const j = await r.json();
    const text = j.candidates?.[0]?.content?.parts?.map(x => x.text || '').join('') || '';
    const jm = text.match(/\{[\s\S]*\}/);
    return jm ? JSON.parse(jm[0]) : null;
  } catch { return null; }
}
async function aiEntry(user, body) {
  // fix56: AI adds kitchen/misc items by voice/text, e.g.
  // "کچن میں پیاز 10 کلو 500 روپے شامل کرو".
  const rawCmd = urduDigits(body.command || body.text || '').trim();
  const kitchenItems = ['پیاز','آلو','ٹماٹر','آٹا','چینی','چائے','دودھ','گھی','تیل','نمک','مرچ','چاول','دال','سبزی','گوشت','انڈے','لہسن','ادرک'];
  const kItem = kitchenItems.find(i => rawCmd.includes(i));
  if (kItem && /کچن|شامل|ایڈ|add/i.test(rawCmd) && !/بوری|گیٹ/.test(rawCmd)) {
    const qty = Number((rawCmd.match(/(\d+(?:\.\d+)?)\s*(?:کلو|kg)/i) || [])[1]) || 0;
    const amount = Number((rawCmd.match(/(\d+(?:\.\d+)?)\s*(?:روپے|rs)/i) || [])[1]) || 0;
    const item = addItem('kitchen', { date: todayStr(0), item: kItem,
      kind: 'ration', qty, amount, meals: 0,
      note: 'AI اندراج: ' + rawCmd.slice(0, 200) });
    audit(user.username, 'ai_entry', { module: 'kitchen', id: item.id, item: kItem });
    return { created: true, item,
      answerUr: `کچن میں شامل کر دیا: ${kItem}${qty ? ' ' + qty + ' کلو' : ''}${amount ? '، ' + amount + ' روپے' : ''}۔`,
      answerEn: `Added to kitchen: ${kItem}.` };
  }
  if (body.photo && getSettings().ai.provider === 'gemini') {
    const g = await geminiExtract(body.photo, rawCmd);
    if (g) body = { ...g, ...Object.fromEntries(Object.entries(body).filter(([,v]) => v !== '' && v != null)) };
  }
  const parsed = parseAiEntry(body || {});
  const photo = typeof body.photo === 'string' && body.photo.length < 8e6
    ? body.photo : null;
  const needs = [];
  if (!parsed.party) needs.push('party');
  if (!parsed.variety && !parsed.goods) needs.push('variety');
  if (!(parsed.bags > 0) && !(parsed.totalKg > 0)) needs.push('bags');
  const needUr = { party: 'پارٹی کا نام', variety: 'ورائٹی (مثلاً کائنات/سپر)',
    bags: 'بوریاں یا وزن' };
  if (needs.length) {
    let draftId = null;
    if (photo) draftId = addItem('aidrafts', { date: parsed.date,
      command: parsed.command, photo, parsed, needs, status: 'pending',
      createdBy: user.username, createdAt: nowISO() }).id;
    return { created: false, needs, parsed, draftId,
      answerUr: (photo ? 'تصویر محفوظ کر لی ہے۔ ' : '') +
        'اندراج کے لیے یہ باقی ہے: ' + needs.map(n => needUr[n]).join('، ') +
        '۔ بول کر یا لکھ کر مکمل بتا دیں، پھر اندراج ہو جائے گا۔',
      answerEn: (photo ? 'Photo saved. ' : '') +
        'Still needed for entry: ' + needs.join(', ') +
        '. Say or type the missing details and it will be entered.' };
  }
  const v = validateItem('gate', { ...parsed, photo,
    note: 'AI اندراج' + (parsed.command ? ': ' + parsed.command.slice(0, 200) : '') });
  if (typeof v === 'string') return { created: false, needs: [], parsed,
    error: v, answerUr: 'اندراج نہیں ہو سکا: ' + v,
    answerEn: 'Entry failed: ' + v };
  const { item } = createGatePass(user, { ...v, aiEntry: true,
    aiCommand: parsed.command.slice(0, 300) });
  audit(user.username, 'ai_entry', { module: 'gate', id: item.id,
    gateNo: item.gateNo, party: item.party, variety: item.variety });
  return { created: true, item, parsed,
    answerUr: `اندراج ہو گیا۔ گیٹ نمبر ${item.gateNo}: ${item.party} — ${item.variety || item.goods}، ${item.bags} بوریاں، ${item.maund} من۔ اسٹاک خود تازہ ہو گیا ہے۔`,
    answerEn: `Entered. Gate ${item.gateNo}: ${item.party} — ${item.variety || item.goods}, ${item.bags} bags, ${item.maund} maund. Stock updated automatically.` };
}

// ---------- summaries ----------
const tpt = (rows, field = 'qty') => { const today = todayStr(0);
  const sum = rs => rs.reduce((s, r) => s + (+r[field] || 0), 0);
  return { today: sum(rows.filter(r => r.date === today)),
    previous: sum(rows.filter(r => r.date < today)), total: sum(rows),
    yesterday: sum(rows.filter(r => r.date === todayStr(-1))) }; };

function accountsSummary() {
  const rows = items('accounts');
  const names = [...new Set([...items('accountdefs').map(a => a.name),
    ...rows.map(r => r.account)])];
  const perAccount = names.map(name => {
    const rs = rows.filter(r => r.account === name);
    const inn = rs.filter(r => r.type === 'in'), out = rs.filter(r => r.type === 'out');
    const sum = x => x.reduce((s, r) => s + (+r.amount || 0), 0);
    return { name, in: tpt(inn, 'amount'), out: tpt(out, 'amount'),
      balance: sum(inn) - sum(out) };
  });
  return { perAccount, balance: perAccount.reduce((s, a) => s + a.balance, 0),
    in: tpt(rows.filter(r => r.type === 'in'), 'amount'),
    out: tpt(rows.filter(r => r.type === 'out'), 'amount') };
}
function storeSummary() {
  const entries = items('store');
  const perItem = items('storeitems').map(it => {
    const rs = entries.filter(r => r.item === it.name);
    const sum = (kind) => rs.filter(r => r.kind === kind).reduce((s, r) => s + (+r.qty || 0), 0);
    const balance = (+it.opening || 0) + sum('in') - sum('issue') + sum('return');
    return { id: it.id, name: it.name, unit: it.unit, opening: it.opening,
      in: sum('in'), issued: sum('issue'), returned: sum('return'), balance,
      lowLevel: it.lowLevel, low: balance <= (+it.lowLevel || 0) };
  });
  return { perItem, lowStock: perItem.filter(i => i.low) };
}
function labourSummary(user) {
  const rows = scopeRows(user, 'labour', items('labour'));
  const shares = isAdmin(user) ? items('workshares').filter(s => s.personType === 'labour')
    : (user.role === 'labour' ? ownShares(user) : []);
  const names = [...new Set([...rows.map(r => r.labourer),
    ...shares.map(s => s.person)].filter(Boolean))];
  const perLabourer = names.map(name => {
    const rs = rows.filter(r => r.labourer === name);
    const sh = shares.filter(s => s.person === name);
    const earnRows = [...rs.map(r => ({ date: r.date, amount: +r.wage || 0 })),
      ...sh.map(s => ({ date: s.date, amount: +s.amount || 0 }))];
    const payable = earnRows.reduce((s, r) => s + r.amount, 0);
    const advances = rs.reduce((s, r) => s + (+r.advance || 0), 0);
    const def = items('labourers').find(l => l.name === name);
    return { name, contractor: def ? def.contractor : (rs[0]?.contractor || ''),
      rate: def ? def.rate : null, workType: def ? def.workType : null,
      earning: tpt(earnRows, 'amount'), qty: tpt([...rs, ...sh]),
      presentDays: rs.filter(r => r.present).length,
      payable, advances, balance: payable - advances };
  });
  return { perLabourer,
    payable: perLabourer.reduce((s, l) => s + l.payable, 0),
    advances: perLabourer.reduce((s, l) => s + l.advances, 0),
    balance: perLabourer.reduce((s, l) => s + l.balance, 0) };
}
function kitchenSummary() {
  const rows = items('kitchen');
  const month = todayStr(0).slice(0, 7);
  const m = rows.filter(r => (r.date || '').startsWith(month));
  return { expense: tpt(rows, 'amount'), meals: tpt(rows, 'meals'),
    month, monthExpense: m.reduce((s, r) => s + (+r.amount || 0), 0),
    monthMeals: m.reduce((s, r) => s + (+r.meals || 0), 0) };
}
function maintenanceSummary() {
  const rows = items('maintenance');
  return { pending: rows.filter(r => r.status === 'pending').length,
    inProgress: rows.filter(r => r.status === 'in_progress').length,
    done: rows.filter(r => r.status === 'done').length,
    cost: tpt(rows, 'cost') };
}
function boriSummary(user) {
  const rows = scopeRows(user, 'bori', items('bori'));
  const bills = scopeRows(user, 'bills', items('bills'));
  const pays = scopeRows(user, 'payments', items('payments'));
  const names = [...new Set(rows.map(r => r.worker).filter(Boolean))];
  const perWorker = names.map(name => {
    const rs = rows.filter(r => r.worker === name);
    const bill = rs.reduce((s, r) => s + (+r.amount || 0), 0) +
      bills.filter(r => r.contractor === name).reduce((s, r) => s + (+r.amount || 0), 0);
    const paid = pays.filter(r => r.contractor === name).reduce((s, r) => s + (+r.amount || 0), 0);
    return { name, bags: tpt(rs), bill, paid, balance: bill - paid };
  });
  return { perWorker, bags: tpt(rows),
    bill: perWorker.reduce((s, w) => s + w.bill, 0),
    paid: perWorker.reduce((s, w) => s + w.paid, 0),
    balance: perWorker.reduce((s, w) => s + w.balance, 0) };
}
function summary(user) {
  const today = todayStr(0);
  const work = scopeRows(user, 'work', items('work'));
  const byType = {};
  for (const t of WORK_TYPES) { const rs = work.filter(w => w.type === t);
    byType[t] = { ...tpt(rs), kg: tpt(rs, 'totalKg') }; }
  const bills = scopeRows(user, 'bills', items('bills'));
  const pays = scopeRows(user, 'payments', items('payments'));
  const shares = items('workshares');
  const names = [...new Set([...work, ...bills, ...pays].map(r => r.contractor).filter(Boolean))];
  const contractors = names.map(name => {
    const cw = work.filter(r => r.contractor === name);
    const per = t => { const rs = cw.filter(r => r.type === t);
      return { ...tpt(rs), kg: tpt(rs, 'totalKg') }; };
    const bill = bills.filter(r => r.contractor === name).reduce((s, r) => s + (+r.amount || 0), 0);
    const paid = pays.filter(r => r.contractor === name).reduce((s, r) => s + (+r.amount || 0), 0);
    const def = items('contractors').find(c => c.name === name);
    return { name, id: def ? def.id : null, level: def ? def.level : null,
      parentId: def ? def.parentId : null, rates: def ? def.rates : {},
      unloading: per('unloading'), loading: per('loading'),
      processing: per('processing'), packing: per('packing'), bori: per('bori'),
      workAmount: cw.reduce((s, r) => s + (+r.amount || 0), 0) +
        shares.filter(s => s.person === name).reduce((s, r) => s + (+r.amount || 0), 0),
      bill, paid, balance: bill - paid };
  });
  const gateRows = items('gate').filter(g => g.date === today);
  const out = { today, byType, contractors,
    counts: { stock: items('stock').length,
      contractors: items('contractors').length,
      unpaidBills: bills.filter(b => b.status !== 'paid').length,
      gateIn: gateRows.filter(g => g.direction === 'in').length,
      gateOut: gateRows.filter(g => g.direction === 'out').length,
      nextGateNo: nextGateNo(today) } };
  if (can(user, 'stock')) out.stockBoard = stockBoard();
  if (can(user, 'accounts')) out.accounts = accountsSummary();
  if (can(user, 'store')) out.store = storeSummary();
  if (can(user, 'labour')) out.labour = labourSummary(user);
  if (can(user, 'kitchen')) out.kitchen = kitchenSummary();
  if (can(user, 'maintenance')) out.maintenance = maintenanceSummary();
  if (can(user, 'bori')) out.bori = boriSummary(user);
  return out;
}

// ---------- daily work record ----------
function dailySummary(user, date) {
  const all = scopeRows(user, 'work', items('work'));
  const day = all.filter(r => r.date === date);
  const agg = rows => Object.fromEntries(WORK_TYPES.map(t => {
    const rs = rows.filter(r => r.type === t);
    return [t, { bags: rs.reduce((s, r) => s + (+r.qty || 0), 0),
      kg: rs.reduce((s, r) => s + (+r.totalKg || 0), 0), entries: rs.length }];
  }));
  const bySizeMap = {};
  for (const r of day) {
    if (!r.bagSizeKg) continue;
    const k = r.type + '|' + r.bagSizeKg;
    bySizeMap[k] = bySizeMap[k] || { type: r.type, bagSizeKg: r.bagSizeKg, bags: 0, kg: 0 };
    bySizeMap[k].bags += +r.qty || 0;
    bySizeMap[k].kg += +r.totalKg || 0;
  }
  const bySize = Object.values(bySizeMap)
    .sort((a, b) => a.type.localeCompare(b.type) || a.bagSizeKg - b.bagSizeKg);
  let entries = day;
  if (user.role === 'contractor' || user.role === 'labour') {
    const shares = ownShares(user).filter(s => s.date === date)
      .map(s => ({ id: s.id, workId: s.workId, date: s.date, type: s.type,
        contractor: s.person, qty: s.qty, rate: s.rate, amount: s.amount,
        bagSizeKg: s.bagSizeKg ?? null, totalKg: s.totalKg ?? null,
        isShare: true, mainContractor: s.contractor }));
    entries = [...day, ...shares];
  }
  return { date, totals: agg(day), previous: agg(all.filter(r => r.date < date)),
    cumulative: agg(all.filter(r => r.date <= date)),
    packingBySize: bySize.filter(x => x.type === 'packing')
      .map(({ bagSizeKg, bags, kg }) => ({ bagSizeKg, bags, kg })),
    bySize, entries };
}

// ---------- CSV ----------
const csvEsc = v => { const s = String(v ?? ''); return /[",\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s; };
function toCSV(headers, rows) {
  return '\uFEFF' + [headers.join(','), ...rows.map(r => headers.map(h => csvEsc(r[h])).join(','))].join('\r\n');
}
function parseCSV(text) {
  const rows = []; let row = [], cur = '', q = false;
  const s = String(text).replace(/^\uFEFF/, '');
  for (let i = 0; i < s.length; i++) {
    const c = s[i];
    if (q) { if (c === '"') { if (s[i+1] === '"') { cur += '"'; i++; } else q = false; } else cur += c; }
    else if (c === '"') q = true;
    else if (c === ',') { row.push(cur); cur = ''; }
    else if (c === '\n') { row.push(cur.replace(/\r$/, '')); rows.push(row); row = []; cur = ''; }
    else cur += c;
  }
  if (cur !== '' || row.length) { row.push(cur.replace(/\r$/, '')); rows.push(row); }
  return rows.filter(r => r.some(c => c.trim() !== ''));
}
const EXPORTS = {
  work: ['date','contractor','type','qty','bagSizeKg','totalKg','workers','rate','amount'],
  stock: ['date','gateNo','party','partyNumber','variety','category','name','qty','bags',
    'bagSizeKg','totalKg','maund','vehicles','unit','warehouse'],
  varieties: ['name','nameEn','category'],
  contractors: ['name','phone','username','level','parentId'],
  bills: ['date','contractor','title','amount','status'],
  payments: ['date','contractor','amount','method','note'],
  attendance: ['date','person','kind','time','note'],
  gate: ['gateNo','passId','date','direction','kind','party','partyNumber','goods','variety','ratePerMaund','ratePerKg','amount',
    'vehicles','bags','bagSizeKg','totalKg','maund','kantaParchiNo','accountantStatus','createdBy','note'],
  accounts: ['date','account','bankName','accountTitle','bankAccountNumber','type','category','amount','person','gateNo','note'],
  store: ['date','item','kind','qty','issuedTo','note'],
  storeitems: ['name','unit','opening','lowLevel'],
  labour: ['date','labourer','contractor','present','wage','advance','workType','qty','rate','amount'],
  labourers: ['name','contractor','phone','rate','workType','username'],
  kitchen: ['date','item','kind','qty','amount','meals','note'],
  maintenance: ['date','location','problem','status','assignedTo','cost','parts','note'],
  bori: ['date','worker','qty','rate','amount','note'],
  boriworkers: ['name','group','rate','username'],
  galleryfolders: ['name','note','createdBy'],
  contacts: ['name','mobile','department','note','createdBy'],
  gallery: ['folderId','title','date','note','createdBy'],
  khatagates: ['type','gateNo','date','contractor','contractorId','mobile','total','note'],
  khatapayments: ['type','date','contractor','contractorId','amount','method','note'],
  staff: ['name','role','mobile'],
  packing: ['date','variety','riceType','grade','sizeKg','bags','totalKg','totalMaund','bardanaType','brand'],
  kanta: ['date','gateNo','party','partyCode','product','productCode','variety','vehicle','bags','firstWeightKg','secondWeightKg','netWeightKg','maund','kgPerMaund','operator','note'],
  staffsalary: ['date','staff','kind','amount','advanceDeducted','note'],
  lab: ['date','sampleKind','gateNo','party','variety','riceType','grade','lotNo','location','chhattaNo','bags','kg','moisture','cut','dana','kharab','mittiKankar','kacha','khaliDana','lalDana','peelaDana','foreignMatter','broken','chalky','polish','phak','toot','lengthMm','aroma','resultGrade','labPerson','note'],
  repair: ['date','gateNo','item','qty','party','takenBy','workshop','destination','reason','expectedReturn','status','returnDate','returnGateNo','cost','paid','storeItem','returnNote','note'],
  udhaar: ['date','gateNo','person','mobile','kind','item','qty','amount','destination','expectedReturn','status','returnDate','returnGateNo','returnNote','note'],
};
const IMPORTABLE = ['stock','work','bills','payments','accounts','kitchen','maintenance','bori','labour','gate','contacts','storeitems','store','attendance','packing'];

// ---------- Excel .xlsx (zero deps: stored ZIP + inline strings) ----------
// Real formatted workbook: title, date range, Urdu/English headers,
// totals row, freeze panes, auto-filter, print titles. Windows + APK
// + browser all download/share the same file from the server.
const zlib = require('node:zlib');
const CRC_TABLE = (() => { const t = []; for (let n = 0; n < 256; n++) {
  let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
  t[n] = c >>> 0; } return t; })();
const crc32 = buf => { let c = 0xFFFFFFFF;
  for (const b of buf) c = CRC_TABLE[(c ^ b) & 0xFF] ^ (c >>> 8);
  return (c ^ 0xFFFFFFFF) >>> 0; };
function zipStore(files) { // files: [{name, data:Buffer}]
  const chunks = [], central = []; let offset = 0;
  for (const f of files) {
    const name = Buffer.from(f.name), crc = crc32(f.data);
    const head = Buffer.alloc(30);
    head.writeUInt32LE(0x04034b50, 0); head.writeUInt16LE(20, 4);
    head.writeUInt16LE(0x0800, 6); // UTF-8 names
    head.writeUInt32LE(crc, 14);
    head.writeUInt32LE(f.data.length, 18); head.writeUInt32LE(f.data.length, 22);
    head.writeUInt16LE(name.length, 26);
    chunks.push(head, name, f.data);
    const cen = Buffer.alloc(46);
    cen.writeUInt32LE(0x02014b50, 0); cen.writeUInt16LE(20, 4);
    cen.writeUInt16LE(20, 6); cen.writeUInt16LE(0x0800, 8);
    cen.writeUInt32LE(crc, 16);
    cen.writeUInt32LE(f.data.length, 20); cen.writeUInt32LE(f.data.length, 24);
    cen.writeUInt16LE(name.length, 28); cen.writeUInt32LE(offset, 42);
    central.push(cen, name);
    offset += 30 + name.length + f.data.length;
  }
  const cenBuf = Buffer.concat(central), end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(files.length, 8); end.writeUInt16LE(files.length, 10);
  end.writeUInt32LE(cenBuf.length, 12); end.writeUInt32LE(offset, 16);
  return Buffer.concat([...chunks, cenBuf, end]);
}
function unzipEntries(buf) {
  const out = {}; let i = 0;
  while (i + 30 <= buf.length && buf.readUInt32LE(i) === 0x04034b50) {
    const method = buf.readUInt16LE(i + 8);
    const size = buf.readUInt32LE(i + 18);
    const nameLen = buf.readUInt16LE(i + 26), extraLen = buf.readUInt16LE(i + 28);
    const name = buf.slice(i + 30, i + 30 + nameLen).toString();
    const start = i + 30 + nameLen + extraLen;
    let data = buf.slice(start, start + size);
    // Some writers put sizes only in central directory; fall back to scan.
    if (!size && method === 8) {
      const next = buf.indexOf(Buffer.from([0x50,0x4b,0x03,0x04]), start);
      data = buf.slice(start, next < 0 ? buf.length : next);
    }
    try { out[name] = method === 8 ? zlib.inflateRawSync(data) : data; }
    catch { /* skip unreadable entry */ }
    i = start + size;
    if (!size) break;
  }
  // Central-directory fallback (Excel/LibreOffice deflate with data
  // descriptors): walk central headers for offsets + compressed sizes.
  if (!Object.keys(out).some(k => k.includes('worksheets'))) {
    for (let j = 0; j + 46 <= buf.length; j++) {
      if (buf.readUInt32LE(j) !== 0x02014b50) continue;
      const method = buf.readUInt16LE(j + 10);
      const csize = buf.readUInt32LE(j + 20);
      const nameLen = buf.readUInt16LE(j + 28);
      const extraLen = buf.readUInt16LE(j + 30);
      const commentLen = buf.readUInt16LE(j + 32);
      const local = buf.readUInt32LE(j + 42);
      const name = buf.slice(j + 46, j + 46 + nameLen).toString();
      if (local + 30 <= buf.length && buf.readUInt32LE(local) === 0x04034b50) {
        const ln = buf.readUInt16LE(local + 26), le = buf.readUInt16LE(local + 28);
        const start = local + 30 + ln + le;
        const data = buf.slice(start, start + csize);
        try { out[name] = method === 8 ? zlib.inflateRawSync(data) : data; }
        catch { /* skip */ }
      }
      j += 46 + nameLen + extraLen + commentLen - 1;
    }
  }
  return out;
}
const xmlEsc = v => String(v ?? '').replace(/&/g,'&amp;').replace(/</g,'&lt;')
  .replace(/>/g,'&gt;').replace(/"/g,'&quot;');
const xmlUnesc = v => String(v ?? '').replace(/&lt;/g,'<').replace(/&gt;/g,'>')
  .replace(/&quot;/g,'"').replace(/&apos;/g,"'").replace(/&#(\d+);/g,
    (_, n) => String.fromCodePoint(+n)).replace(/&amp;/g,'&');
const colName = n => { let s = ''; n++; while (n > 0) {
  s = String.fromCharCode(65 + (n - 1) % 26) + s; n = Math.floor((n - 1) / 26); }
  return s; };
const XLSX_STYLES = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<numFmts count="2"><numFmt numFmtId="164" formatCode="#,##0.00"/>
<numFmt numFmtId="165" formatCode="#,##0.###"/></numFmts>
<fonts count="5">
<font><sz val="11"/><name val="Calibri"/></font>
<font><b/><sz val="16"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
<font><sz val="11"/><color rgb="FF555555"/><name val="Calibri"/></font>
<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>
<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>
<fills count="4"><fill><patternFill patternType="none"/></fill>
<fill><patternFill patternType="gray125"/></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FF046A38"/></patternFill></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FFF2C14E"/></patternFill></fill></fills>
<borders count="2"><border/><border>
<left style="thin"><color rgb="FFD9D9D9"/></left><right style="thin"><color rgb="FFD9D9D9"/></right>
<top style="thin"><color rgb="FFD9D9D9"/></top><bottom style="thin"><color rgb="FFD9D9D9"/></bottom>
</border></borders>
<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="8">
<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1"/>
<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>
<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>
<xf numFmtId="0" fontId="3" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1"><alignment horizontal="center" wrapText="1"/></xf>
<xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1"/>
<xf numFmtId="165" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1"/>
<xf numFmtId="0" fontId="4" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1"/>
<xf numFmtId="164" fontId="4" fillId="3" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyNumberFormat="1"/>
</cellXfs></styleSheet>`;
function sheetXml(sheet, lang) {
  const cols = sheet.headers;
  const last = colName(Math.max(0, cols.length - 1));
  const cell = (r, c, v, style, numeric) => {
    const ref = colName(c) + r;
    if (v === null || v === undefined || v === '')
      return `<c r="${ref}" s="${style}"/>`;
    if (numeric && isFinite(Number(v)))
      return `<c r="${ref}" s="${style}"><v>${Number(v)}</v></c>`;
    return `<c r="${ref}" s="${style}" t="inlineStr"><is><t xml:space="preserve">${xmlEsc(v)}</t></is></c>`;
  };
  const rowsXml = [];
  rowsXml.push(`<row r="1" ht="26" customHeight="1">${cell(1, 0,
    'Al Ittefaq Rice Mill — ' + sheet.title, 1)}</row>`);
  rowsXml.push(`<row r="2">${cell(2, 0, sheet.subtitle || '', 2)}</row>`);
  rowsXml.push(`<row r="3">${cell(3, 0,
    (lang === 'en' ? 'Generated: ' : 'تیار کیا گیا: ') + todayStr(0), 2)}</row>`);
  rowsXml.push(`<row r="4" ht="30" customHeight="1">` + cols.map((h, c) =>
    cell(4, c, lang === 'en' ? (h.en || h.key) : (h.ur || h.key), 3)).join('') + '</row>');
  sheet.rows.forEach((row, i) => {
    const r = i + 5;
    rowsXml.push(`<row r="${r}">` + cols.map((h, c) =>
      cell(r, c, row[h.key], h.money ? 4 : h.num ? 5 : 0,
        h.money || h.num)).join('') + '</row>');
  });
  if (sheet.totals) {
    const r = sheet.rows.length + 5;
    rowsXml.push(`<row r="${r}">` + cols.map((h, c) => c === 0
      ? cell(r, c, lang === 'en' ? 'TOTAL' : 'کل مجموعہ', 6)
      : cell(r, c, sheet.totals[h.key], h.money || h.num ? 7 : 6,
          h.money || h.num)).join('') + '</row>');
  }
  const widths = cols.map((h, c) =>
    `<col min="${c + 1}" max="${c + 1}" width="${h.width || 16}" customWidth="1"/>`).join('');
  return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>
<sheetViews><sheetView workbookViewId="0"${lang === 'en' ? '' : ' rightToLeft="1"'}>
<pane ySplit="4" topLeftCell="A5" activePane="bottomLeft" state="frozen"/>
</sheetView></sheetViews>
<sheetFormatPr defaultRowHeight="18"/><cols>${widths}</cols>
<sheetData>${rowsXml.join('')}</sheetData>
<autoFilter ref="A4:${last}${4 + sheet.rows.length}"/>
<mergeCells count="3"><mergeCell ref="A1:${last}1"/><mergeCell ref="A2:${last}2"/>
<mergeCell ref="A3:${last}3"/></mergeCells>
<pageSetup orientation="landscape"/></worksheet>`;
}
function makeXlsx(sheets, lang = 'ur') {
  const names = sheets.map((s, i) => String(s.name || ('Sheet' + (i + 1)))
    .replace(/[\\/?*\[\]:]/g, ' ').slice(0, 31) || ('Sheet' + (i + 1)));
  const files = [
    { name: '[Content_Types].xml', data: Buffer.from(
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
${names.map((_, i) => `<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>`).join('')}
</Types>`) },
    { name: '_rels/.rels', data: Buffer.from(
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>`) },
    { name: 'xl/workbook.xml', data: Buffer.from(
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
 xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
<sheets>${names.map((n, i) =>
  `<sheet name="${xmlEsc(n)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>`).join('')}</sheets>
<definedNames>${names.map((n, i) =>
  `<definedName name="_xlnm.Print_Titles" localSheetId="${i}">'${xmlEsc(n)}'!$1:$4</definedName>`).join('')}
</definedNames></workbook>`) },
    { name: 'xl/_rels/workbook.xml.rels', data: Buffer.from(
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
${names.map((_, i) => `<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>`).join('')}
<Relationship Id="rId${names.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>`) },
    { name: 'xl/styles.xml', data: Buffer.from(XLSX_STYLES) },
    ...sheets.map((s, i) => ({ name: `xl/worksheets/sheet${i + 1}.xml`,
      data: Buffer.from(sheetXml(s, lang)) })),
  ];
  return zipStore(files);
}
function parseXlsx(buf) {
  const entries = unzipEntries(buf);
  const shared = [];
  const ss = entries['xl/sharedStrings.xml'];
  if (ss) for (const m of ss.toString().matchAll(/<si>([\s\S]*?)<\/si>/g))
    shared.push([...m[1].matchAll(/<t[^>]*>([\s\S]*?)<\/t>/g)]
      .map(x => xmlUnesc(x[1])).join(''));
  const sheetName = Object.keys(entries)
    .filter(k => /^xl\/worksheets\/sheet\d+\.xml$/.test(k)).sort()[0];
  if (!sheetName) throw new Error('xlsx sheet not found');
  const xml = entries[sheetName].toString();
  const rows = [];
  for (const rm of xml.matchAll(/<row[^>]*>([\s\S]*?)<\/row>/g)) {
    const cells = [];
    for (const cm of rm[1].matchAll(/<c\s+([^>]*)>([\s\S]*?)<\/c>|<c\s+([^>]*)\/>/g)) {
      const attrs = cm[1] || cm[3] || '', inner = cm[2] || '';
      const ref = (attrs.match(/r="([A-Z]+)\d+"/) || [])[1] || '';
      let col = 0; for (const ch of ref) col = col * 26 + ch.charCodeAt(0) - 64;
      col = Math.max(0, col - 1);
      const type = (attrs.match(/t="([^"]+)"/) || [])[1] || '';
      let v = '';
      if (type === 'inlineStr')
        v = [...inner.matchAll(/<t[^>]*>([\s\S]*?)<\/t>/g)]
          .map(x => xmlUnesc(x[1])).join('');
      else {
        const vm = inner.match(/<v>([\s\S]*?)<\/v>/);
        v = vm ? xmlUnesc(vm[1]) : '';
        if (type === 's') v = shared[Number(v)] ?? '';
      }
      cells[col] = v;
    }
    rows.push(cells.map(c => c ?? ''));
  }
  return rows.filter(r => r.some(c => String(c).trim() !== ''));
}

// ---------- Office: Excel-like sheets + Word-like documents ----------
// Shan: accountant ke andar poora Excel/Word jaisa system (APK +
// desktop). Microsoft Excel itself bundle nahi ho sakta (woh Microsoft
// ka software hai); yeh hamara apna Excel-like system hai: cells,
// formulas (SUM/AVERAGE/MIN/MAX/COUNT/COUNTA/IF/AND/OR/NOT/ROUND/
// ROUNDUP/ROUNDDOWN/ABS/SQRT/POWER/MOD/INT/SUMIF/COUNTIF/AVERAGEIF/
// VLOOKUP/INDEX/MATCH/CONCAT/LEFT/RIGHT/MID/LEN/UPPER/LOWER/TRIM/
// TODAY/NOW/DATE/YEAR/MONTH/DAY and more, ranges, + - * / ^ & %),
// kai sheets, save server par, asal .xlsx import/export (formulas
// samait, Excel mein khulta hai) aur Word-like document: bold/italic/
// underline, size, heading, alignment, asal .docx import/export.
const CELL_REF_RE = /^\$?([A-Z]{1,3})\$?([0-9]{1,5})$/;
const colIndex = letters => { let n = 0;
  for (const ch of letters) n = n * 26 + ch.charCodeAt(0) - 64; return n - 1; };
function cleanOfficeDoc(b) {
  const kind = b.kind === 'doc' ? 'doc' : 'sheet';
  const title = String(b.title || '').trim().slice(0, 120) ||
    (kind === 'doc' ? 'نئی دستاویز' : 'نئی شیٹ');
  const out = { kind, title, note: String(b.note || '').slice(0, 500),
    createdBy: String(b.createdBy || '').slice(0, 60),
    updatedBy: String(b.updatedBy || '').slice(0, 60),
    date: DATE_RE.test(b.date || '') ? b.date : todayStr(0) };
  if (kind === 'sheet') {
    const sheetsIn = Array.isArray(b.sheets) && b.sheets.length
      ? b.sheets.slice(0, 12) : [{ name: 'Sheet1', cells: {} }];
    out.sheets = sheetsIn.map((sh, i) => {
      const cells = {};
      const raw = (sh && sh.cells && typeof sh.cells === 'object')
        ? sh.cells : {};
      for (const [ref, c] of Object.entries(raw).slice(0, 8000)) {
        const R = String(ref).toUpperCase().replace(/\$/g, '');
        if (!CELL_REF_RE.test(R) || !c || typeof c !== 'object') continue;
        const cell = {};
        if (c.f !== undefined && String(c.f).trim() !== '')
          cell.f = String(c.f).trim().replace(/^=/, '').slice(0, 500);
        if (c.v !== undefined && c.v !== null && String(c.v) !== '')
          cell.v = typeof c.v === 'number' ? c.v : String(c.v).slice(0, 1000);
        if (c.bold) cell.bold = true;
        if (['left','center','right'].includes(c.align)) cell.align = c.align;
        if (['money','percent','number'].includes(c.fmt)) cell.fmt = c.fmt;
        if (Object.keys(cell).length) cells[R] = cell;
      }
      return { name: String((sh && sh.name) || ('Sheet' + (i + 1)))
        .replace(/[\\/?*\[\]:]/g, ' ').trim().slice(0, 31) || ('Sheet' + (i + 1)),
        cells };
    });
    out.paragraphs = [];
  } else {
    const parasIn = Array.isArray(b.paragraphs) ? b.paragraphs.slice(0, 800)
      : [{ text: String(b.text || '') }];
    out.paragraphs = parasIn.map(pa => ({
      text: String((pa && pa.text) || '').slice(0, 5000),
      bold: !!(pa && pa.bold), italic: !!(pa && pa.italic),
      underline: !!(pa && pa.underline),
      size: Math.min(48, Math.max(8, Number(pa && pa.size) || 14)),
      heading: [1,2,3].includes(Number(pa && pa.heading))
        ? Number(pa.heading) : 0,
      align: ['left','center','right','justify'].includes(pa && pa.align)
        ? pa.align : 'right' }));
    out.sheets = [];
  }
  if (JSON.stringify(out).length > 2e6) return 'document too large';
  return out;
}
// Formula evaluator (safe AST parser, no eval). Excel-style values:
// number | string | boolean | null (empty) | range object.
// Functions: SUM AVERAGE MIN MAX COUNT COUNTA COUNTBLANK PRODUCT
// MEDIAN MODE LARGE SMALL STDEV STDEVP VAR SUMPRODUCT SUMIF COUNTIF
// AVERAGEIF SUMIFS COUNTIFS AVERAGEIFS IF IFS IFERROR IFNA AND OR NOT
// XOR SWITCH CHOOSE TRUE FALSE ROUND ROUNDUP ROUNDDOWN CEILING FLOOR
// MROUND ABS SQRT POWER MOD INT TRUNC SIGN EXP LN LOG LOG10 PI RAND
// RANDBETWEEN FACT GCD LCM VLOOKUP HLOOKUP XLOOKUP INDEX MATCH
// CONCAT CONCATENATE TEXTJOIN LEFT RIGHT MID LEN UPPER LOWER PROPER
// TRIM FIND SEARCH SUBSTITUTE REPLACE REPT EXACT CHAR CODE VALUE TEXT
// TODAY NOW DATE TIME YEAR MONTH DAY HOUR MINUTE SECOND WEEKDAY EDATE
// EOMONTH DAYS DATEDIF ISBLANK ISNUMBER ISTEXT ISERROR ISNA N T TYPE
// PMT FV PV. Operators + - * / ^ & % (percent), comparisons, ranges.
const _isRange = v => !!(v && typeof v === 'object' && v.__range);
const _err = c => { throw new Error(c); };
function _cellRaw(cell) {
  if (!cell) return null;
  const v = cell.v;
  if (v === undefined || v === null || String(v).trim() === '') return null;
  if (typeof v === 'number') return v;
  const s = String(v).trim();
  if (/^(TRUE|FALSE)$/i.test(s)) return s.toUpperCase() === 'TRUE';
  const n = Number(s.replace(/,/g, '').replace(/%$/, ''));
  if (isFinite(n) && /^[-+]?[\d,]*\.?\d+%?$/.test(s))
    return s.endsWith('%') ? n / 100 : n;
  return String(v);
}
const _serial = (y, mo, d, h = 0, mi = 0, s = 0) =>
  Date.UTC(y, mo - 1, d, h, mi, s) / 86400000 + 25569;
const _fromSerial = n => new Date(Math.round((n - 25569) * 86400000));
function _dateSerial(v) {
  if (typeof v === 'number') return v;
  const s = _str(v).trim();
  let m = s.match(/^(\d{4})[-/](\d{1,2})[-/](\d{1,2})/);
  if (m) return _serial(+m[1], +m[2], +m[3]);
  m = s.match(/^(\d{1,2})[-/](\d{1,2})[-/](\d{4})/);
  if (m) return _serial(+m[3], +m[2], +m[1]);
  return _num(v);
}
function _num(v) {
  if (v === null || v === undefined) return 0;
  if (typeof v === 'number') return v;
  if (typeof v === 'boolean') return v ? 1 : 0;
  if (_isRange(v)) _err('#VALUE!');
  const s = String(v).trim();
  if (s === '') return 0;
  if (/^(TRUE|FALSE)$/i.test(s)) return s.toUpperCase() === 'TRUE' ? 1 : 0;
  const n = Number(s.replace(/,/g, '').replace(/%$/, ''));
  if (isFinite(n) && /^[-+]?[\d,]*\.?\d+%?$/.test(s))
    return s.endsWith('%') ? n / 100 : n;
  if (/^\d{4}[-/]\d{1,2}[-/]\d{1,2}/.test(s) ||
      /^\d{1,2}[-/]\d{1,2}[-/]\d{4}/.test(s)) return _dateSerial(s);
  _err('#VALUE!');
}
function _str(v) {
  if (v === null || v === undefined) return '';
  if (typeof v === 'boolean') return v ? 'TRUE' : 'FALSE';
  if (typeof v === 'number')
    return String(Math.round(v * 1e10) / 1e10);
  if (_isRange(v)) _err('#VALUE!');
  return String(v);
}
const _bool = v => typeof v === 'boolean' ? v
  : typeof v === 'number' ? v !== 0
  : /^(TRUE|FALSE)$/i.test(_str(v).trim())
    ? _str(v).trim().toUpperCase() === 'TRUE' : _num(v) !== 0;
function _cmpVals(a, b) {
  if (a === null) a = typeof b === 'string' ? '' : 0;
  if (b === null) b = typeof a === 'string' ? '' : 0;
  const rank = v => typeof v === 'number' ? 0
    : typeof v === 'string' ? 1 : 2;
  if (rank(a) !== rank(b)) return rank(a) - rank(b);
  if (typeof a === 'string')
    return a.toLowerCase() < b.toLowerCase() ? -1
      : a.toLowerCase() > b.toLowerCase() ? 1 : 0;
  if (typeof a === 'boolean') return (a ? 1 : 0) - (b ? 1 : 0);
  return a - b;
}
const _flat = args => {
  const out = [];
  for (const a of args)
    if (_isRange(a)) for (const row of a.rows) out.push(...row);
    else out.push(a);
  return out;
};
// numbers for aggregates: text/booleans inside ranges are ignored
// (Excel rule); direct scalar arguments are coerced.
const _nums = args => {
  const out = [];
  for (const a of args) {
    if (_isRange(a)) {
      for (const row of a.rows) for (const v of row)
        if (typeof v === 'number') out.push(v);
    } else if (a !== null && a !== '') out.push(_num(a));
  }
  return out;
};
function _wild(pat, s) {
  const re = '^' + pat.replace(/[.+^${}()|[\]\\]/g, '\\$&')
    .replace(/~([*?~])/g, '\u0001$1').replace(/\*/g, '.*')
    .replace(/\?/g, '.').replace(/\u0001([*?~])/g, '\\$1') + '$';
  return new RegExp(re, 'i').test(s);
}
function _matchCrit(v, crit) {
  if (crit === null || crit === '') return v === null || v === '';
  if (typeof crit === 'number' || typeof crit === 'boolean')
    return _cmpVals(v, crit) === 0;
  const s = String(crit);
  const m = s.match(/^(>=|<=|<>|>|<|=)(.*)$/s);
  const op = m ? m[1] : '=', rhs = m ? m[2] : s;
  if (rhs === '') return op === '=' ? (v === null || v === '')
    : op === '<>' ? !(v === null || v === '') : false;
  let rv = rhs;
  const rn = Number(rhs.replace(/,/g, ''));
  if (isFinite(rn) && /^[-+]?[\d,]*\.?\d+$/.test(rhs.trim())) rv = rn;
  else if (/^(TRUE|FALSE)$/i.test(rhs)) rv = rhs.toUpperCase() === 'TRUE';
  if (op === '=' && typeof rv === 'string' && /[*?]/.test(rv))
    return typeof v === 'string' && _wild(rv, v);
  if (op === '<>' && typeof rv === 'string' && /[*?]/.test(rv))
    return !(typeof v === 'string' && _wild(rv, v));
  const c = _cmpVals(v, rv);
  return op === '=' ? c === 0 : op === '<>' ? c !== 0 : op === '>' ? c > 0
    : op === '<' ? c < 0 : op === '>=' ? c >= 0 : c <= 0;
}
const _roundHalf = (x, d, mode) => {
  const p = Math.pow(10, d), y = x * p;
  const r = mode === 'up' ? Math.ceil(Math.abs(y)) * Math.sign(y)
    : mode === 'down' ? Math.trunc(y)
    : Math.round(Math.abs(y)) * Math.sign(y);
  return r / p;
};
function evalSheetCell(sheet, ref, seen = new Set()) {
  const cell = (sheet.cells || {})[ref];
  if (!cell) return null;
  if (cell.f) {
    if (seen.has(ref)) throw new Error('#CYCLE');
    seen.add(ref);
    try { return evalFormula(cell.f, sheet, seen); }
    finally { seen.delete(ref); }
  }
  return _cellRaw(cell);
}
function evalFormula(src, sheet, seen) {
  const text = String(src).replace(/^=/, '');
  const toks = [];
  let i = 0;
  while (i < text.length) {
    const ch = text[i];
    if (/\s/.test(ch)) { i++; continue; }
    if (ch === '"') {
      let s = ''; i++;
      while (i < text.length) {
        if (text[i] === '"') {
          if (text[i + 1] === '"') { s += '"'; i += 2; }
          else { i++; break; }
        } else s += text[i++];
      }
      toks.push({ t: 'str', v: s }); continue;
    }
    const rest = text.slice(i);
    let m = rest.match(/^(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][-+]?\d+)?/);
    if (m) { toks.push({ t: 'num', v: Number(m[0]) }); i += m[0].length; continue; }
    m = rest.match(/^\$?[A-Za-z_][A-Za-z0-9_.]*\$?\d*/);
    if (m) {
      const word = m[0], after = text[i + word.length];
      const clean = word.replace(/\$/g, '').toUpperCase();
      if (after === '(') toks.push({ t: 'fn', v: clean });
      else if (CELL_REF_RE.test(clean)) toks.push({ t: 'ref', v: clean });
      else if (clean === 'TRUE' || clean === 'FALSE')
        toks.push({ t: 'bool', v: clean === 'TRUE' });
      else toks.push({ t: 'fn', v: clean });
      i += word.length; continue;
    }
    const two = text.slice(i, i + 2);
    if (['>=', '<=', '<>'].includes(two)) {
      toks.push({ t: 'op', v: two }); i += 2; continue;
    }
    toks.push({ t: 'op', v: ch }); i++;
  }
  let pos = 0;
  const peek = () => toks[pos], next = () => toks[pos++];
  const opIn = ops => peek() && peek().t === 'op' && ops.includes(peek().v);
  function parseExpr() { return parseCmp(); }
  function parseCmp() {
    let a = parseConcat();
    while (opIn(['>', '<', '>=', '<=', '=', '<>']))
      a = { k: 'cmp', op: next().v, a, b: parseConcat() };
    return a;
  }
  function parseConcat() {
    let a = parseAdd();
    while (opIn(['&'])) { next(); a = { k: 'cat', a, b: parseAdd() }; }
    return a;
  }
  function parseAdd() {
    let a = parseMul();
    while (opIn(['+', '-']))
      a = { k: 'bin', op: next().v, a, b: parseMul() };
    return a;
  }
  function parseMul() {
    let a = parsePow();
    while (opIn(['*', '/']))
      a = { k: 'bin', op: next().v, a, b: parsePow() };
    return a;
  }
  function parsePow() {
    const a = parseUnary();
    if (opIn(['^'])) { next(); return { k: 'bin', op: '^', a, b: parsePow() }; }
    return a;
  }
  function parseUnary() {
    if (opIn(['-'])) { next(); return { k: 'neg', a: parseUnary() }; }
    if (opIn(['+'])) { next(); return { k: 'pos', a: parseUnary() }; }
    let a = parseAtom();
    while (opIn(['%'])) { next(); a = { k: 'pct', a }; }
    return a;
  }
  function parseAtom() {
    const tk = next();
    if (!tk) _err('#ERR');
    if (tk.t === 'num' || tk.t === 'str' || tk.t === 'bool')
      return { k: 'lit', v: tk.v };
    if (tk.t === 'ref') {
      if (opIn([':'])) {
        next();
        const b = next();
        if (!b || b.t !== 'ref') _err('#REF!');
        return { k: 'range', a: tk.v, b: b.v };
      }
      return { k: 'ref', v: tk.v };
    }
    if (tk.t === 'op' && tk.v === '(') {
      const v = parseExpr();
      if (!opIn([')'])) _err('#ERR');
      next(); return v;
    }
    if (tk.t === 'fn') {
      if (!opIn(['('])) _err('#NAME?');
      next();
      const args = [];
      if (!opIn([')'])) {
        for (;;) {
          if (opIn([',', ';', ')'])) args.push({ k: 'lit', v: null });
          else args.push(parseExpr());
          if (opIn([',', ';'])) { next(); continue; }
          break;
        }
      }
      if (!opIn([')'])) _err('#ERR');
      next();
      return { k: 'call', fn: tk.v, args };
    }
    _err('#ERR');
  }
  const ast = parseExpr();
  if (pos < toks.length) _err('#ERR');
  const rangeOf = (a, b) => {
    const ma = a.match(CELL_REF_RE), mb = b.match(CELL_REF_RE);
    if (!ma || !mb) _err('#REF!');
    const c1 = colIndex(ma[1]), c2 = colIndex(mb[1]);
    const r1 = +ma[2], r2 = +mb[2], rows = [];
    for (let r = Math.min(r1, r2); r <= Math.max(r1, r2); r++) {
      const row = [];
      for (let c = Math.min(c1, c2); c <= Math.max(c1, c2); c++)
        row.push(evalSheetCell(sheet, colName(c) + r, seen));
      rows.push(row);
    }
    return { __range: true, rows };
  };
  function ev(node) {
    switch (node.k) {
      case 'lit': return node.v;
      case 'ref': return evalSheetCell(sheet, node.v, seen);
      case 'range': return rangeOf(node.a, node.b);
      case 'neg': return -_num(ev(node.a));
      case 'pos': return _num(ev(node.a));
      case 'pct': return _num(ev(node.a)) / 100;
      case 'cat': return _str(ev(node.a)) + _str(ev(node.b));
      case 'cmp': {
        const c = _cmpVals(ev(node.a), ev(node.b));
        return node.op === '>' ? c > 0 : node.op === '<' ? c < 0
          : node.op === '>=' ? c >= 0 : node.op === '<=' ? c <= 0
          : node.op === '=' ? c === 0 : c !== 0;
      }
      case 'bin': {
        const a = _num(ev(node.a)), b = _num(ev(node.b));
        return node.op === '+' ? a + b : node.op === '-' ? a - b
          : node.op === '*' ? a * b
          : node.op === '/' ? (b === 0 ? _err('#DIV/0!') : a / b)
          : Math.pow(a, b);
      }
      case 'call': return callFn(node);
    }
    _err('#ERR');
  }
  function callFn(node) {
    const fn = node.fn, A = node.args;
    const evA = idx => idx < A.length ? ev(A[idx]) : null;
    const all = () => A.map(ev);
    // lazy forms first
    if (fn === 'IF') return _bool(evA(0)) ? evA(1)
      : A.length > 2 ? evA(2) : false;
    if (fn === 'IFS') {
      for (let j = 0; j + 1 < A.length; j += 2)
        if (_bool(ev(A[j]))) return ev(A[j + 1]);
      return _err('#N/A');
    }
    if (fn === 'IFERROR' || fn === 'IFNA') {
      try { return evA(0); }
      catch (e) {
        if (fn === 'IFNA' && e.message !== '#N/A') throw e;
        return evA(1);
      }
    }
    if (fn === 'ISERROR' || fn === 'ISNA') {
      try { evA(0); return false; }
      catch (e) { return fn === 'ISERROR' || e.message === '#N/A'; }
    }
    if (fn === 'CHOOSE') {
      const n = Math.trunc(_num(evA(0)));
      if (n < 1 || n >= A.length) return _err('#VALUE!');
      return ev(A[n]);
    }
    if (fn === 'SWITCH') {
      const v = evA(0);
      for (let j = 1; j + 1 < A.length; j += 2)
        if (_cmpVals(v, ev(A[j])) === 0) return ev(A[j + 1]);
      return A.length % 2 === 0 ? ev(A[A.length - 1]) : _err('#N/A');
    }
    const args = all();
    const nums = () => _nums(args);
    const flat = () => _flat(args);
    const n0 = () => _num(args[0]), n1 = () => _num(args[1]);
    const sum = xs => xs.reduce((a, b) => a + b, 0);
    switch (fn) {
      case 'SUM': return sum(nums());
      case 'AVERAGE': case 'AVG': {
        const xs = nums();
        return xs.length ? sum(xs) / xs.length : _err('#DIV/0!');
      }
      case 'MIN': { const xs = nums(); return xs.length ? Math.min(...xs) : 0; }
      case 'MAX': { const xs = nums(); return xs.length ? Math.max(...xs) : 0; }
      case 'COUNT': return nums().length;
      case 'COUNTA': return flat().filter(v => v !== null).length;
      case 'COUNTBLANK': return flat().filter(v => v === null || v === '').length;
      case 'PRODUCT': return nums().reduce((a, b) => a * b, 1);
      case 'MEDIAN': {
        const xs = nums().sort((a, b) => a - b);
        if (!xs.length) return _err('#NUM!');
        const mid = xs.length >> 1;
        return xs.length % 2 ? xs[mid] : (xs[mid - 1] + xs[mid]) / 2;
      }
      case 'MODE': {
        const freq = new Map(); let best = null, bn = 0;
        for (const x of nums()) {
          const c = (freq.get(x) || 0) + 1; freq.set(x, c);
          if (c > bn) { bn = c; best = x; }
        }
        return bn > 1 ? best : _err('#N/A');
      }
      case 'LARGE': case 'SMALL': {
        const xs = nums().sort((a, b) => fn === 'LARGE' ? b - a : a - b);
        const k = Math.trunc(n1());
        return k >= 1 && k <= xs.length ? xs[k - 1] : _err('#NUM!');
      }
      case 'STDEV': case 'STDEVS': case 'STDEVP':
      case 'VAR': case 'VARS': case 'VARP': {
        const xs = nums(), pop = /P$/.test(fn);
        if (xs.length < (pop ? 1 : 2)) return _err('#DIV/0!');
        const mean = sum(xs) / xs.length;
        const v = sum(xs.map(x => (x - mean) ** 2)) /
          (xs.length - (pop ? 0 : 1));
        return fn.startsWith('VAR') ? v : Math.sqrt(v);
      }
      case 'SUMPRODUCT': {
        const cols = args.map(a => _flat([a]));
        const len = cols.length ? cols[0].length : 0;
        let total = 0;
        for (let j = 0; j < len; j++) {
          let p = 1;
          for (const c of cols)
            p *= typeof c[j] === 'number' ? c[j] : 0;
          total += p;
        }
        return total;
      }
      case 'COUNTIF': case 'SUMIF': case 'AVERAGEIF': {
        const critRange = _flat([args[0]]), crit = args[1];
        const sumRange = args.length > 2 ? _flat([args[2]]) : critRange;
        let total = 0, count = 0;
        critRange.forEach((v, j) => {
          if (_matchCrit(v, crit)) {
            count++;
            const sv = fn === 'COUNTIF' ? 0 : sumRange[j];
            if (typeof sv === 'number') total += sv;
          }
        });
        return fn === 'COUNTIF' ? count : fn === 'SUMIF' ? total
          : count ? total / count : _err('#DIV/0!');
      }
      case 'COUNTIFS': case 'SUMIFS': case 'AVERAGEIFS': {
        const isCount = fn === 'COUNTIFS';
        const base = _flat([args[0]]);
        const pairs = [];
        for (let j = isCount ? 0 : 1; j + 1 < args.length; j += 2)
          pairs.push([_flat([args[j]]), args[j + 1]]);
        let total = 0, count = 0;
        base.forEach((v, j) => {
          if (pairs.every(([r, c]) => _matchCrit(r[j], c))) {
            count++;
            if (!isCount && typeof v === 'number') total += v;
          }
        });
        return isCount ? count : fn === 'SUMIFS' ? total
          : count ? total / count : _err('#DIV/0!');
      }
      case 'AND': return flat().every(v => _bool(v));
      case 'OR': return flat().some(v => _bool(v));
      case 'NOT': return !_bool(args[0]);
      case 'XOR': return flat().filter(v => _bool(v)).length % 2 === 1;
      case 'TRUE': return true;
      case 'FALSE': return false;
      case 'ROUND': return _roundHalf(n0(), Math.trunc(n1()), 'round');
      case 'ROUNDUP': return _roundHalf(n0(), Math.trunc(n1()), 'up');
      case 'ROUNDDOWN': case 'TRUNC':
        return _roundHalf(n0(), Math.trunc(n1()), 'down');
      case 'CEILING': {
        const sig = args.length > 1 ? Math.abs(n1()) : 1;
        return sig === 0 ? 0 : Math.ceil(n0() / sig) * sig;
      }
      case 'FLOOR': {
        const sig = args.length > 1 ? Math.abs(n1()) : 1;
        return sig === 0 ? 0 : Math.floor(n0() / sig) * sig;
      }
      case 'MROUND': {
        const m = n1();
        return m === 0 ? 0 : _roundHalf(n0() / m, 0, 'round') * m;
      }
      case 'ABS': return Math.abs(n0());
      case 'SQRT': return n0() < 0 ? _err('#NUM!') : Math.sqrt(n0());
      case 'POWER': return Math.pow(n0(), n1());
      case 'MOD': return n1() === 0 ? _err('#DIV/0!')
        : n0() - n1() * Math.floor(n0() / n1());
      case 'INT': return Math.floor(n0());
      case 'SIGN': return Math.sign(n0());
      case 'EXP': return Math.exp(n0());
      case 'LN': return n0() <= 0 ? _err('#NUM!') : Math.log(n0());
      case 'LOG': return n0() <= 0 ? _err('#NUM!')
        : Math.log(n0()) / Math.log(args.length > 1 ? n1() : 10);
      case 'LOG10': return n0() <= 0 ? _err('#NUM!') : Math.log10(n0());
      case 'PI': return Math.PI;
      case 'RAND': return Math.random();
      case 'RANDBETWEEN': {
        const lo = Math.ceil(n0()), hi = Math.floor(n1());
        return lo + Math.floor(Math.random() * (hi - lo + 1));
      }
      case 'FACT': {
        let r = 1; for (let j = 2; j <= Math.trunc(n0()); j++) r *= j;
        return r;
      }
      case 'GCD': case 'LCM': {
        const xs = nums().map(x => Math.abs(Math.trunc(x)));
        const gcd = (a, b) => b ? gcd(b, a % b) : a;
        return fn === 'GCD' ? xs.reduce(gcd, 0)
          : xs.reduce((a, b) => a && b ? a / gcd(a, b) * b : 0, 1);
      }
      case 'VLOOKUP': case 'HLOOKUP': {
        const table = _isRange(args[1]) ? args[1].rows
          : [[args[1]]];
        const idx = Math.trunc(_num(args[2]));
        const exact = args.length > 3 && !_bool(args[3]);
        const lines = fn === 'VLOOKUP' ? table
          : (table[0] || []).map((_, c) => table.map(r => r[c]));
        if (idx < 1 || idx > (lines[0] || []).length) return _err('#REF!');
        let found = -1;
        lines.forEach((row, j) => {
          if (exact) {
            if (found < 0 && _matchCrit(row[0], args[0])) found = j;
          } else if (_cmpVals(row[0], args[0]) <= 0) found = j;
        });
        if (found < 0) return _err('#N/A');
        const v = lines[found][idx - 1];
        return v === undefined ? null : v;
      }
      case 'XLOOKUP': {
        const search = _flat([args[1]]), ret = _flat([args[2]]);
        const j = search.findIndex(v => _matchCrit(v, args[0]));
        if (j < 0) return args.length > 3 ? args[3] : _err('#N/A');
        return ret[j] === undefined ? null : ret[j];
      }
      case 'INDEX': {
        const table = _isRange(args[0]) ? args[0].rows : [[args[0]]];
        let r = Math.trunc(_num(args[1]));
        let c = args.length > 2 ? Math.trunc(_num(args[2])) : null;
        if (c === null) {
          if (table.length === 1) { c = r; r = 1; }
          else c = 1;
        }
        if (r === 0 && c >= 1)
          return { __range: true, rows: table.map(row => [row[c - 1]]) };
        if (c === 0 && r >= 1)
          return { __range: true, rows: [table[r - 1] || []] };
        const v = (table[r - 1] || [])[c - 1];
        return v === undefined ? _err('#REF!') : v;
      }
      case 'MATCH': {
        const xs = _flat([args[1]]);
        const type = args.length > 2 ? Math.trunc(_num(args[2])) : 1;
        let found = -1;
        xs.forEach((v, j) => {
          if (type === 0) {
            if (found < 0 && _matchCrit(v, args[0])) found = j;
          } else if (type > 0) {
            if (_cmpVals(v, args[0]) <= 0) found = j;
          } else if (_cmpVals(v, args[0]) >= 0) found = j;
        });
        return found < 0 ? _err('#N/A') : found + 1;
      }
      case 'CONCAT': case 'CONCATENATE':
        return flat().map(_str).join('');
      case 'TEXTJOIN': {
        const delim = _str(args[0]), ignore = _bool(args[1]);
        return _flat(args.slice(2)).map(_str)
          .filter(s => !ignore || s !== '').join(delim);
      }
      case 'LEFT': return _str(args[0])
        .slice(0, args.length > 1 ? Math.max(0, Math.trunc(n1())) : 1);
      case 'RIGHT': {
        const s = _str(args[0]);
        const n = args.length > 1 ? Math.max(0, Math.trunc(n1())) : 1;
        return n === 0 ? '' : s.slice(-n);
      }
      case 'MID': return _str(args[0]).slice(
        Math.max(0, Math.trunc(n1()) - 1),
        Math.max(0, Math.trunc(n1()) - 1) +
          Math.max(0, Math.trunc(_num(args[2]))));
      case 'LEN': return _str(args[0]).length;
      case 'UPPER': return _str(args[0]).toUpperCase();
      case 'LOWER': return _str(args[0]).toLowerCase();
      case 'PROPER': return _str(args[0]).toLowerCase()
        .replace(/(^|[^A-Za-z])([a-z])/g, (_, p, c) => p + c.toUpperCase());
      case 'TRIM': return _str(args[0]).trim().replace(/\s+/g, ' ');
      case 'FIND': case 'SEARCH': {
        const needle = _str(args[0]), hay = _str(args[1]);
        const start = args.length > 2 ? Math.trunc(_num(args[2])) - 1 : 0;
        const at = fn === 'FIND' ? hay.indexOf(needle, start)
          : hay.toLowerCase().indexOf(needle.toLowerCase(), start);
        return at < 0 ? _err('#VALUE!') : at + 1;
      }
      case 'SUBSTITUTE': {
        const s = _str(args[0]), from = _str(args[1]), to = _str(args[2]);
        if (from === '') return s;
        if (args.length > 3) {
          let count = 0; const nth = Math.trunc(_num(args[3]));
          return s.replaceAll(from, m => ++count === nth ? to : m);
        }
        return s.replaceAll(from, to);
      }
      case 'REPLACE': {
        const s = _str(args[0]), start = Math.trunc(n1()) - 1;
        return s.slice(0, start) + _str(args[3]) +
          s.slice(start + Math.trunc(_num(args[2])));
      }
      case 'REPT': return _str(args[0])
        .repeat(Math.max(0, Math.min(10000, Math.trunc(n1()))));
      case 'EXACT': return _str(args[0]) === _str(args[1]);
      case 'CHAR': return String.fromCharCode(Math.trunc(n0()));
      case 'CODE': return _str(args[0]).charCodeAt(0) || 0;
      case 'VALUE': return _num(args[0]);
      case 'TEXT': {
        const fmt = _str(args[1]);
        if (/[ymd]/i.test(fmt) && !/^[#0.,%]+$/.test(fmt)) {
          const d = _fromSerial(_dateSerial(args[0]));
          const pad = x => String(x).padStart(2, '0');
          return fmt.replace(/yyyy/gi, d.getUTCFullYear())
            .replace(/yy/gi, pad(d.getUTCFullYear() % 100))
            .replace(/mm/gi, pad(d.getUTCMonth() + 1))
            .replace(/dd/gi, pad(d.getUTCDate()))
            .replace(/m/gi, d.getUTCMonth() + 1)
            .replace(/d/gi, d.getUTCDate());
        }
        const dec = (fmt.split('.')[1] || '').replace(/[^0#]/g, '').length;
        let v = n0();
        if (fmt.includes('%')) v *= 100;
        let s = Math.abs(v).toFixed(dec);
        if (fmt.includes(','))
          s = Number(s).toLocaleString('en-US',
            { minimumFractionDigits: dec, maximumFractionDigits: dec });
        return (v < 0 ? '-' : '') + s + (fmt.includes('%') ? '%' : '');
      }
      case 'TODAY': {
        const d = new Date();
        return _serial(d.getFullYear(), d.getMonth() + 1, d.getDate());
      }
      case 'NOW': {
        const d = new Date();
        return _serial(d.getFullYear(), d.getMonth() + 1, d.getDate(),
          d.getHours(), d.getMinutes(), d.getSeconds());
      }
      case 'DATE': return _serial(Math.trunc(n0()),
        Math.trunc(n1()), Math.trunc(_num(args[2])));
      case 'TIME': return (n0() * 3600 + n1() * 60 +
        _num(args[2])) / 86400;
      case 'YEAR': case 'MONTH': case 'DAY':
      case 'HOUR': case 'MINUTE': case 'SECOND': {
        const d = _fromSerial(_dateSerial(args[0]));
        return fn === 'YEAR' ? d.getUTCFullYear()
          : fn === 'MONTH' ? d.getUTCMonth() + 1
          : fn === 'DAY' ? d.getUTCDate() : fn === 'HOUR' ? d.getUTCHours()
          : fn === 'MINUTE' ? d.getUTCMinutes() : d.getUTCSeconds();
      }
      case 'WEEKDAY': {
        const d = _fromSerial(_dateSerial(args[0]));
        const type = args.length > 1 ? Math.trunc(n1()) : 1;
        const dow = d.getUTCDay();
        return type === 2 ? (dow === 0 ? 7 : dow)
          : type === 3 ? (dow + 6) % 7 : dow + 1;
      }
      case 'EDATE': case 'EOMONTH': {
        const d = _fromSerial(_dateSerial(args[0]));
        const months = Math.trunc(n1());
        if (fn === 'EOMONTH')
          return _serial(d.getUTCFullYear(),
            d.getUTCMonth() + 1 + months + 1, 0);
        const day = d.getUTCDate();
        const base = _serial(d.getUTCFullYear(),
          d.getUTCMonth() + 1 + months, 1);
        const bd = _fromSerial(base);
        const last = new Date(Date.UTC(bd.getUTCFullYear(),
          bd.getUTCMonth() + 1, 0)).getUTCDate();
        return base + Math.min(day, last) - 1;
      }
      case 'DAYS': return _dateSerial(args[0]) - _dateSerial(args[1]);
      case 'DATEDIF': {
        const a = _fromSerial(_dateSerial(args[0]));
        const b = _fromSerial(_dateSerial(args[1]));
        const unit = _str(args[2]).toUpperCase();
        if (unit === 'D')
          return Math.round((_dateSerial(args[1]) - _dateSerial(args[0])));
        let months = (b.getUTCFullYear() - a.getUTCFullYear()) * 12 +
          b.getUTCMonth() - a.getUTCMonth() -
          (b.getUTCDate() < a.getUTCDate() ? 1 : 0);
        return unit === 'Y' ? Math.floor(months / 12) : months;
      }
      case 'ISBLANK': return args[0] === null;
      case 'ISNUMBER': return typeof args[0] === 'number';
      case 'ISTEXT': return typeof args[0] === 'string';
      case 'ISLOGICAL': return typeof args[0] === 'boolean';
      case 'ISERROR': case 'ISNA': return false;
      case 'NA': return _err('#N/A');
      case 'N': return typeof args[0] === 'number' ? args[0]
        : typeof args[0] === 'boolean' ? (args[0] ? 1 : 0) : 0;
      case 'T': return typeof args[0] === 'string' ? args[0] : '';
      case 'TYPE': return typeof args[0] === 'number' ? 1
        : typeof args[0] === 'string' ? 2
        : typeof args[0] === 'boolean' ? 4 : 1;
      case 'PMT': case 'FV': case 'PV': {
        const rate = n0(), nper = n1();
        const pmt = _num(args[2]), pv = _num(args[3]);
        if (fn === 'PMT') {
          const present = _num(args[2]);
          return rate === 0 ? -present / nper
            : -(rate * present) / (1 - Math.pow(1 + rate, -nper));
        }
        if (fn === 'FV')
          return rate === 0 ? -(pv + pmt * nper)
            : -(pv * Math.pow(1 + rate, nper) +
              pmt * (Math.pow(1 + rate, nper) - 1) / rate);
        return rate === 0 ? -(pv + pmt * nper)
          : -(pv + pmt * (1 - Math.pow(1 + rate, -nper)) / rate) /
            Math.pow(1 + rate, nper);
      }
      default: return _err('#NAME?');
    }
  }
  const out = ev(ast);
  return _isRange(out) ? (out.rows[0] || [])[0] ?? null : out;
}
const sheetDisplay = (sheet, ref) => {
  const cell = (sheet.cells || {})[ref];
  if (!cell) return '';
  if (cell.f) {
    try {
      const v = evalSheetCell(sheet, ref);
      if (v === null) return '0';
      return _str(v);
    } catch (e) { return e.message || '#ERR'; }
  }
  return String(cell.v ?? '');
};
// .xlsx export of an office sheet doc: real formulas + cached values,
// bold/money/percent styles, print setup. Opens in Microsoft Excel.
const OFFICE_XLSX_STYLES = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<numFmts count="2"><numFmt numFmtId="164" formatCode="#,##0.00"/>
<numFmt numFmtId="165" formatCode="0.00%"/></numFmts>
<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font>
<font><b/><sz val="11"/><name val="Calibri"/></font></fonts>
<fills count="2"><fill><patternFill patternType="none"/></fill>
<fill><patternFill patternType="gray125"/></fill></fills>
<borders count="2"><border/><border>
<left style="thin"><color rgb="FFD9D9D9"/></left><right style="thin"><color rgb="FFD9D9D9"/></right>
<top style="thin"><color rgb="FFD9D9D9"/></top><bottom style="thin"><color rgb="FFD9D9D9"/></bottom>
</border></borders>
<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="6">
<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1"/>
<xf numFmtId="0" fontId="1" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1"/>
<xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1"/>
<xf numFmtId="164" fontId="1" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1"/>
<xf numFmtId="165" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1"/>
<xf numFmtId="165" fontId="1" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyFont="1" applyBorder="1"/>
</cellXfs></styleSheet>`;
function officeSheetXml(sheet) {
  const byRow = {};
  let maxCol = 0;
  for (const [ref, cell] of Object.entries(sheet.cells || {})) {
    const m = ref.match(CELL_REF_RE); if (!m) continue;
    const row = +m[2], col = colIndex(m[1]);
    maxCol = Math.max(maxCol, col);
    (byRow[row] = byRow[row] || []).push([col, ref, cell]);
  }
  const styleOf = c => c.fmt === 'money' ? (c.bold ? 3 : 2)
    : c.fmt === 'percent' ? (c.bold ? 5 : 4) : (c.bold ? 1 : 0);
  const rowsXml = Object.keys(byRow).map(Number).sort((a, b) => a - b)
    .map(r => `<row r="${r}">` + byRow[r].sort((a, b) => a[0] - b[0])
      .map(([, ref, cell]) => {
        const st = styleOf(cell);
        const align = cell.align
          ? `<alignment horizontal="${cell.align}"/>` : '';
        void align;
        if (cell.f) {
          let cached = 0;
          try { cached = evalSheetCell(sheet, ref); } catch { cached = 0; }
          if (typeof cached === 'string')
            return `<c r="${ref}" s="${st}" t="str"><f>${xmlEsc(cell.f)}</f><v>${xmlEsc(cached)}</v></c>`;
          if (typeof cached === 'boolean')
            return `<c r="${ref}" s="${st}" t="b"><f>${xmlEsc(cell.f)}</f><v>${cached ? 1 : 0}</v></c>`;
          return `<c r="${ref}" s="${st}"><f>${xmlEsc(cell.f)}</f><v>${cached ?? 0}</v></c>`;
        }
        const n = Number(String(cell.v ?? '').replace(/,/g, ''));
        if (String(cell.v ?? '').trim() !== '' && isFinite(n))
          return `<c r="${ref}" s="${st}"><v>${n}</v></c>`;
        return `<c r="${ref}" s="${st}" t="inlineStr"><is><t xml:space="preserve">${xmlEsc(cell.v ?? '')}</t></is></c>`;
      }).join('') + '</row>').join('');
  const widths = Array.from({ length: maxCol + 1 }, (_, c) =>
    `<col min="${c + 1}" max="${c + 1}" width="16" customWidth="1"/>`).join('');
  return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>
<sheetViews><sheetView workbookViewId="0" rightToLeft="1"/></sheetViews>
<sheetFormatPr defaultRowHeight="18"/><cols>${widths}</cols>
<sheetData>${rowsXml}</sheetData>
<pageSetup orientation="landscape" fitToWidth="1" fitToHeight="0"/></worksheet>`;
}
function makeOfficeXlsx(doc) {
  const sheets = doc.sheets && doc.sheets.length ? doc.sheets
    : [{ name: 'Sheet1', cells: {} }];
  const names = sheets.map((s, i) => String(s.name || ('Sheet' + (i + 1)))
    .replace(/[\\/?*\[\]:]/g, ' ').slice(0, 31) || ('Sheet' + (i + 1)));
  return zipStore([
    { name: '[Content_Types].xml', data: Buffer.from(
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
${names.map((_, i) => `<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>`).join('')}
</Types>`) },
    { name: '_rels/.rels', data: Buffer.from(
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>`) },
    { name: 'xl/workbook.xml', data: Buffer.from(
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
 xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
<sheets>${names.map((n, i) =>
  `<sheet name="${xmlEsc(n)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>`).join('')}</sheets>
</workbook>`) },
    { name: 'xl/_rels/workbook.xml.rels', data: Buffer.from(
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
${names.map((_, i) => `<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>`).join('')}
<Relationship Id="rId${names.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>`) },
    { name: 'xl/styles.xml', data: Buffer.from(OFFICE_XLSX_STYLES) },
    ...sheets.map((s, i) => ({ name: `xl/worksheets/sheet${i + 1}.xml`,
      data: Buffer.from(officeSheetXml(s)) })),
  ]);
}
// Parse ALL sheets of an .xlsx (names + cells + formulas) for import.
function parseXlsxAll(buf) {
  const entries = unzipEntries(buf);
  const shared = [];
  const ss = entries['xl/sharedStrings.xml'];
  if (ss) for (const m of ss.toString().matchAll(/<si>([\s\S]*?)<\/si>/g))
    shared.push([...m[1].matchAll(/<t[^>]*>([\s\S]*?)<\/t>/g)]
      .map(x => xmlUnesc(x[1])).join(''));
  const rels = {};
  const relXml = entries['xl/_rels/workbook.xml.rels'];
  if (relXml) for (const m of relXml.toString()
      .matchAll(/<Relationship[^>]*Id="([^"]+)"[^>]*Target="([^"]+)"/g))
    rels[m[1]] = m[2].replace(/^\/?xl\//, '').replace(/^\//, '');
  let sheetDefs = [];
  const wb = entries['xl/workbook.xml'];
  if (wb) for (const m of wb.toString()
      .matchAll(/<sheet[^>]*name="([^"]*)"[^>]*r:id="([^"]+)"/g))
    sheetDefs.push({ name: xmlUnesc(m[1]),
      path: 'xl/' + (rels[m[2]] || '') });
  if (!sheetDefs.length || !entries[sheetDefs[0].path])
    sheetDefs = Object.keys(entries)
      .filter(k => /^xl\/worksheets\/sheet\d+\.xml$/.test(k)).sort()
      .map((k, i) => ({ name: 'Sheet' + (i + 1), path: k }));
  if (!sheetDefs.length) throw new Error('xlsx sheet not found');
  return sheetDefs.slice(0, 12).map(def => {
    const xml = (entries[def.path] || Buffer.from('')).toString();
    const cells = {};
    for (const cm of xml.matchAll(/<c\s+([^>]*)>([\s\S]*?)<\/c>/g)) {
      const attrs = cm[1], inner = cm[2];
      const ref = (attrs.match(/r="([A-Z]+\d+)"/) || [])[1];
      if (!ref) continue;
      const type = (attrs.match(/t="([^"]+)"/) || [])[1] || '';
      const cell = {};
      const fm = inner.match(/<f[^>]*>([\s\S]*?)<\/f>/);
      if (fm) cell.f = xmlUnesc(fm[1]).replace(/^=/, '');
      if (type === 'inlineStr') {
        cell.v = [...inner.matchAll(/<t[^>]*>([\s\S]*?)<\/t>/g)]
          .map(x => xmlUnesc(x[1])).join('');
      } else {
        const vm = inner.match(/<v>([\s\S]*?)<\/v>/);
        let v = vm ? xmlUnesc(vm[1]) : '';
        if (type === 's') v = shared[Number(v)] ?? '';
        if (v !== '') cell.v = type === 'str' || type === 's' || isNaN(Number(v))
          ? v : Number(v);
      }
      if (cell.f || cell.v !== undefined) cells[ref] = cell;
      if (Object.keys(cells).length >= 8000) break;
    }
    return { name: def.name || 'Sheet', cells };
  });
}
// Word-like .docx export/import (real Office Open XML, opens in Word).
function makeDocx(doc) {
  const paras = (doc.paragraphs && doc.paragraphs.length
    ? doc.paragraphs : [{ text: '' }]).map(pa => {
    const size = pa.heading === 1 ? 36 : pa.heading === 2 ? 30
      : pa.heading === 3 ? 26 : Math.round((Number(pa.size) || 14) * 2);
    const jc = pa.align === 'center' ? 'center' : pa.align === 'left'
      ? 'left' : pa.align === 'justify' ? 'both' : 'right';
    const rPr = `<w:rPr>${pa.bold || pa.heading ? '<w:b/>' : ''}` +
      `${pa.italic ? '<w:i/>' : ''}${pa.underline ? '<w:u w:val="single"/>' : ''}` +
      `<w:sz w:val="${size}"/><w:rtl/></w:rPr>`;
    return `<w:p><w:pPr><w:jc w:val="${jc}"/><w:bidi/></w:pPr>` +
      `<w:r>${rPr}<w:t xml:space="preserve">${xmlEsc(pa.text || '')}</w:t></w:r></w:p>`;
  }).join('');
  const documentXml = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
<w:body><w:p><w:pPr><w:jc w:val="center"/><w:bidi/></w:pPr><w:r><w:rPr><w:b/><w:sz w:val="36"/><w:rtl/></w:rPr><w:t xml:space="preserve">${xmlEsc(doc.title || '')}</w:t></w:r></w:p>
${paras}<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1134" w:bottom="1134" w:left="1134" w:right="1134"/></w:sectPr></w:body></w:document>`;
  return zipStore([
    { name: '[Content_Types].xml', data: Buffer.from(
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>`) },
    { name: '_rels/.rels', data: Buffer.from(
      `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>`) },
    { name: 'word/document.xml', data: Buffer.from(documentXml) },
  ]);
}
function parseDocx(buf) {
  const entries = unzipEntries(buf);
  const xmlBuf = entries['word/document.xml'];
  if (!xmlBuf) throw new Error('docx document not found');
  const xml = xmlBuf.toString();
  const paragraphs = [];
  for (const pm of xml.matchAll(/<w:p(?:\s[^>]*)?>([\s\S]*?)<\/w:p>/g)) {
    const inner = pm[1];
    const text = [...inner.matchAll(/<w:t(?:\s[^>]*)?>([\s\S]*?)<\/w:t>/g)]
      .map(x => xmlUnesc(x[1])).join('');
    const jc = (inner.match(/<w:jc w:val="([^"]+)"/) || [])[1] || '';
    const sz = Number((inner.match(/<w:sz w:val="(\d+)"/) || [])[1] || 30);
    paragraphs.push({ text,
      bold: /<w:b(?:\s[^>]*)?\/>/.test(inner),
      italic: /<w:i(?:\s[^>]*)?\/>/.test(inner),
      underline: /<w:u[\s>]/.test(inner),
      size: Math.min(48, Math.max(8, Math.round(sz / 2))),
      heading: sz >= 36 ? 1 : sz >= 30 ? 2 : 0,
      align: jc === 'center' ? 'center' : jc === 'left' ? 'left'
        : jc === 'both' ? 'justify' : 'right' });
    if (paragraphs.length >= 800) break;
  }
  return paragraphs.length ? paragraphs : [{ text: '' }];
}

// Bilingual field labels for Excel headers (Urdu first, English second).
const FIELD_LABELS = {
  bankName: ['بینک کا نام','Bank Name'], accountTitle: ['اکاؤنٹ ٹائٹل','Account Title'],
  bankAccountNumber: ['بینک اکاؤنٹ نمبر','Bank Account Number'],
  accountNumber: ['اکاؤنٹ نمبر','Account Number'], accountantStatus: ['اکاؤنٹنٹ حالت','Accountant Status'],
  kantaParchiNo: ['کانٹا پرچی نمبر','Kanta Parchi No'],
  date:['تاریخ','Date'], gateNo:['گیٹ نمبر','Gate No'], passId:['پاس نمبر','Pass ID'],
  direction:['آمد / نکاسی','Direction'], kind:['قسم','Kind'], party:['پارٹی','Party'],
  partyNumber:['پارٹی نمبر','Party No'], goods:['سامان','Goods'],
  variety:['ورائٹی','Variety'], vehicles:['گاڑیاں','Vehicles'], bags:['بوریاں','Bags'],
  bagSizeKg:['بوری وزن کلو','Bag Size Kg'], totalKg:['کل وزن کلو','Total Kg'],
  maund:['من','Maund'], note:['نوٹ','Note'], createdBy:['اندراج کنندہ','Entered By'],
  category:['زمرہ','Category'], name:['نام','Name'], qty:['مقدار','Qty'],
  unit:['اکائی','Unit'], warehouse:['گودام / جگہ','Warehouse'],
  contractor:['ٹھیکیدار','Contractor'], type:['قسم','Type'], workers:['مزدور','Workers'],
  rate:['ریٹ','Rate'], amount:['رقم','Amount'], title:['عنوان','Title'],
  status:['حالت','Status'], method:['طریقہ','Method'], person:['شخص','Person'],
  time:['وقت','Time'], account:['کھاتہ','Account'], item:['چیز','Item'],
  issuedTo:['کس کو دیا','Issued To'], opening:['ابتدائی','Opening'],
  lowLevel:['کم حد','Low Level'], labourer:['مزدور','Labourer'],
  present:['حاضر','Present'], wage:['مزدوری','Wage'], advance:['ایڈوانس','Advance'],
  workType:['کام کی قسم','Work Type'], meals:['کھانے','Meals'],
  location:['جگہ','Location'], problem:['مسئلہ','Problem'],
  assignedTo:['ذمہ دار','Assigned To'], cost:['خرچ','Cost'], parts:['پرزے','Parts'],
  worker:['کارکن','Worker'], phone:['فون','Phone'], username:['یوزرنیم','Username'],
  level:['درجہ','Level'], parentId:['مین ٹھیکیدار','Parent'], nameEn:['انگلش نام','English Name'],
  mobile:['موبائل','Mobile'], department:['شعبہ','Department'],
  folderId:['فولڈر','Folder'], riceType:['چاول قسم','Rice Type'],
  grade:['درجہ / گریڈ','Grade'], sizeKg:['سائز کلو','Size Kg'],
  totalMaund:['کل من','Total Maund'], bardanaType:['باردانہ قسم','Bardana Type'],
  brand:['برانڈ','Brand'], contractorId:['ٹھیکیدار نمبر','Contractor ID'],
  total:['کل','Total'], role:['کردار','Role'], group:['گروپ','Group'],
  parchiNo:['پرچی نمبر','Parchi No'], vehicle:['گاڑی نمبر','Vehicle'],
  partyCode:['پارٹی کوڈ','Party Code'], productCode:['پروڈکٹ کوڈ','Product Code'],
  product:['پروڈکٹ','Product'], firstWeightKg:['پہلا وزن کلو','First Weight Kg'],
  secondWeightKg:['دوسرا وزن کلو','Second Weight Kg'],
  netWeightKg:['خالص وزن کلو','Net Weight Kg'], kgPerMaund:['کلو فی من','Kg Per Maund'],
  operator:['آپریٹر','Operator'], driverWeightKg:['ڈرائیور وزن','Driver Weight'],
  debit:['دیا (ڈیبٹ)','Debit'], credit:['لیا (کریڈٹ)','Credit'],
  balance:['بیلنس','Balance'], openingBalance:['ابتدائی بیلنس','Opening Balance'],
  closingBalance:['آخری بیلنس','Closing Balance'], cashIn:['آیا','Cash In'],
  cashOut:['گیا','Cash Out'], description:['تفصیل','Description'],
  reference:['حوالہ','Reference'], gates:['گیٹ','Gates'],
};
const MONEY_FIELDS = ['amount','total','cost','wage','advance','debit','credit',
  'balance','openingBalance','closingBalance','cashIn','cashOut'];
const NUM_FIELDS = ['qty','bags','bagSizeKg','totalKg','maund','totalMaund',
  'rate','workers','meals','opening','lowLevel','sizeKg','gateNo','gates',
  'firstWeightKg','secondWeightKg','netWeightKg','kgPerMaund','driverWeightKg'];
const headerOf = key => ({ key, ur: (FIELD_LABELS[key] || [key])[0],
  en: (FIELD_LABELS[key] || [key, key])[1] || key,
  money: MONEY_FIELDS.includes(key), num: NUM_FIELDS.includes(key),
  width: ['note','goods','problem','description'].includes(key) ? 28 : 16 });
const EXPORT_TITLES = { accounts:'اکاؤنٹس', stock:'اسٹاک', gate:'گیٹ رجسٹر',
  work:'روزانہ کام', bills:'بل', payments:'ادائیگیاں', attendance:'حاضریاں',
  store:'اسٹور', storeitems:'اسٹور آئٹمز', labour:'لیبر', kitchen:'کچن',
  maintenance:'مرمت', bori:'باردانہ مرمت', contacts:'رابطے', packing:'پیکنگ',
  kanta:'کانٹا رجسٹر', contractors:'ٹھیکیدار', staff:'عملہ',
  'variety-summary':'ورائٹی خلاصہ' };
function exportRowsFor(user, mod, from, to) {
  let rows;
  if (mod.startsWith('khata-')) {
    const type = khataType(mod.slice(6));
    rows = [];
    for (const g of scopeRows(user, 'khatagates', items('khatagates'))
      .filter(g => khataType(g.type) === type)) {
      for (const it of (g.items || []))
        rows.push({ date: g.date, gateNo: g.gateNo,
          contractor: khataGoodsOnly(type) ? '' : (g.contractor || ''),
          item: it.name, qty: it.qty, unit: it.unit || '', rate: it.rate,
          amount: it.amount, vehicle: it.vehicle || '',
          parchiNo: it.parchiNo || '', brand: it.brand || '',
          sizeKg: it.sizeKg ?? '', bardanaType: it.bardanaType || '',
          variety: it.variety || '', grade: it.grade || '',
          note: it.note || g.note || '' });
      for (const dr of (g.dateRows || []))
        rows.push({ date: dr.date, gateNo: g.gateNo,
          contractor: g.contractor || '', item: 'روزانہ مزدوری',
          qty: dr.workers, unit: 'مزدور', rate: dr.rate, amount: dr.amount,
          note: g.note || '' });
    }
    for (const p of scopeRows(user, 'khatapayments', items('khatapayments'))
      .filter(p => khataType(p.type) === type))
      rows.push({ date: p.date, gateNo: '', contractor: p.contractor || '',
        item: 'ادائیگی', qty: '', unit: '', rate: '', amount: -(+p.amount || 0),
        note: (p.method || '') + ' ' + (p.note || '') });
  } else if (mod === 'variety-summary') {
    let lots = items('stock').filter(r => r.variety || r.gatePassId);
    if (from && to) lots = lots.filter(r => r.date >= from && r.date <= to);
    const map = {};
    for (const r of lots) {
      const k = (r.variety || '—') + '|' + (r.party || '');
      map[k] = map[k] || { variety: r.variety || '', party: r.party || '',
        gates: 0, bags: 0, totalKg: 0, maund: 0 };
      map[k].gates++; map[k].bags += +r.qty || 0;
      map[k].totalKg += +r.totalKg || 0;
      map[k].maund = round3(map[k].maund + (+r.maund || 0));
    }
    rows = Object.values(map);
  } else {
    rows = scopeRows(user, mod, items(mod)).map(r => stripRow(user, mod, r));
    rows = rows.map(r => ({ ...r,
      vehicles: Array.isArray(r.vehicles)
        ? r.vehicles.map(v => `${v.vehicle}:${v.bags}`).join(';') : r.vehicles,
      image: undefined, voice: undefined, sample: undefined }));
  }
  if (from && to) rows = rows.filter(r => !r.date || (r.date >= from && r.date <= to));
  return rows;
}
const KHATA_EXPORT_FIELDS = ['date','gateNo','contractor','item','qty','unit',
  'rate','amount','vehicle','parchiNo','brand','sizeKg','bardanaType',
  'variety','grade','note'];
function exportSheetFor(user, mod, from, to) {
  const rows = exportRowsFor(user, mod, from, to);
  const fields = mod.startsWith('khata-') ? KHATA_EXPORT_FIELDS
    : mod === 'variety-summary' ? ['variety','party','gates','bags','totalKg','maund']
    : (EXPORTS[mod] || []);
  const totals = {};
  for (const f of fields) if (MONEY_FIELDS.includes(f) || NUM_FIELDS.includes(f))
    totals[f] = round3(rows.reduce((a, r) => a + (+r[f] || 0), 0));
  const title = mod.startsWith('khata-')
    ? khataLabelOf(khataType(mod.slice(6))) : (EXPORT_TITLES[mod] || mod);
  return { name: title, title,
    subtitle: (from && to ? `${from} → ${to}  •  ` : '') +
      `اندراج: ${rows.length}`,
    headers: fields.map(headerOf), rows, totals };
}
function exportPermOk(user, mod) {
  if (mod === 'accountant' || mod === 'all')
    return can(user, 'accounts') && acctVis(user).excel;
  if (mod.startsWith('khata-')) {
    const type = khataType(mod.slice(6));
    return khataKnown(type) && can(user, khataPermOf({ type }));
  }
  if (['khatagates','khatapayments'].includes(mod)) return canAnyKhata(user);
  if (mod === 'variety-summary') return can(user, 'stock');
  return !!EXPORTS[mod] && can(user, permModule(mod));
}
// ---- gate <-> accounts auto link (fix27) ----
// Purchase (direction in): party credit = amount (we owe), payment debit.
// Sale (direction out): party debit = amount (party owes), receipt credit.
function gatePayments(passId) {
  return items('accounts').filter(r => r.gatePayment && r.gatePassId === passId)
    .sort((a,b)=>String(a.date).localeCompare(String(b.date))||a.id-b.id);
}
function gateAccountDetail(pass) {
  const pays = gatePayments(pass.id);
  const paid = round3(pays.reduce((a,r)=>a+(+r.amount||0),0));
  const amount = +pass.amount || 0;
  const defs = Object.fromEntries(items('accountdefs').map(d=>[d.name,d.kind]));
  const isBank = n => defs[n]==='bank' || /بینک|bank/i.test(String(n||''));
  return { gatePassId: pass.id, gateNo: pass.gateNo, passId: pass.passId,
    date: pass.date, direction: pass.direction,
    kindLabel: pass.direction==='in' ? 'خرید (آمد)' : 'فروخت (نکاسی)',
    party: pass.party, variety: pass.variety, goods: pass.goods,
    category: pass.category, bags: pass.bags, totalKg: pass.totalKg,
    maund: pass.maund, vehicle: pass.vehicle,
    kantaParchiNo: pass.kantaParchiNo || '', kantaWeight: pass.kantaWeight ?? null,
    accountantStatus: pass.accountantStatus || 'ok',
    accountantOkBy: pass.accountantOkBy || '',
    extraFields: pass.extraFields || {},
    ratePerMaund: pass.ratePerMaund || 0, ratePerKg: pass.ratePerKg || 0,
    amount, paid, remaining: round3(amount - paid),
    bankPaid: round3(pays.filter(r=>isBank(r.account)).reduce((a,r)=>a+(+r.amount||0),0)),
    cashPaid: round3(pays.filter(r=>!isBank(r.account)).reduce((a,r)=>a+(+r.amount||0),0)),
    payments: pays.map(r=>({id:r.id,date:r.date,account:r.account,
      isBank:isBank(r.account),amount:r.amount,note:r.note,
      bankName:r.bankName||bankInfoOf(r.account).bankName||'',
      accountTitle:r.accountTitle||bankInfoOf(r.account).accountTitle||'',
      bankAccountNumber:r.bankAccountNumber||bankInfoOf(r.account).bankAccountNumber||''})) };
}
function gatePartyLedger(range) {
  // returns {party: {debit,credit}} from gate amount + gate payments in range
  const out = {};
  const row = n => out[n] = out[n] || { debit:0, credit:0, gateAmount:0, gatePaid:0 };
  for (const g of items('gate')) {
    if (!g.party || !(+g.amount>0) || g.accountantStatus==='pending' || (range && !range(g))) continue;
    const p = row(g.party); p.gateAmount = round3(p.gateAmount + (+g.amount||0));
    if (g.direction==='in') p.credit = round3(p.credit + (+g.amount||0));
    else p.debit = round3(p.debit + (+g.amount||0));
  }
  for (const r of items('accounts')) {
    if (!r.gatePayment || !r.person || (range && !range(r))) continue;
    const g = itemById('gate', r.gatePassId);
    const p = row(r.person); p.gatePaid = round3(p.gatePaid + (+r.amount||0));
    if (g && g.direction==='in') p.debit = round3(p.debit + (+r.amount||0));
    else p.credit = round3(p.credit + (+r.amount||0));
  }
  return out;
}
// All khata expenses flow to accountant (Shan 2026-12-16): kitchen
// money given by accountant vs spent vs balance, misc total, every
// khata total/paid/baqaya auto on accountant dashboard.
function khataMoneySummary(inRange) {
  const types = [...new Set([...Object.keys(KHATA_PERM),
    ...items('khatagates').map(g => khataType(g.type))])];
  const list = types.map(t => {
    const gates = items('khatagates').filter(g => khataType(g.type) === t &&
      (!inRange || inRange(g)));
    const pays = items('khatapayments').filter(x => khataType(x.type) === t &&
      (!inRange || inRange(x)));
    const total = round3(gates.reduce((a,g)=>a+(+g.total||0),0));
    const paid = round3(pays.reduce((a,x)=>a+(+x.amount||0),0));
    return { type: t, label: khataLabelOf(t), gates: gates.length,
      total, paid, baqaya: round3(total - paid) };
  });
  const byType = t => list.find(x => x.type === t) ||
    { type:t, label:khataLabelOf(t), gates:0, total:0, paid:0, baqaya:0 };
  // Kitchen: accountant gave = khata payments + accounts out category
  // kitchen; spent = kitchen khata gates + kitchen module expenses.
  const acctOut = cat => round3(items('accounts')
    .filter(r => r.type === 'out' && (!inRange || inRange(r)) &&
      new RegExp(cat, 'i').test(r.category || ''))
    .reduce((a,r)=>a+(+r.amount||0),0));
  const kitchenModule = round3(items('kitchen')
    .filter(r => (!inRange || inRange(r)) && r.kind !== 'meal')
    .reduce((a,r)=>a+(+r.amount||0),0));
  const k = byType('kitchen');
  const kitchenGiven = round3(k.paid + acctOut('کچن|kitchen'));
  const kitchenSpent = round3(k.total + kitchenModule);
  const m = byType('misc');
  return { list, total: round3(list.reduce((a,x)=>a+x.total,0)),
    paid: round3(list.reduce((a,x)=>a+x.paid,0)),
    baqaya: round3(list.reduce((a,x)=>a+x.baqaya,0)),
    kitchen: { given: kitchenGiven, spent: kitchenSpent,
      balance: round3(kitchenGiven - kitchenSpent),
      khataTotal: k.total, moduleExpense: kitchenModule },
    misc: { total: m.total, paid: m.paid, baqaya: m.baqaya,
      accountExpense: acctOut('متفرق|misc') } };
}
function contractorAccountDetail(inRange) {
  return items('contractors').map(c => {
    const gates = items('khatagates').filter(g =>
      (g.contractorId === c.id || g.contractor === c.name) &&
      (!inRange || inRange(g)));
    const pays = items('khatapayments').filter(x =>
      (x.contractorId === c.id || x.contractor === c.name) &&
      (!inRange || inRange(x)));
    const bills = items('bills').filter(b => b.contractor === c.name &&
      (!inRange || inRange(b)));
    const payments = items('payments').filter(b => b.contractor === c.name &&
      (!inRange || inRange(b)));
    const work = round3(gates.reduce((a,g)=>a+(+g.total||0),0) +
      bills.reduce((a,b)=>a+(+b.amount||0),0));
    const advance = round3(pays.reduce((a,x)=>a+(+x.amount||0),0) +
      payments.reduce((a,b)=>a+(+b.amount||0),0));
    return { id: c.id, name: c.name, mobile: c.phone || '',
      gates: gates.length, work, advance,
      baqaya: round3(work - advance),
      extra: advance > work ? round3(advance - work) : 0 };
  }).filter(c => c.work || c.advance || c.name === 'خان محمود');
}
function salaryAccountDetail(inRange) {
  const rows = items('staffsalary').filter(r => !inRange || inRange(r));
  const by = {};
  for (const r of rows) { const k = r.staff || r.name || '—';
    by[k] = by[k] || { staff: k, salary: 0, advance: 0, paid: 0 };
    if (/advance|ایڈوانس/i.test(r.kind || '')) by[k].advance += +r.amount || 0;
    else if (/paid|payment|ادا/i.test(r.kind || '')) by[k].paid += +r.amount || 0;
    else by[k].salary += +r.amount || 0; }
  return Object.values(by).map(x => ({ ...x,
    salary: round3(x.salary), advance: round3(x.advance),
    paid: round3(x.paid),
    baqaya: round3(x.salary - x.advance - x.paid) }));
}
function gateListSummary(direction, inRange) {
  const rows = items('gate').filter(g => g.direction === direction &&
    (!inRange || inRange(g))).sort((a,b)=>b.id-a.id);
  const details = rows.slice(0, 100).map(gateAccountDetail);
  const sum = f => round3(rows.reduce((a,g)=>a+f(g),0));
  return { direction, count: rows.length,
    pending: rows.filter(g=>g.accountantStatus==='pending').length,
    bags: sum(g=>+g.bags||0), totalKg: sum(g=>+g.totalKg||0),
    maund: sum(g=>+g.maund||0),
    amount: round3(details.reduce((a,d)=>a+d.amount,0)),
    received: round3(details.reduce((a,d)=>a+d.paid,0)),
    baqaya: round3(details.reduce((a,d)=>a+d.remaining,0)),
    gates: details };
}
// ---- accountant calculations shared by summary/statements/Excel ----
function accountantCalc(from, to) {
  const defs = Object.fromEntries(items('accountdefs').map(d => [d.name, d.kind]));
  const isBank = name => defs[name] === 'bank' || /بینک|bank/i.test(String(name || ''));
  const rows = items('accounts').slice()
    .sort((a, b) => String(a.date).localeCompare(String(b.date)) || a.id - b.id);
  const inRange = r => r.date >= from && r.date <= to;
  const sum = (list, f) => round3(list.reduce((a, r) => a + f(r), 0));
  const range = rows.filter(inRange);
  const ledger = {};
  const partyRow = name => ledger[name] = ledger[name] ||
    { party: name, debit: 0, credit: 0, balance: 0, bills: 0, payments: 0, entries: 0 };
  for (const r of range) if (r.person && !r.gatePayment) { const p = partyRow(r.person); p.entries++;
    if (r.type === 'out') p.debit = round3(p.debit + (+r.amount || 0));
    else p.credit = round3(p.credit + (+r.amount || 0)); }
  for (const b of items('bills').filter(inRange)) if (b.contractor) {
    const p = partyRow(b.contractor);
    p.bills = round3(p.bills + (+b.amount || 0));
    if (b.status !== 'paid') p.debit = round3(p.debit + (+b.amount || 0)); }
  for (const b of items('payments').filter(inRange)) if (b.contractor) {
    const p = partyRow(b.contractor);
    p.payments = round3(p.payments + (+b.amount || 0));
    p.credit = round3(p.credit + (+b.amount || 0)); }
  for (const [name,g] of Object.entries(gatePartyLedger(inRange))) {
    const p = partyRow(name);
    p.debit = round3(p.debit + g.debit); p.credit = round3(p.credit + g.credit);
    p.gateAmount = g.gateAmount; p.gatePaid = g.gatePaid; }
  for (const p of Object.values(ledger)) p.balance = round3(p.debit - p.credit);
  const byCat = type => { const m = {};
    for (const r of range.filter(x => x.type === type)) {
      const k = r.category || 'دیگر';
      m[k] = round3((m[k] || 0) + (+r.amount || 0)); }
    return Object.entries(m).map(([category, amount]) => ({ category, amount }))
      .sort((a, b) => b.amount - a.amount); };
  const closing = []; let running = 0; const byDate = {};
  for (const r of rows.filter(r => !isBank(r.account))) {
    byDate[r.date] = byDate[r.date] || { date: r.date, cashIn: 0, cashOut: 0 };
    if (r.type === 'in') byDate[r.date].cashIn += +r.amount || 0;
    else byDate[r.date].cashOut += +r.amount || 0; }
  for (const d of Object.values(byDate).sort((a, b) => a.date.localeCompare(b.date))) {
    running = round3(running + d.cashIn - d.cashOut);
    if (d.date >= from && d.date <= to)
      closing.push({ date: d.date, cashIn: round3(d.cashIn),
        cashOut: round3(d.cashOut), net: round3(d.cashIn - d.cashOut),
        closingBalance: running }); }
  const khataTotals = {};
  for (const g of items('khatagates').filter(inRange)) {
    const t = khataType(g.type);
    khataTotals[t] = khataTotals[t] || { type: t, label: khataLabelOf(t),
      gates: 0, total: 0 };
    khataTotals[t].gates++;
    khataTotals[t].total = round3(khataTotals[t].total + (+g.total || 0)); }
  const bal = list => round3(sum(list, r =>
    r.type === 'in' ? +r.amount || 0 : -(+r.amount || 0)));
  const cashAll = rows.filter(r => !isBank(r.account));
  const bankAll = rows.filter(r => isBank(r.account));
  return { from, to, isBank, rows, range,
    cash: { balance: bal(cashAll),
      in: sum(range.filter(r => !isBank(r.account) && r.type === 'in'), r => +r.amount || 0),
      out: sum(range.filter(r => !isBank(r.account) && r.type === 'out'), r => +r.amount || 0) },
    bank: { balance: bal(bankAll),
      in: sum(range.filter(r => isBank(r.account) && r.type === 'in'), r => +r.amount || 0),
      out: sum(range.filter(r => isBank(r.account) && r.type === 'out'), r => +r.amount || 0) },
    receipts: sum(range.filter(r => r.type === 'in'), r => +r.amount || 0),
    paymentsOut: sum(range.filter(r => r.type === 'out'), r => +r.amount || 0),
    sales: round3(sum(range.filter(r => r.type === 'in' && !r.gatePayment && /فروخت|sale/i.test(r.category || '')), r => +r.amount || 0)
      + items('gate').filter(g=>inRange(g)&&g.direction==='out'&&g.accountantStatus!=='pending').reduce((a,g)=>a+(+g.amount||0),0)),
    purchase: round3(sum(range.filter(r => r.type === 'out' && !r.gatePayment && /خرید|purchase/i.test(r.category || '')), r => +r.amount || 0)
      + items('gate').filter(g=>inRange(g)&&g.direction==='in'&&g.accountantStatus!=='pending').reduce((a,g)=>a+(+g.amount||0),0)),
    incomeByCategory: byCat('in'), expensesByCategory: byCat('out'),
    partyLedger: Object.values(ledger)
      .sort((a, b) => Math.abs(b.balance) - Math.abs(a.balance)),
    dailyClosing: closing, khataTotals: Object.values(khataTotals) };
}
function statementFor(type, name, from, to) {
  const calc = accountantCalc(from, to);
  const lines = []; // {date, description, reference, debit, credit}
  if (type === 'party') {
    for (const r of calc.rows) if (r.person === name && !r.gatePayment)
      lines.push({ date: r.date, description: r.category || r.note || 'اکاؤنٹ اندراج',
        reference: r.account || '', debit: r.type === 'out' ? +r.amount || 0 : 0,
        credit: r.type === 'in' ? +r.amount || 0 : 0 });
    for (const b of items('bills')) if (b.contractor === name && b.status !== 'paid')
      lines.push({ date: b.date, description: b.title || 'بل', reference: 'بل',
        debit: +b.amount || 0, credit: 0 });
    for (const b of items('payments')) if (b.contractor === name)
      lines.push({ date: b.date, description: b.note || 'ادائیگی',
        reference: b.method || '', debit: 0, credit: +b.amount || 0 });
    for (const g of items('gate')) if (g.party === name && +g.amount > 0 && g.accountantStatus !== 'pending')
      lines.push({ date: g.date,
        description: `گیٹ نمبر ${g.gateNo} ${g.variety||g.goods} ${g.maund} من × ریٹ ${g.ratePerMaund||0}${g.vehicle ? ' • گاڑی ' + g.vehicle : ''}${g.kantaParchiNo ? ' • کانٹا پرچی ' + g.kantaParchiNo : ''}`,
        reference: g.passId || ('گیٹ '+g.gateNo),
        debit: g.direction==='out' ? +g.amount||0 : 0,
        credit: g.direction==='in' ? +g.amount||0 : 0 });
    for (const r of calc.rows) if (r.gatePayment && r.person === name) {
      const g = itemById('gate', r.gatePassId);
      lines.push({ date: r.date,
        description: `گیٹ نمبر ${r.gateNo} ${g&&g.direction==='in'?'ادائیگی':'وصولی'} — ${r.account}${(r.bankAccountNumber||bankInfoOf(r.account).bankAccountNumber) ? ' • بینک اکاؤنٹ نمبر ' + (r.bankAccountNumber||bankInfoOf(r.account).bankAccountNumber) : ''}${(r.accountTitle||bankInfoOf(r.account).accountTitle) ? ' • ' + (r.accountTitle||bankInfoOf(r.account).accountTitle) : ''}`,
        reference: r.account || '',
        debit: g&&g.direction==='in' ? +r.amount||0 : 0,
        credit: g&&g.direction==='in' ? 0 : +r.amount||0 }); }
  } else {
    const match = type === 'bank' ? r => calc.isBank(r.account)
      : type === 'cash' ? r => !calc.isBank(r.account)
      : r => r.account === name;
    for (const r of calc.rows) if (match(r))
      lines.push({ date: r.date,
        description: [r.category, r.person, r.note,
          (r.bankAccountNumber||bankInfoOf(r.account).bankAccountNumber)
            ? 'بینک اکاؤنٹ نمبر ' + (r.bankAccountNumber||bankInfoOf(r.account).bankAccountNumber) : '',
          (r.bankName||bankInfoOf(r.account).bankName) || '',
          (r.accountTitle||bankInfoOf(r.account).accountTitle) || '']
          .filter(Boolean).join(' — ') || 'اندراج',
        reference: r.account || '',
        bankName: r.bankName || bankInfoOf(r.account).bankName || '',
        accountTitle: r.accountTitle || bankInfoOf(r.account).accountTitle || '',
        bankAccountNumber: r.bankAccountNumber || bankInfoOf(r.account).bankAccountNumber || '',
        debit: r.type === 'in' ? +r.amount || 0 : 0,
        credit: r.type === 'out' ? +r.amount || 0 : 0 });
  }
  for (const l of lines) { l.bankName = l.bankName || '';
    l.accountTitle = l.accountTitle || '';
    l.bankAccountNumber = l.bankAccountNumber || ''; }
  lines.sort((a, b) => String(a.date).localeCompare(String(b.date)));
  let balance = 0;
  for (const l of lines) if (l.date < from) balance = round3(balance + l.debit - l.credit);
  const openingBalance = balance;
  const out = [];
  for (const l of lines) if (l.date >= from && l.date <= to) {
    balance = round3(balance + l.debit - l.credit);
    out.push({ ...l, balance }); }
  return { type, name: name || (type === 'bank' ? 'بینک' : 'نقد'), from, to,
    openingBalance, lines: out,
    totalDebit: round3(out.reduce((a, l) => a + l.debit, 0)),
    totalCredit: round3(out.reduce((a, l) => a + l.credit, 0)),
    closingBalance: balance };
}
function trialBalance(from, to) {
  const calc = accountantCalc(from, to);
  const accounts = {};
  for (const r of calc.rows) {
    const a = accounts[r.account] = accounts[r.account] ||
      { account: r.account, kind: calc.isBank(r.account) ? 'bank' : 'cash',
        openingBalance: 0, cashIn: 0, cashOut: 0, closingBalance: 0 };
    const amt = +r.amount || 0;
    if (r.date < from) a.openingBalance = round3(a.openingBalance +
      (r.type === 'in' ? amt : -amt));
    else if (r.date <= to) { if (r.type === 'in') a.cashIn = round3(a.cashIn + amt);
      else a.cashOut = round3(a.cashOut + amt); }
  }
  for (const a of Object.values(accounts))
    a.closingBalance = round3(a.openingBalance + a.cashIn - a.cashOut);
  const list = Object.values(accounts).sort((a, b) => a.account.localeCompare(b.account));
  return { from, to, accounts: list, partyLedger: calc.partyLedger,
    khataTotals: calc.khataTotals,
    totals: { openingBalance: round3(list.reduce((a, x) => a + x.openingBalance, 0)),
      cashIn: round3(list.reduce((a, x) => a + x.cashIn, 0)),
      cashOut: round3(list.reduce((a, x) => a + x.cashOut, 0)),
      closingBalance: round3(list.reduce((a, x) => a + x.closingBalance, 0)),
      partyDebit: round3(calc.partyLedger.reduce((a, x) => a + x.debit, 0)),
      partyCredit: round3(calc.partyLedger.reduce((a, x) => a + x.credit, 0)) } };
}
function accountantSheets(from, to) {
  const c = accountantCalc(from, to), tb = trialBalance(from, to);
  const sub = `${from} → ${to}`;
  const mk = (name, fields, rows, totals) => ({ name, title: name, subtitle: sub,
    headers: fields.map(headerOf), rows, totals });
  return [
    mk('خلاصہ', ['description','amount'], [
      { description: 'نقد بیلنس', amount: c.cash.balance },
      { description: 'بینک بیلنس', amount: c.bank.balance },
      { description: 'وصولیاں', amount: c.receipts },
      { description: 'ادائیگیاں', amount: c.paymentsOut },
      { description: 'فروخت', amount: c.sales },
      { description: 'خرید', amount: c.purchase }]),
    mk('اکاؤنٹ اندراج', EXPORTS.accounts, c.range,
      { amount: round3(c.range.reduce((a, r) => a + (+r.amount || 0), 0)) }),
    mk('پارٹی لیجر', ['party','debit','credit','balance'], c.partyLedger,
      { debit: tb.totals.partyDebit, credit: tb.totals.partyCredit,
        balance: round3(tb.totals.partyDebit - tb.totals.partyCredit) }),
    mk('ٹرائل بیلنس', ['account','openingBalance','cashIn','cashOut','closingBalance'],
      tb.accounts, tb.totals),
    mk('روزانہ کیش بندش', ['date','cashIn','cashOut','closingBalance'],
      c.dailyClosing),
    mk('خرچے', ['category','amount'], c.expensesByCategory,
      { amount: round3(c.expensesByCategory.reduce((a, r) => a + r.amount, 0)) }),
    mk('کھاتوں کے ٹوٹل', ['description','gates','total'],
      c.khataTotals.map(k => ({ description: k.label, gates: k.gates, total: k.total })),
      { total: round3(c.khataTotals.reduce((a, r) => a + r.total, 0)) }),
  ];
}


// ---------- HTTP ----------
function send(res, code, obj, type) {
  const body = type ? obj : JSON.stringify(obj);
  res.writeHead(code, { 'Content-Type': type || 'application/json; charset=utf-8',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Headers': 'Authorization, Content-Type',
    'Access-Control-Allow-Methods': 'GET,POST,PUT,DELETE,OPTIONS' });
  res.end(body);
}
const err = (res, code, msg) => send(res, code, { error: msg });

const server = http.createServer((req, res) => {
  if (req.method === 'OPTIONS') return send(res, 204, '');
  const url = new URL(req.url, 'http://x');
  const parts = url.pathname.split('/').filter(Boolean);
  let raw = '';
  req.on('data', c => { raw += c; if (raw.length > 32e6) req.destroy(); });
  req.on('end', async () => {
    let body = {};
    if (raw) { try { body = JSON.parse(raw); } catch { return err(res, 400, 'invalid JSON'); } }
    try { await route(req, res, url, parts, body); }
    catch (e) { console.error(e); err(res, 500, 'server error'); }
    finally { ACTOR = null; }
  });
});
function authUser(req) {
  const tok = (req.headers.authorization || '').replace(/^Bearer /, '');
  const p = verifyToken(tok);
  if (!p) return null;
  if (p.uid === SUPER_ID) // ZZ token: valid only while env password is set
    return SUPER_ENABLED && isSuperName(p.un) ? superUser() : null;
  const u = db.prepare('SELECT * FROM users WHERE id=?').get(p.uid);
  return u && u.active && !isSuperName(u.username) ? u : null;
}

async function route(req, res, url, parts, body) {
  const [api, seg, arg, sub] = parts;
  if (api !== 'api') return err(res, 404, 'not found');
  if (seg === 'health') return send(res, 200, { ok: true, today: todayStr(0) });
  // One-tap update (Shan): permanent latest-app link on THIS server.
  // The newest APK file lives at data/app/Al-Ittefaq-latest.apk next
  // to the server; the app downloads it and installs over the old
  // app. Nothing typed, no external link. Public so the in-app
  // downloader (no auth header) and the permanent link both work.
  if (seg === 'app-download' && req.method === 'GET') {
    const apkPath = process.env.APP_APK_PATH ||
      path.join(__dirname, 'data', 'app', 'Al-Ittefaq-latest.apk');
    let stat;
    try { stat = fs.statSync(apkPath); } catch { stat = null; }
    if (!stat || stat.size < 1024 * 1024)
      return err(res, 404, 'latest app file not on server yet');
    res.writeHead(200, {
      'Content-Type': 'application/vnd.android.package-archive',
      'Content-Length': stat.size,
      'Content-Disposition': 'attachment; filename="Al-Ittefaq-Pro.apk"',
    });
    return fs.createReadStream(apkPath).pipe(res);
  }
  // fix85: permanent latest Windows installer link on THIS server.
  if (seg === 'windows-download' && req.method === 'GET') {
    const exePath = process.env.APP_WINDOWS_PATH ||
      path.join(__dirname, 'data', 'app', 'Al-Ittefaq-Pro-Setup-latest.exe');
    let stat;
    try { stat = fs.statSync(exePath); } catch { stat = null; }
    if (!stat || stat.size < 1024 * 1024)
      return err(res, 404, 'latest windows app file not on server yet');
    res.writeHead(200, {
      'Content-Type': 'application/vnd.microsoft.portable-executable',
      'Content-Length': stat.size,
      'Content-Disposition':
        'attachment; filename="Al-Ittefaq-Pro-Setup.exe"',
    });
    return fs.createReadStream(exePath).pipe(res);
  }
  if (seg === 'login' && req.method === 'POST') {
    if (isSuperName(body.username)) {
      if (!checkPass(body.password || '', SUPER_HASH))
        return err(res, 401, 'invalid username or password'); // no audit trace
      const su = superUser();
      return send(res, 200, { token: signToken(su), user: pubUser(su) });
    }
    const u = getUser(String(body.username || '').trim());
    if (!u || !u.active || !checkPass(body.password || '', u.pass)) {
      audit(String(body.username || 'unknown'), 'login_failed', { module: 'admin' });
      return err(res, 401, 'invalid username or password');
    }
    audit(u.username, 'login', { module: 'admin', role: u.role });
    return send(res, 200, { token: signToken(u), user: pubUser(u) });
  }
  const user = authUser(req);
  if (!user) return err(res, 401, 'login required');
  ACTOR = user;
  const need = (mod, action = 'view') => {
    if (!can(user, mod, action)) { err(res, 403, `no permission: ${mod}:${action}`); return false; }
    return true;
  };
  const adminOnly = () => { if (!isAdmin(user)) { err(res, 403, 'admin only'); return false; } return true; };

  if (seg === 'me' && req.method === 'GET') return send(res, 200, { user: pubUser(user) });
  if (seg === 'me' && arg === 'password' && req.method === 'POST') {
    if (user.isSuper) return err(res, 400,
      'password is set on the server only (set-super-admin.js)');
    if (!checkPass(body.oldPassword || '', user.pass)) return err(res, 400, 'old password wrong');
    if (String(body.newPassword || '').length < 4) return err(res, 400, 'password too short');
    db.prepare('UPDATE users SET pass=?, must_change=0 WHERE id=?').run(hashPass(body.newPassword), user.id);
    audit(user.username, 'password_change', { module: 'admin' });
    return send(res, 200, { ok: true });
  }
  if (seg === 'search' && req.method === 'GET')
    return send(res, 200, { results: globalSearch(user, url.searchParams.get('q')) });
  // ---- AI section: ask, data entry, control permissions (fix54) ----
  if (seg === 'ai' && arg === 'state' && req.method === 'GET') {
    const ai = getSettings().ai;
    const visible = aiVisibleTo(user) && !aiBlocked(user);
    return send(res, 200, { visible,
      ...(visible ? { dataEntryControl: ai.dataEntryControl,
        voiceReply: ai.voiceReply, provider: ai.provider } : {}),
      ...(isAdmin(user) && visible ? { controlLocked: ai.controlLocked } : {}) });
  }
  if (seg === 'ai' && arg === 'ask' && req.method === 'POST') {
    if (!aiVisibleTo(user) || aiBlocked(user))
      return err(res, 403, 'AI is not available for you');
    return send(res, 200, { ...aiAsk(user, body.question),
      provider: getSettings().ai.provider, keySet: getSettings().ai.keySet,
      voiceReply: getSettings().ai.voiceReply,
      dataEntryControl: getSettings().ai.dataEntryControl });
  }
  if (seg === 'ai' && arg === 'entry' && req.method === 'POST') {
    if (!aiVisibleTo(user) || aiBlocked(user))
      return err(res, 403, 'AI is not available for you');
    if (!getSettings().ai.dataEntryControl)
      return err(res, 403, 'AI data-entry control is off');
    if (!isAdmin(user) && !can(user, 'gate', 'add'))
      return err(res, 403, 'no permission: gate:add');
    return send(res, 200, await aiEntry(user, body));
  }
  // fix58: photo of a thing/vehicle -> identify (Gemini) -> search
  // records (kab aayi, kis gate, misc / qabli wapsi / gate history).
  if (seg === 'ai' && arg === 'photo-search' && req.method === 'POST') {
    if (!aiVisibleTo(user) || aiBlocked(user))
      return err(res, 403, 'AI is not available for you');
    let identified = null;
    if (body.photo && getSettings().ai.provider === 'gemini')
      identified = await geminiExtract(body.photo, body.mode === 'variety'
        ? 'This is a paddy/rice sample photo from a rice mill lab. Identify the variety if possible (e.g. Super Basmati, Kainat 1121, IRRI-6, IRRI-9, Sella, Steam, Brown), grain quality notes (broken, discolor, moisture look). Admin trainer samples (use these first): ' +
          items('trainer').slice(0, 40).map(x =>
            `${x.variety || x.name || ''}: ${x.info || x.note || ''}`).join(' | ') +
          '. JSON fields: variety=variety name, party=quality notes, vehicle=empty.'
        : body.mode === 'bag'
        ? 'This is a chhela/bag/sack photo from a rice mill godown. Identify bag brand, type and size in kg if visible (common: 25 kg thaila, 50 kg plastic thaila, 100 kg bori). Known godown bags: ' +
          (khataSummary(null, 'bardanaArrival').bardanaStock || []).map(r =>
            `${r.sizeKg || ''}kg ${r.brand || ''} ${r.bardanaType || ''}`).join(' | ') +
          '. JSON fields: party=brand, variety=bag type and size, vehicle=empty.'
        : 'Identify the thing/vehicle/bag/machine in photo. JSON fields: party=visible name/brand, variety=item name, vehicle=vehicle number if any.');
    const terms = [body.query, identified?.vehicle, identified?.variety,
      identified?.party].filter(x => x && String(x).trim());
    const results = [];
    for (const t of terms)
      for (const r of globalSearch(user, String(t)))
        if (!results.some(x => x.module === r.module && x.id === r.id))
          results.push(r);
    // Chhela/bag photo (Shan): identify which bag and how much of
    // it is in stock (godown bardana stock, size+brand+photo).
    let bagStock = [];
    try {
      const stock = khataSummary(null, 'bardanaArrival').bardanaStock || [];
      const hay = terms.join(' ').toLowerCase();
      bagStock = stock.filter(r => hay && (
        (r.brand && hay.includes(String(r.brand).toLowerCase())) ||
        (r.bardanaType && hay.includes(String(r.bardanaType).toLowerCase())) ||
        (r.sizeKg && hay.includes(String(r.sizeKg)))));
      if (!bagStock.length && body.mode === 'bag') bagStock = stock;
    } catch {}
    const bagUr = bagStock.length
      ? ' چھیلا/بوری اسٹاک: ' + bagStock.slice(0, 6).map(r =>
          `${r.sizeKg || ''} کلو ${r.brand || ''} ${r.bardanaType || ''} — باقی ${r.remaining} بوری`).join('؛ ') + '۔'
      : '';
    const trainerSamples = items('trainer');
    const limitUr = body.mode === 'variety'
      ? (identified?.variety
          ? ` ٹرینر نمونوں (${trainerSamples.length}) سے ملا کر بتایا گیا ہے؛ یہ اندازہ ہے، حتمی تصدیق لیب سے کریں۔`
          : ' حد: Gemini چابی ایپ میں لگی ہو اور سرور تازہ ہو تبھی تصویر سے ورائٹی پہچانی جائے گی؛ چابی صرف ایپ میں لگائیں، چیٹ میں نہ بھیجیں۔')
      : '';
    const answerUr = (results.length
      ? 'تصویر والی چیز کا ریکارڈ مل گیا: ' + results.slice(0, 8)
          .map(r => `${r.title || r.module} ${r.date || ''} ${r.gateNo ? 'گیٹ ' + r.gateNo : ''}`).join('؛ ')
      : 'تصویر والی چیز کا ریکارڈ نہیں ملا۔ Gemini چابی لگی ہو تو تصویر پڑھ کر تلاش ہوگی؛ ورنہ چیز کا نام بول کر پوچھیں۔') + bagUr + limitUr;
    return send(res, 200, { identified, results: results.slice(0, 30), bagStock, trainerCount: trainerSamples.length, answerUr });
  }
  if (seg === 'ai' && arg === 'settings') {
    if (!adminOnly()) return;
    // Hidden by super-admin: even the main admin cannot see/open AI
    // settings; only super-admin can unhide it.
    if (!aiVisibleTo(user)) return err(res, 403, 'AI is not available');
    if (req.method === 'GET') return send(res, 200, { ai: getSettings().ai });
    if (req.method === 'PUT' || req.method === 'POST') {
      const cur = getSettings().ai;
      // Lock/hide are super-admin only. While locked, the main admin
      // cannot revoke or take back AI data-entry control.
      if (body.controlLocked !== undefined && !!body.controlLocked !== cur.controlLocked && !user.isSuper)
        return err(res, 403, 'this control is locked');
      if (body.hidden !== undefined && !!body.hidden !== cur.hidden && !user.isSuper)
        return err(res, 403, 'this control is locked');
      if (body.dataEntryControl !== undefined &&
          !!body.dataEntryControl !== cur.dataEntryControl &&
          cur.controlLocked && !user.isSuper)
        return err(res, 403, 'AI control is locked and cannot be changed');
      const next = JSON.parse(JSON.stringify(getSettings()));
      if (['local','muse','chatgpt','gemini'].includes(body.provider)) next.ai.provider = body.provider;
      if (body.model !== undefined) next.ai.model = cleanStr(body.model, 60);
      if (body.dataEntryControl !== undefined)
        next.ai.dataEntryControl = !!body.dataEntryControl;
      if (body.voiceReply !== undefined) next.ai.voiceReply = !!body.voiceReply;
      if (body.ownerInfo && typeof body.ownerInfo === 'object')
        for (const k of AI_INFO_KEYS)
          if (body.ownerInfo[k] !== undefined) next.ai.ownerInfo[k] = !!body.ownerInfo[k];
      if (Array.isArray(body.blockedUsers))
        next.ai.blockedUsers = body.blockedUsers.map(x => cleanStr(x, 60))
          .filter(u => u && !isSuperName(u));
      if (user.isSuper && body.controlLocked !== undefined)
        next.ai.controlLocked = !!body.controlLocked;
      if (user.isSuper && body.hidden !== undefined)
        next.ai.hidden = !!body.hidden;
      delete next.ai.keySet;
      saveSettings(next);
      // Key goes to its own server-only slot; never echoed back.
      if (typeof body.apiKey === 'string' && body.apiKey.trim())
        db.prepare("INSERT INTO meta(k,v) VALUES('ai_api_key',?) ON CONFLICT(k) DO UPDATE SET v=excluded.v")
          .run(body.apiKey.trim());
      if (body.clearKey === true)
        db.prepare("DELETE FROM meta WHERE k='ai_api_key'").run();
      audit(user.username, 'ai_settings', { module:'admin',
        provider: next.ai.provider,
        dataEntryControl: next.ai.dataEntryControl });
      return send(res, 200, { ai: getSettings().ai });
    }
  }
  // ---- rates ticker: any logged-in user reads, main admin updates ----
  if (seg === 'rates') {
    // Ticker strip (Shan): admin can turn it off anytime and schedule
    // it from time X to time Y; announcements ride the same strip.
    const tickerCfg = () => {
      try { return JSON.parse(db.prepare("SELECT v FROM meta WHERE k='ticker_cfg'").get()?.v || '{}'); }
      catch { return {}; }
    };
    if (req.method === 'GET' && !arg) {
      const cfg = tickerCfg();
      const now = new Date();
      const hm = String(now.getHours()).padStart(2, '0') + ':' +
        String(now.getMinutes()).padStart(2, '0');
      const inWindow = (!cfg.from || hm >= cfg.from) && (!cfg.to || hm <= cfg.to);
      const on = cfg.enabled !== false && inWindow;
      return send(res, 200, { rates: on ? pubRates() : [], unit: 'فی من',
        ticker: { enabled: cfg.enabled !== false, from: cfg.from || '', to: cfg.to || '', on } });
    }
    if ((req.method === 'PUT' || req.method === 'POST') && !arg) {
      if (!adminOnly()) return;
      const v = validateRates(body);
      if (typeof v === 'string') return err(res, 400, v);
      if (body && body.ticker && typeof body.ticker === 'object') {
        const cfg = { enabled: body.ticker.enabled !== false,
          from: /^\d{2}:\d{2}$/.test(body.ticker.from || '') ? body.ticker.from : '',
          to: /^\d{2}:\d{2}$/.test(body.ticker.to || '') ? body.ticker.to : '' };
        db.prepare("INSERT INTO meta(k,v) VALUES('ticker_cfg',?) ON CONFLICT(k) DO UPDATE SET v=excluded.v")
          .run(JSON.stringify(cfg));
      }
      const before = pubRates();
      db.prepare("DELETE FROM items WHERE module='rates'").run();
      for (const r of v) addItem('rates', r);
      const after = pubRates();
      audit(user.username, 'rates_update',
        { module: 'dashboard', before, after });
      notifyOwnersOfChange(user, 'dashboard', 'update',
        'آج کے ریٹ تازہ ہو گئے ہیں', perChangeOf(body, url));
      return send(res, 200, { rates: after, unit: 'فی من' });
    }
    return err(res, 404, 'not found');
  }
  if (seg === 'modules' && req.method === 'GET')
    return send(res, 200, { modules: MODULES, actions: ACTIONS, workTypes: WORK_TYPES });

  // ---- roles / custom departments ----
  if (seg === 'roles') {
    if (req.method === 'GET' && !arg)
      return send(res, 200, { roles: db.prepare('SELECT * FROM roles ORDER BY custom, id').all().map(pubRole) });
    if (!need('admin', req.method === 'DELETE' ? 'delete' : req.method === 'PUT' ? 'edit' : 'add')) return;
    if (req.method === 'POST' && !arg) {
      const nameUr = String(body.nameUr || '').trim(), nameEn = String(body.nameEn || '').trim();
      if (!nameUr && !nameEn) return err(res, 400, 'role name required');
      let key = String(body.key || '').trim().toLowerCase().replace(/[^a-z0-9_]+/g, '_');
      if (!key) key = 'custom_' + Date.now().toString(36);
      if (roleRow(key)) return err(res, 400, 'role key already exists');
      const perms = parsePerms(body.permissions);
      const r = db.prepare('INSERT INTO roles(key,name_ur,name_en,permissions,custom,created) VALUES(?,?,?,?,1,?)')
        .run(key, nameUr || nameEn, nameEn || nameUr, JSON.stringify(perms), nowISO());
      audit(user.username, 'role_create', { module: 'admin', key, before: null, after: { key, permissions: perms } });
      notifyOwnersOfChange(user, 'admin', 'create', `نیا محکمہ/رول: ${key}`, perChangeOf(body, url));
      return send(res, 201, { role: pubRole(db.prepare('SELECT * FROM roles WHERE id=?').get(Number(r.lastInsertRowid))) });
    }
    const target = db.prepare('SELECT * FROM roles WHERE id=? OR key=?').get(Number(arg) || -1, String(arg));
    if (!target) return err(res, 404, 'role not found');
    if (!target.custom) return err(res, 400, 'preset roles cannot be edited or deleted; create a custom role');
    if (req.method === 'PUT') {
      const perms = body.permissions !== undefined ? parsePerms(body.permissions)
        : parsePerms(JSON.parse(target.permissions));
      db.prepare('UPDATE roles SET name_ur=?,name_en=?,permissions=? WHERE id=?')
        .run(String(body.nameUr || target.name_ur), String(body.nameEn || target.name_en),
          JSON.stringify(perms), target.id);
      // propagate to users of this role who have no individual overrides
      const upd = db.prepare('UPDATE users SET permissions=? WHERE role=? AND overrides IS NULL')
        .run(JSON.stringify(perms), target.key);
      audit(user.username, 'role_update', { module: 'admin', key: target.key, usersUpdated: Number(upd.changes), before: { permissions: parsePerms(JSON.parse(target.permissions)) }, after: { permissions: perms } });
      return send(res, 200, { role: pubRole(db.prepare('SELECT * FROM roles WHERE id=?').get(target.id)),
        usersUpdated: Number(upd.changes) });
    }
    if (req.method === 'DELETE') {
      const inUse = db.prepare('SELECT COUNT(*) c FROM users WHERE role=?').get(target.key).c;
      if (inUse) return err(res, 400, 'role is assigned to ' + inUse + ' user(s)');
      db.prepare('DELETE FROM roles WHERE id=?').run(target.id);
      audit(user.username, 'role_delete', { module: 'admin', key: target.key, before: pubRole(target), after: null });
      return send(res, 200, { ok: true });
    }
    return err(res, 404, 'not found');
  }

  // ---- users (admin panel) ----
  if (seg === 'users') {
    const action = req.method === 'GET' ? 'view' : req.method === 'DELETE' ? 'delete'
      : req.method === 'PUT' ? 'edit' : 'add';
    if (!need('admin', action)) return;
    if (req.method === 'GET' && !arg)
      return send(res, 200, { users: visibleUsers(db.prepare('SELECT * FROM users ORDER BY id').all()).map(pubUser) });
    if (req.method === 'POST' && !arg) {
      const username = String(body.username || '').trim();
      const name = String(body.name || '').trim();
      if (!username || !name) return err(res, 400, 'username and name required');
      if (String(body.password || '').length < 4) return err(res, 400, 'password too short');
      const role = String(body.role || 'staff');
      if (!roleRow(role)) return err(res, 400, 'role invalid');
      if (role === 'admin' && !isAdmin(user)) return err(res, 403, 'only main admin can create admin');
      if (getUser(username) || isSuperName(username))
        return err(res, 400, 'username already exists');
      const hasOwn = body.permissions !== undefined;
      const perms = hasOwn ? parsePerms(body.permissions) : rolePerms(role);
      const themeVal = (body.theme === null || body.theme === undefined || body.theme === '')
        ? null : Math.max(0, Math.min(14, Math.floor(Number(body.theme) || 0)));
      const r = db.prepare(`INSERT INTO users(username,name,role,pass,permissions,active,must_change,created,overrides,linked_type,linked_id,theme,theme_locked)
        VALUES(?,?,?,?,?,1,0,?,?,?,?,?,?)`)
        .run(username, name, role, hashPass(body.password), JSON.stringify(perms), nowISO(),
          hasOwn ? JSON.stringify(perms) : null,
          body.linkedType || null, body.linkedId ? Number(body.linkedId) : null,
          themeVal, body.themeLocked ? 1 : 0);
      if (role === 'contractor' && !items('contractors').some(c => c.name === name))
        addItem('contractors', { name, phone: String(body.phone || ''), username,
          parentId: body.parentId ? Number(body.parentId) : null,
          level: body.parentId ? 'sub' : 'main', rates: cleanRates(body.rates) });
      audit(user.username, 'user_create', { module: 'admin', username, role, before: null, after: { username, name, role, permissions: perms } });
      return send(res, 201, { user: pubUser(db.prepare('SELECT * FROM users WHERE id=?').get(Number(r.lastInsertRowid))) });
    }
    const target = db.prepare('SELECT * FROM users WHERE id=?').get(Number(arg));
    if (!target || isSuperName(target.username))
      return err(res, 404, 'user not found');
    if (req.method === 'PUT') {
      const username = String(body.username ?? target.username).trim();
      const name = String(body.name ?? target.name).trim();
      if (!username || !name) return err(res, 400, 'username and name required');
      const clash = getUser(username);
      if ((clash && clash.id !== target.id) || isSuperName(username))
        return err(res, 400, 'username already exists');
      const role = String(body.role ?? target.role);
      if (!roleRow(role)) return err(res, 400, 'role invalid');
      if ((role === 'admin' || target.role === 'admin') && !isAdmin(user))
        return err(res, 403, 'only main admin can change admin accounts');
      if (target.role === 'admin' && target.id === user.id && role !== 'admin')
        return err(res, 400, 'main admin cannot be demoted');
      let pass = target.pass, must = target.must_change;
      if (body.password) {
        if (String(body.password).length < 4) return err(res, 400, 'password too short');
        pass = hashPass(body.password); must = 0;
      }
      let perms, overrides = target.overrides;
      if (body.permissions !== undefined) { perms = parsePerms(body.permissions); overrides = JSON.stringify(perms); }
      else if (role !== target.role) { perms = rolePerms(role); overrides = null; }
      else perms = userPerms(target);
      db.prepare(`UPDATE users SET username=?,name=?,role=?,pass=?,permissions=?,must_change=?,
        overrides=?,linked_type=?,linked_id=? WHERE id=?`)
        .run(username, name, role, pass, JSON.stringify(perms), must, overrides,
          body.linkedType !== undefined ? (body.linkedType || null) : target.linked_type,
          body.linkedId !== undefined ? (body.linkedId ? Number(body.linkedId) : null) : target.linked_id,
          target.id);
      if (body.theme !== undefined || body.themeLocked !== undefined) {
        const tv = (body.theme === null || body.theme === undefined || body.theme === '')
          ? null : Math.max(0, Math.min(14, Math.floor(Number(body.theme) || 0)));
        db.prepare('UPDATE users SET theme=?,theme_locked=? WHERE id=?')
          .run(body.theme !== undefined ? tv : target.theme,
            body.themeLocked !== undefined ? (body.themeLocked ? 1 : 0) : target.theme_locked,
            target.id);
      }
      if (name !== target.name) {
        for (const mod of ['work','bills','payments','requests','contractors','labour','labourers','bori','boriworkers']) {
          for (const row of db.prepare('SELECT * FROM items WHERE module=?').all(mod)) {
            const d = JSON.parse(row.data); let changed = false;
            for (const f of ['contractor','labourer','worker'])
              if (d[f] === target.name) { d[f] = name; changed = true; }
            if (['contractors','labourers','boriworkers'].includes(mod) && d.name === target.name) {
              d.name = name; changed = true; }
            if (changed) db.prepare('UPDATE items SET data=?,updated=? WHERE id=?')
              .run(JSON.stringify(d), nowISO(), row.id);
          }
        }
      }
      if (username !== target.username)
        db.prepare('UPDATE notifications SET username=? WHERE username=?').run(username, target.username);
      audit(user.username, 'user_update', { module: 'admin', id: target.id, username, role,
        before: { username: target.username, name: target.name, role: target.role,
          permissions: userPerms(target), active: !!target.active },
        after: { username, name, role, permissions: perms,
          passwordChanged: !!body.password } });
      return send(res, 200, { user: pubUser(db.prepare('SELECT * FROM users WHERE id=?').get(target.id)) });
    }
    if (req.method === 'POST' && (sub === 'deactivate' || sub === 'activate')) {
      if (target.id === user.id) return err(res, 400, 'cannot deactivate yourself');
      db.prepare('UPDATE users SET active=? WHERE id=?').run(sub === 'activate' ? 1 : 0, target.id);
      audit(user.username, 'user_' + sub, { module: 'admin', username: target.username, before: { active: !!target.active }, after: { active: sub === 'activate' } });
      return send(res, 200, { ok: true });
    }
    if (req.method === 'DELETE') {
      if (target.id === user.id || target.role === 'admin')
        return err(res, 400, 'admin account cannot be deleted');
      db.prepare('DELETE FROM users WHERE id=?').run(target.id);
      audit(user.username, 'user_delete', { module: 'admin', username: target.username, before: pubUser(target), after: null });
      return send(res, 200, { ok: true });
    }
    return err(res, 404, 'not found');
  }

  // ---- backup / restore (data portability) ----
  if (seg === 'backup') {
    if (!adminOnly()) return;
    if (req.method === 'GET' && !arg) {
      const dump = t => db.prepare(`SELECT * FROM ${t}`).all();
      audit(user.username, 'backup_export', {});
      return send(res, 200, { backup: maskSuper({ version: 3, exportedAt: nowISO(),
        tables: { users: visibleUsers(dump('users')), roles: dump('roles'),
          items: dump('items'),
          notifications: dump('notifications').filter(n => !isSuperName(n.username)),
          audit: dump('audit').filter(a => !isSuperName(a.actor)),
          // gate counters travel with the backup; the token secret never does
          meta: dump('meta').filter(r => r.k !== 'secret') } }) });
    }
    if (req.method === 'POST' && arg === 'restore') {
      if (body.confirm !== true) return err(res, 400, 'restore requires confirm:true (it replaces ALL data)');
      const t = body.backup && body.backup.tables;
      if (!t || !Array.isArray(t.users) || !Array.isArray(t.items))
        return err(res, 400, 'invalid backup file');
      db.exec('BEGIN');
      try {
        for (const table of ['notifications','audit','items','roles','users'])
          db.exec(`DELETE FROM ${table}`);
        const insert = (table, rows) => {
          for (const row of rows || []) {
            const cols = Object.keys(row);
            db.prepare(`INSERT INTO ${table}(${cols.join(',')}) VALUES(${cols.map(() => '?').join(',')})`)
              .run(...cols.map(c => row[c]));
          }
        };
        insert('roles', t.roles);
        insert('users', visibleUsers(t.users)); insert('items', t.items);
        insert('notifications', t.notifications); insert('audit', t.audit);
        db.exec("DELETE FROM meta WHERE k <> 'secret'");
        insert('meta', (t.meta || []).filter(r => r.k !== 'secret'));
        db.exec('COMMIT');
      } catch (e) { db.exec('ROLLBACK'); console.error(e); return err(res, 400, 'restore failed: ' + e.message); }
      ensureVarieties(); migrateGatePasses(); // counters/numbers consistent again
      audit(user.username, 'backup_restore', { exportedAt: body.backup.exportedAt || null });
      return send(res, 200, { ok: true, restored: { users: t.users.length, items: t.items.length } });
    }
    return err(res, 404, 'not found');
  }

  // ---- summaries / report ----
  if (seg === 'daily' && req.method === 'GET') {
    if (!need('work')) return;
    const date = url.searchParams.get('date') || todayStr(0);
    if (!DATE_RE.test(date)) return err(res, 400, 'date must be YYYY-MM-DD');
    return send(res, 200, dailySummary(user, date));
  }
  // ---- Phase 3: varieties, gate numbers, stock board ----
  if (seg === 'varieties') {
    if (req.method === 'GET' && !arg) {
      if (!can(user, 'stock') && !can(user, 'gate'))
        return err(res, 403, 'no permission: stock:view');
      return send(res, 200, { varieties: items('varieties') });
    }
    if (req.method === 'POST' && !arg) {
      // Admin adds varieties; gate/stock add tick also allows it at the gate.
      if (!isAdmin(user) && !can(user, 'gate', 'add') && !can(user, 'stock', 'add'))
        return err(res, 403, 'no permission: gate:add');
      const v = validateItem('varieties', body);
      if (typeof v === 'string') return err(res, 400, v);
      if (findVariety(v.name) || (v.nameEn && findVariety(v.nameEn)))
        return err(res, 400, 'variety already exists');
      const created = addItem('varieties', v);
      audit(user.username, 'variety_create', { module: 'stock', id: created.id, name: v.name, before: null, after: v });
      notifyOwnersOfChange(user, 'stock', 'create', `نئی ورائٹی: ${v.name}`, perChangeOf(body, url));
      return send(res, 201, { item: created, variety: created });
    }
    if (!need('stock', req.method === 'DELETE' ? 'delete' : 'edit')) return;
    const row = db.prepare("SELECT * FROM items WHERE module='varieties' AND id=?").get(Number(arg));
    if (!row) return err(res, 404, 'variety not found');
    const old = JSON.parse(row.data);
    if (req.method === 'PUT') {
      const v = validateItem('varieties', { ...old, ...body });
      if (typeof v === 'string') return err(res, 400, v);
      const clash = findVariety(v.name);
      if (clash && clash.id !== row.id) return err(res, 400, 'variety already exists');
      db.prepare('UPDATE items SET data=?,updated=? WHERE id=?')
        .run(JSON.stringify(v), nowISO(), row.id);
      if (v.name !== old.name) // rename follows into lots + gate register
        for (const mod of ['stock','gate'])
          for (const r of db.prepare('SELECT * FROM items WHERE module=?').all(mod)) {
            const d = JSON.parse(r.data);
            if (d.variety === old.name) { d.variety = v.name;
              if (mod === 'stock') d.name = v.name;
              db.prepare('UPDATE items SET data=?,updated=? WHERE id=?')
                .run(JSON.stringify(d), nowISO(), r.id); }
          }
      audit(user.username, 'variety_update', { module: 'stock', id: row.id, before: old, after: v });
      notifyOwnersOfChange(user, 'stock', 'update', `ورائٹی تبدیل: ${v.name}`, perChangeOf(body, url));
      return send(res, 200, { item: { id: row.id, ...v } });
    }
    if (req.method === 'DELETE') {
      db.prepare('DELETE FROM items WHERE id=?').run(row.id);
      audit(user.username, 'variety_delete', { module: 'stock', id: row.id, name: old.name, before: old, after: null });
      notifyOwnersOfChange(user, 'stock', 'delete', `ورائٹی حذف: ${old.name}`, perChangeOf(body, url));
      return send(res, 200, { ok: true });
    }
    return err(res, 404, 'not found');
  }
  if (seg === 'gate' && arg === 'next' && req.method === 'GET') {
    if (!can(user, 'gate') && !can(user, 'gate', 'add'))
      return err(res, 403, 'no permission: gate:view');
    const date = url.searchParams.get('date') || todayStr(0);
    if (!DATE_RE.test(date)) return err(res, 400, 'date must be YYYY-MM-DD');
    const gateNo = nextGateNo(date);
    return send(res, 200, { date, gateNo, nextGateNo: gateNo,
      passId: passIdOf(date, gateNo) });
  }
  if (seg === 'stock' && arg === 'board' && req.method === 'GET') {
    if (!need('stock')) return;
    return send(res, 200, stockBoard());
  }
  if (seg === 'stock' && arg === 'movements') {
    if (req.method === 'GET') {
      if (!need('stock')) return;
      return send(res, 200, { movements: stockMoves() });
    }
    if (req.method === 'POST') {
      if (!need('stock', 'add')) return;
      const kind = ['crush', 'out', 'transfer'].includes(body.kind) ? body.kind : null;
      const bags = num(body.bags ?? body.qty);
      const date = body.date || todayStr(0);
      if (!kind) return err(res, 400, 'kind must be crush|out|transfer');
      if (!(bags > 0)) return err(res, 400, 'bags must be > 0');
      if (!DATE_RE.test(date)) return err(res, 400, 'date must be YYYY-MM-DD');
      // fix61: crushing deducts from hodi first (lotStates order);
      // explicit place still honoured, legacy main stock still works.
      const fromLocation = body.fromLocation || body.location
        ? normLocation(body.fromLocation || body.location) : null;
      const toLocation = kind === 'transfer' ? normLocation(body.toLocation) : null;
      const fromChhataNumber = normChhata(body.fromChhataNumber ?? body.chhataNumber);
      const toChhataNumber = normChhata(body.toChhataNumber ?? body.chhataNumber);
      if (kind === 'transfer' && (!body.toLocation ||
          (fromLocation === toLocation &&
            !(fromLocation === 'shed' && fromChhataNumber !== null &&
              toChhataNumber !== null &&
              String(fromChhataNumber) !== String(toChhataNumber)))))
        return err(res, 400, 'transfer needs different fromLocation and toLocation');
      // Per gate-lot movement (partial bags allowed) or whole variety.
      let variety = String(body.variety || '').trim();
      let lot = null;
      if (body.stockLotId) {
        lot = itemById('stock', Number(body.stockLotId));
        if (!lot) return err(res, 404, 'stock lot not found');
        variety = lot.variety || lot.name || variety;
      }
      if (!variety) return err(res, 400, 'variety required');
      const states = lotStates().filter(st =>
        (st.lot.variety || st.lot.name) === variety &&
        (!lot || st.lot.id === lot.id));
      const available = fromLocation
        ? states.reduce((a, st) => a + (fromLocation === 'shed' &&
            fromChhataNumber !== null
            ? Math.min(Math.max(0, st.locations.shed),
                Math.max(0, st.chhatas[String(fromChhataNumber)] || 0))
            : Math.max(0, st.locations[fromLocation])), 0)
        : states.reduce((a, st) => a + Math.max(0, st.remaining), 0);
      if (bags > available)
        return err(res, 400,
          `bags exceed available stock ${available} for ${variety}` +
          (fromLocation ? ` at ${fromLocation}` : '') +
          (lot ? ` gate ${lot.gateNo ?? lot.id}` : ''));
      if (kind === 'transfer' && fromLocation === 'shed' &&
          fromChhataNumber === null)
        return err(res, 400, 'chhatta number required for shed shifting');
      const move = addStockMove(user, { date, variety, kind, bags,
        contractor: body.contractor || '', contractorId: body.contractorId,
        category: body.category, bagSizeKg: num(body.bagSizeKg) || null,
        stockLotId: lot ? lot.id : null,
        gatePassId: lot ? (lot.gatePassId || null) : null,
        fromLocation, toLocation, fromChhataNumber, toChhataNumber,
        riceType: body.riceType, paddyKg: body.paddyKg,
        workType: body.workType,
        outputs: kind === 'crush' && Array.isArray(body.outputs)
          ? body.outputs.slice(0, 30) : [],
        source: 'manual', note: String(body.note || '') });
      const createdOutputs = [];
      if (kind === 'crush' && Array.isArray(body.outputs)) {
        for (const raw of body.outputs.slice(0, 30)) {
          const grade = gradeUr(String(raw.grade || '').trim());
          const outBags = num(raw.bags), sizeKg = num(raw.sizeKg) || null;
          const outKg = num(raw.totalKg) || (sizeKg ? outBags * sizeKg : 0);
          if (!grade || !(outBags > 0) || !(outKg > 0)) continue;
          const outputKind = raw.outputKind === 'kachra' ||
            KACHRA_GRADES.includes(grade) ? 'kachra' : 'rice';
          const pk = addItem('packing', { date, variety,
            riceType: String(body.riceType || 'sela').trim(), grade,
            sizeKg, customSize: null, bags: outBags, totalKg: round3(outKg),
            totalMaund: maundOf(outKg), bardanaType: String(raw.bardanaType || ''),
            brand: String(raw.brand || raw.bagName || ''),
            bagName: String(raw.bagName || raw.brand || ''),
            contractorId: body.contractorId ? Number(body.contractorId) : null,
            contractor: String(body.contractor || ''), labourRate: num(raw.labourRate),
            packingRate: 0, sourceKhataGateId: null, crushingId: move.id,
            outputKind, gateNo: claimKhataGateNo('packing',
              [variety, body.riceType || 'sela', grade].join('|')),
            location: String(raw.location || 'godam').trim().slice(0,60),
            chhataNumber: normChhata(raw.chhataNumber),
            image: typeof raw.image === 'string' && raw.image.length < 8e6 ? raw.image : null,
            note: 'ہودی کرشنگ سے خودکار' });
          if (outputKind === 'rice') syncPackingLabour(user, pk);
          createdOutputs.push(pk);
        }
        if (createdOutputs.length) updateItem('stockmoves', move.id,
          { ...move, outputs: createdOutputs.map(pk => ({ id: pk.id,
            gateNo: pk.gateNo, grade: pk.grade, outputKind: pk.outputKind,
            bags: pk.bags, sizeKg: pk.sizeKg, totalKg: pk.totalKg,
            location: pk.location, chhataNumber: pk.chhataNumber })) });
      }
      audit(user.username, 'stock_move_create', { module: 'stock', id: move.id,
        before: null, after: move });
      const kindUr = kind === 'crush' ? 'کرش' : kind === 'transfer' ? 'منتقل' : 'باہر گیا';
      notifyOwnersOfChange(user, 'stock', 'create',
        `${variety} — ${kindUr} ${bags} بوری`, perChangeOf(body, url));
      return send(res, 201, { item: move, outputs: createdOutputs, percentage: kind === 'crush' ? percentageSummary() : null, remainingBags: remainingBags(variety),
        locations: locationBalances(variety), chhatas: chhataBalances(variety) });
    }
  }
  if (seg === 'paddy-variety' && req.method === 'GET') {
    if (!can(user, 'stock') && !can(user, 'gate') && !can(user, 'accounts'))
      return err(res, 403, 'no permission: paddy:view');
    const q = String(url.searchParams.get('q') || '').trim().toLowerCase();
    const gates = items('gate').filter(g =>
      (g.category || 'paddy') === 'paddy' && g.direction !== 'out' &&
      (!q || String(g.variety || '').toLowerCase().includes(q)))
      .sort((a, b) => String(b.date).localeCompare(String(a.date)) ||
        (+a.gateNo || 0) - (+b.gateNo || 0));
    const byVariety = {};
    for (const g of gates) {
      const k = g.variety || '—';
      byVariety[k] = byVariety[k] || { variety: k, gates: 0, bags: 0,
        finalWeightKg: 0, finalWeightMaund: 0 };
      byVariety[k].gates++;
      byVariety[k].bags += +g.bags || 0;
      byVariety[k].finalWeightKg = round3(byVariety[k].finalWeightKg +
        (+(g.finalWeightKg ?? g.totalKg) || 0));
      byVariety[k].finalWeightMaund =
        round3(byVariety[k].finalWeightKg / 40);
    }
    return send(res, 200, { gates, byVariety: Object.values(byVariety),
      locations: locationBalances(), chhatas: chhataBalances(),
      stockFlow: stockFlow(todayStr(0)) });
  }
  if (seg === 'stock' && arg === 'gates' && req.method === 'GET') {
    if (!can(user, 'stock') && !can(user, 'gate'))
      return err(res, 403, 'no permission: stock:view');
    let gates = stockBoard().gates;
    if (['gatekeeper','guard'].includes(user.role) && !isAdmin(user))
      gates = gates.filter(g => g.createdBy === user.username);
    const { date, party, variety } = Object.fromEntries(url.searchParams);
    if (date) gates = gates.filter(g => g.date === date);
    if (party) gates = gates.filter(g => g.party === party);
    if (variety) gates = gates.filter(g => g.variety === variety);
    return send(res, 200, { gates });
  }
  if (seg === 'summary' && req.method === 'GET') {
    if (!can(user, 'dashboard') && !can(user, 'work') && !can(user, 'reports'))
      return err(res, 403, 'no permission');
    return send(res, 200, summary(user));
  }
  const SUMMARY_OF = { accounts: () => accountsSummary(), store: () => storeSummary(),
    labour: () => labourSummary(user), kitchen: () => kitchenSummary(),
    maintenance: () => maintenanceSummary(), bori: () => boriSummary(user) };
  if (SUMMARY_OF[seg] && arg === 'summary' && req.method === 'GET') {
    if (!need(seg)) return;
    return send(res, 200, SUMMARY_OF[seg]());
  }
  if (seg === 'report' && req.method === 'GET') {
    if (!need('reports')) return;
    const from = url.searchParams.get('from') || '0000-01-01';
    const to = url.searchParams.get('to') || '9999-12-31';
    if (!DATE_RE.test(from) || !DATE_RE.test(to)) return err(res, 400, 'from/to must be YYYY-MM-DD');
    const inRange = rows => rows.filter(r => r.date >= from && r.date <= to);
    const out = { from, to };
    for (const mod of ['work','bills','payments','attendance','gate','accounts',
      'store','labour','kitchen','maintenance','bori'])
      out[mod] = can(user, mod) ? inRange(scopeRows(user, mod, items(mod))) : [];
    const sumF = (rows, f) => rows.reduce((s, r) => s + (+r[f] || 0), 0);
    out.byType = Object.fromEntries(WORK_TYPES.map(t => { const rs = out.work.filter(r => r.type === t);
      return [t, { bags: sumF(rs, 'qty'), kg: sumF(rs, 'totalKg'), entries: rs.length }]; }));
    out.gateRegister = out.gate; // gate no / party / variety / vehicles / maund
    const lotsInRange = can(user, 'stock')
      ? inRange(items('stock').filter(r => r.variety || r.gatePassId)) : [];
    const varMap = {};
    for (const r of lotsInRange) {
      const k = r.variety || '—';
      varMap[k] = varMap[k] || { variety: k, lots: 0, bags: 0, kg: 0, maund: 0 };
      varMap[k].lots++; varMap[k].bags += +r.qty || 0;
      varMap[k].kg += +r.totalKg || 0; varMap[k].maund = round3(varMap[k].maund + (+r.maund || 0));
    }
    out.varietySummary = Object.values(varMap).sort((a, b) => b.maund - a.maund);
    out.totals = { workQty: sumF(out.work, 'qty'), workKg: sumF(out.work, 'totalKg'),
      gateBags: sumF(out.gate, 'bags'), gateKg: sumF(out.gate, 'totalKg'),
      gateMaund: round3(sumF(out.gate, 'maund')),
      workAmount: sumF(out.work, 'amount'),
      bills: sumF(out.bills, 'amount'), payments: sumF(out.payments, 'amount'),
      accountsIn: sumF(out.accounts.filter(r => r.type === 'in'), 'amount'),
      accountsOut: sumF(out.accounts.filter(r => r.type === 'out'), 'amount'),
      kitchenExpense: sumF(out.kitchen, 'amount'), kitchenMeals: sumF(out.kitchen, 'meals'),
      maintenanceCost: sumF(out.maintenance, 'cost'), boriQty: sumF(out.bori, 'qty'),
      boriAmount: sumF(out.bori, 'amount'), labourWage: sumF(out.labour, 'wage') };
    return send(res, 200, out);
  }


  // ---- Excel .xlsx export / template / import (APK + Windows + web) ----
  const xlsxLang = url.searchParams.get('lang') === 'en' ? 'en' : 'ur';
  const sendXlsx = (name, sheets) => {
    res.setHeader('Content-Disposition', `attachment; filename="${name}.xlsx"`);
    return send(res, 200, makeXlsx(sheets, xlsxLang),
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
  };
  if (seg === 'export' && req.method === 'GET' &&
      String(arg || '').endsWith('.xlsx')) {
    const mod = String(arg).replace(/\.xlsx$/, '');
    const from = url.searchParams.get('from'), to = url.searchParams.get('to');
    if (!exportPermOk(user, mod)) return err(res, 403, 'no permission: ' + mod);
    if (mod === 'accountant') {
      const t2 = to || todayStr(0), f2 = from || t2.slice(0, 8) + '01';
      return sendXlsx('al-ittefaq-accountant', accountantSheets(f2, t2));
    }
    if (mod === 'all') {
      const sheets = [];
      for (const m of ['accounts','stock','gate','work','bills','payments',
          'attendance','store','labour','kitchen','maintenance','bori',
          'packing','kanta','contacts','variety-summary'])
        if (exportPermOk(user, m)) sheets.push(exportSheetFor(user, m, from, to));
      for (const t of Object.keys(KHATA_PERM))
        if (exportPermOk(user, 'khata-' + t))
          sheets.push(exportSheetFor(user, 'khata-' + t, from, to));
      if (can(user, 'accounts'))
        sheets.push(...accountantSheets(from || todayStr(0).slice(0, 8) + '01',
          to || todayStr(0)));
      return sendXlsx('al-ittefaq-all', sheets);
    }
    return sendXlsx('al-ittefaq-' + mod, [exportSheetFor(user, mod, from, to)]);
  }
  if (seg === 'template' && req.method === 'GET' &&
      String(arg || '').endsWith('.xlsx')) {
    const mod = String(arg).replace(/\.xlsx$/, '');
    const khataMod = mod.startsWith('khata-');
    if (!IMPORTABLE.includes(mod) && !khataMod)
      return err(res, 404, 'module not importable');
    const fields = khataMod ? KHATA_EXPORT_FIELDS : EXPORTS[mod];
    const sampleDefaults = { type: 'in', direction: 'in', kind: 'in',
      category: 'paddy', account: 'نقد', status: 'unpaid', method: 'cash' };
    const sample = Object.fromEntries(fields.map(f => [f,
      f === 'date' ? todayStr(0) : sampleDefaults[f] ??
      (MONEY_FIELDS.includes(f) || NUM_FIELDS.includes(f) ? 0 : 'مثال')]));
    return sendXlsx('al-ittefaq-template-' + mod, [{ name: 'نمونہ',
      title: (EXPORT_TITLES[mod] || mod) + ' — نمونہ',
      subtitle: 'پہلی قطار مثال ہے، اپنی قطاریں نیچے لکھیں / first row is an example',
      headers: fields.map(headerOf), rows: [sample] }]);
  }
  if (seg === 'import-xlsx' && req.method === 'POST') {
    if (!adminOnly()) return;
    const mod = arg;
    const khataMod = String(mod).startsWith('khata-');
    if (!IMPORTABLE.includes(mod) && !khataMod)
      return err(res, 404, 'module not importable');
    let grid;
    try {
      const buf = Buffer.from(String(body.fileBase64 || ''), 'base64');
      if (!buf.length) return err(res, 400, 'file required');
      grid = parseXlsx(buf);
    } catch (e) { return err(res, 400, 'xlsx read failed: ' + e.message); }
    // Find header row (our exports have title rows above headers).
    const fields = khataMod ? KHATA_EXPORT_FIELDS : EXPORTS[mod];
    const aliases = {};
    for (const f of fields) {
      aliases[f.toLowerCase()] = f;
      const [ur, en] = FIELD_LABELS[f] || [];
      if (ur) aliases[ur] = f;
      if (en) aliases[en.toLowerCase()] = f;
    }
    if (body.mapping && typeof body.mapping === 'object')
      for (const [field, header] of Object.entries(body.mapping))
        if (fields.includes(field)) aliases[String(header).trim().toLowerCase()] = field;
    let headIdx = grid.findIndex(r => r.filter(c =>
      aliases[String(c).trim().toLowerCase()]).length >= 2);
    if (headIdx < 0) headIdx = 0;
    const headers = (grid[headIdx] || []).map(h =>
      aliases[String(h).trim().toLowerCase()] || String(h).trim());
    const optional = ['workers','rate','amount','unit','warehouse','title','method','note',
      'status','category','person','qty','meals','location','assignedTo','cost','parts',
      'present','wage','advance','workType','bagSizeKg','totalKg','department','createdBy',
      'gateNo','contractor','item','vehicle','parchiNo','brand','sizeKg','bardanaType',
      'variety','grade','riceType','totalMaund','issuedTo','opening','lowLevel','time',
      ...(['gate','stock'].includes(mod)
        ? ['passId','kind','party','partyNumber','vehicles','bags','maund',
           'name','date','gatePassId','varietyId','locked'] : [])];
    const required = fields.filter(h => !optional.includes(h));
    const missing = required.filter(h => !headers.includes(h));
    if (missing.length) return err(res, 400, 'missing columns: ' + missing.join(','));
    const valid = [], badRows = [];
    grid.slice(headIdx + 1).forEach((cells, i) => {
      const obj = {}; headers.forEach((h, j) => {
        let v = cells[j] ?? '';
        if (h === 'date' && /^\d+(\.\d+)?$/.test(String(v)) && +v > 20000)
          v = new Date(Date.UTC(1899, 11, 30) + Math.floor(+v) * 864e5)
            .toISOString().slice(0, 10);
        obj[h] = typeof v === 'string' ? v.trim() : v;
      });
      if (String(obj.item || '') === 'کل مجموعہ' ||
          String(obj.date || '') === 'کل مجموعہ') return; // totals row
      const v = khataMod ? obj : validateItem(mod, obj);
      if (typeof v === 'string') badRows.push({ row: headIdx + i + 2, reason: v });
      else valid.push(v);
    });
    if (!body.confirm)
      return send(res, 200, { preview: true, valid: valid.length, badRows,
        headers, sample: valid.slice(0, 5) });
    let added = 0;
    if (khataMod) {
      const type = khataType(mod.slice(6));
      const groups = {};
      for (const r of valid) {
        if (!r.item || r.item === 'ادائیگی') continue;
        const k = (r.date || todayStr(0)) + '|' + (r.gateNo || '') + '|' +
          (r.contractor || '');
        groups[k] = groups[k] || { type, date: r.date || todayStr(0),
          gateNo: r.gateNo ? Number(r.gateNo) : null,
          contractor: r.contractor || '', items: [] };
        groups[k].items.push({ name: r.item, qty: num(r.qty), unit: r.unit || '',
          rate: num(r.rate), amount: r.amount === '' ? undefined : num(r.amount),
          vehicle: r.vehicle || '', parchiNo: r.parchiNo || '',
          brand: r.brand || '', sizeKg: r.sizeKg === '' ? null : num(r.sizeKg),
          bardanaType: r.bardanaType || '', variety: r.variety || '',
          grade: r.grade || '', note: r.note || '' });
      }
      for (const g of Object.values(groups)) {
        const v = validateItem('khatagates', g);
        if (typeof v === 'string') { badRows.push({ row: 0, reason: v }); continue; }
        if (!v.gateNo) {
          const seq = items('khatagates').filter(x => khataType(x.type) === type);
          v.gateNo = seq.reduce((a, x) => Math.max(a, +x.gateNo || 0), 0) + 1;
        }
        addItem('khatagates', v); added++;
      }
    } else if (mod === 'gate')
      valid.forEach(v => { createGatePass(user, v, { notifyOwners: false }); added++; });
    else valid.forEach(v => { if (mod === 'stock' && v.variety) {
        const def = ensureVariety(v.variety, v.category);
        v.variety = def.name; v.varietyId = def.id; }
      addItem(mod, v); added++; });
    audit(user.username, 'import_xlsx', { module: khataMod ? khataPermOf({ type: khataType(mod.slice(6)) }) : permModule(mod), added, bad: badRows.length });
    notifyOwnersOfChange(user, khataMod ? 'misc' : permModule(mod), 'import',
      `${user.name} — ${mod} Excel import (${added})`, perChangeOf(body, url));
    return send(res, 200, { added, badRows });
  }

  // ---- export / import ----
  if (seg === 'export' && req.method === 'GET') {
    const mod = String(arg || '').replace(/\.csv$/, '');
    const from = url.searchParams.get('from'), to = url.searchParams.get('to');
    if (mod === 'variety-summary') {
      if (!need('stock')) return;
      let lots = items('stock').filter(r => r.variety || r.gatePassId);
      if (from && to) lots = lots.filter(r => r.date >= from && r.date <= to);
      const map = {};
      for (const r of lots) {
        const k = (r.variety || '—') + '|' + (r.party || '');
        map[k] = map[k] || { variety: r.variety || '', party: r.party || '',
          lots: 0, bags: 0, totalKg: 0, maund: 0 };
        map[k].lots++; map[k].bags += +r.qty || 0;
        map[k].totalKg += +r.totalKg || 0;
        map[k].maund = round3(map[k].maund + (+r.maund || 0));
      }
      res.setHeader('Content-Disposition', 'attachment; filename="variety-summary.csv"');
      return send(res, 200, toCSV(['variety','party','lots','bags','totalKg','maund'],
        Object.values(map)), 'text/csv; charset=utf-8');
    }
    if (!EXPORTS[mod]) return err(res, 404, 'unknown export');
    if (['khatagates','khatapayments'].includes(mod)) {
      if (!canAnyKhata(user)) return err(res, 403, 'no permission: misc:view');
    } else if (!need(permModule(mod))) return;
    let rows = scopeRows(user, mod, items(mod));
    if (from && to) rows = rows.filter(r => !r.date || (r.date >= from && r.date <= to));
    rows = rows.map(r => ({ ...r,
      vehicles: Array.isArray(r.vehicles)
        ? r.vehicles.map(v => `${v.vehicle}:${v.bags}`).join(';') : r.vehicles }));
    res.setHeader('Content-Disposition', `attachment; filename="${mod}.csv"`);
    return send(res, 200, toCSV(EXPORTS[mod], rows), 'text/csv; charset=utf-8');
  }
  if (seg === 'import' && req.method === 'POST') {
    if (!adminOnly()) return;
    const mod = arg;
    if (!IMPORTABLE.includes(mod)) return err(res, 404, 'module not importable');
    const rows = parseCSV(body.csv || '');
    if (rows.length < 2) return err(res, 400, 'CSV needs header + rows');
    const headers = rows[0].map(h => h.trim());
    const optional = ['workers','rate','amount','unit','warehouse','title','method','note',
      'status','category','person','qty','meals','location','assignedTo','cost','parts',
      'present','wage','advance','workType','bagSizeKg','totalKg','department','createdBy',
      ...(['gate','stock'].includes(mod)
        ? ['gateNo','passId','kind','party','partyNumber','variety','vehicles','bags','maund',
           'createdBy','name','date','gatePassId','varietyId','locked'] : [])];
    const required = EXPORTS[mod].filter(h => !optional.includes(h));
    const missing = required.filter(h => !headers.includes(h));
    if (missing.length) return err(res, 400, 'missing columns: ' + missing.join(','));
    const valid = [], badRows = [];
    rows.slice(1).forEach((cells, i) => {
      const obj = {}; headers.forEach((h, j) => obj[h] = (cells[j] || '').trim());
      const v = validateItem(mod, obj);
      if (typeof v === 'string') badRows.push({ row: i + 2, reason: v });
      else valid.push(v);
    });
    if (!body.confirm) return send(res, 200, { preview: true, valid: valid.length, badRows });
    if (mod === 'gate') // imported passes get fresh sequential gate numbers + lots
      valid.forEach(v => createGatePass(user, v, { notifyOwners: false }));
    else valid.forEach(v => { if (mod === 'stock' && v.variety) {
        const def = ensureVariety(v.variety, v.category);
        v.variety = def.name; v.varietyId = def.id; }
      addItem(mod, v); });
    audit(user.username, 'import', { module: permModule(mod), added: valid.length, bad: badRows.length });
    notifyOwnersOfChange(user, permModule(mod), 'import',
      `${user.name} — ${mod} import (${valid.length})`, perChangeOf(body, url));
    return send(res, 200, { added: valid.length, badRows });
  }

  // ---- Phase 4: admin settings (notification switches + recipients) ----
  if (seg === 'admin' && arg === 'settings') {
    if (!adminOnly()) return;
    if (req.method === 'GET') { const st = getSettings();
      if (!user.isSuper && st.ai) delete st.ai.hidden;
      return send(res, 200, { settings: st,
      modules: MODULES,
      owners: visibleUsers(db.prepare("SELECT username,name FROM users WHERE role='owner' AND active=1").all()),
      users: visibleUsers(db.prepare('SELECT username,name,role FROM users WHERE active=1 ORDER BY id').all()) }); }
    if (req.method === 'PUT' || req.method === 'POST') {
      const before = getSettings();
      const next = JSON.parse(JSON.stringify(before));
      const b = body.settings || body;
      if (b.notifyOwners) {
        if (b.notifyOwners.enabled !== undefined)
          next.notifyOwners.enabled = !!b.notifyOwners.enabled;
        if (b.notifyOwners.modules)
          for (const [m, v] of Object.entries(b.notifyOwners.modules))
            if (MODULES.includes(m)) next.notifyOwners.modules[m] = !!v;
        if (b.notifyOwners.owners)
          for (const [u, v] of Object.entries(b.notifyOwners.owners))
            next.notifyOwners.owners[u] = !!v;
      }
      if (b.messageRecipients)
        for (const [sender, list] of Object.entries(b.messageRecipients))
          next.messageRecipients[sender] = Array.isArray(list)
            ? list.map(String).filter(u => getUser(u) && !isSuperName(u)) : [];
      if (b.packingStorekeeperAccess !== undefined)
        next.packingStorekeeperAccess = !!b.packingStorekeeperAccess;
      if (b.udhaarOwnerVisible !== undefined)
        next.udhaarOwnerVisible = !!b.udhaarOwnerVisible;
      if (b.leaveOwnerNotify !== undefined)
        next.leaveOwnerNotify = !!b.leaveOwnerNotify;
      if (['company','party','afterCut'].includes(b.selectedWeight))
        next.selectedWeight = b.selectedWeight;
      if (b.config) next.config = normalizeConfig(b.config);
      if (b.appUpdate) {
        const au = normalizeAppUpdate(b.appUpdate);
        if (au.versionCode > 0 && !au.apkUrl)
          return err(res, 400, 'apkUrl must be a full http(s) link');
        au.updatedAt = nowISO();
        next.appUpdate = au;
      }
      if (b.accountantVisibility)
        for (const k of ACCT_VIS_KEYS)
          if (b.accountantVisibility[k] !== undefined) {
            next.accountantVisibility[k] = !!b.accountantVisibility[k];
            next.accountantAccess[k] = b.accountantVisibility[k] ? 'edit' : 'none';
          }
      if (b.accountantAccess)
        for (const k of ACCT_VIS_KEYS)
          if (['view','edit','none'].includes(b.accountantAccess[k])) {
            next.accountantAccess[k] = b.accountantAccess[k];
            next.accountantVisibility[k] = b.accountantAccess[k] !== 'none';
          }
      saveSettings(next);
      audit(user.username, 'settings_update', { module: 'admin', before, after: next });
      return send(res, 200, { settings: next });
    }
    return err(res, 404, 'not found');
  }
  // Effective per-change toggle default for save forms.
  if (seg === 'notification-settings' && req.method === 'GET') {
    const cfg = getSettings().notifyOwners;
    return send(res, 200, { enabled: cfg.enabled, modules: cfg.modules });
  }

  // ---- in-app update: latest version set by admin ----
  if (seg === 'app-version' && req.method === 'GET') {
    const au = getSettings().appUpdate;
    const mine = Math.max(0, Math.floor(Number(url.searchParams.get('code')) || 0));
    return send(res, 200, { latest: au,
      updateAvailable: au.versionCode > mine && !!au.apkUrl });
  }

  // ---- mubarakbad: beautiful greeting for all (admin sends) ----
  if (seg === 'greeting' && req.method === 'GET') {
    const g = getSettings().greeting;
    const holidays = upcomingHolidays(14);
    const reminders = isAdmin(user) ? holidays.filter(h => h.reminder) : [];
    // Admin reminder 1-2 days before a Pakistan / Islamic holiday
    // (Shan): one notification per event per day, deduped.
    if (isAdmin(user) && reminders.length) {
      for (const h of reminders) {
        const key = 'greeting-reminder:' + h.id + ':' + h.date;
        const already = db.prepare(
          "SELECT COUNT(*) c FROM notifications WHERE title=? AND body LIKE ? AND substr(created,1,10)=?")
          .get('مبارکباد یاد دہانی', '%' + key + '%', todayStr(0)).c;
        if (!already) notifyAdmins('مبارکباد یاد دہانی',
          h.nameUr + ' — ' + h.date + (h.daysUntil === 0 ? ' (آج)' :
            h.daysUntil === 1 ? ' (کل)' : ' (2 دن بعد)') +
          '۔ مبارکباد والے آپشن سے سب کو بھیج دیں۔ [' + key + ']');
      }
    }
    return send(res, 200, {
      greeting: greetingForUser(g, user) ? g : null,
      templates: GREETING_TEMPLATES,
      elements: GREETING_ELEMENTS,
      holidays,
      reminders,
      current: isAdmin(user) ? g : undefined,
    });
  }
  if (seg === 'greeting' && req.method === 'POST' && !arg) {
    if (!adminOnly()) return;
    const days = Math.min(30, Math.max(1, Math.floor(Number(body.days) || 3)));
    const g = normalizeGreeting({ ...body,
      id: 'g' + Date.now().toString(36),
      active: true, createdAt: nowISO(), startsAt: nowISO(),
      endsAt: new Date(Date.now() + days * 864e5).toISOString(),
      // ZZ stays invisible: greeting goes out as main admin / factory.
      fromName: cleanStr(body.fromName, 80) ||
        (user.isSuper ? 'مین ایڈمن' : user.name) });
    if (!g.titleUr && !g.titleEn)
      return err(res, 400, 'greeting title required');
    if (!g.messageUr && !g.messageEn)
      return err(res, 400, 'greeting message required');
    const next = getSettings(); next.greeting = g; saveSettings(next);
    const targets = visibleUsers(
      db.prepare('SELECT * FROM users WHERE active=1 AND id<>?').all(user.id))
      .filter(r => greetingForUser(g, r));
    targets.forEach(r => notify(r.username,
      g.titleUr || g.titleEn, g.messageUr || g.messageEn));
    audit(user.username, 'greeting_send',
      { module: 'admin', title: g.titleUr, audience: g.audience,
        count: targets.length });
    return send(res, 200, { greeting: g, sent: targets.length });
  }
  if (seg === 'greeting' && arg === 'stop' && req.method === 'POST') {
    if (!adminOnly()) return;
    const next = getSettings();
    next.greeting = { ...next.greeting, active: false };
    saveSettings(next);
    audit(user.username, 'greeting_stop', { module: 'admin' });
    return send(res, 200, { ok: true, greeting: next.greeting });
  }


  // ---- staff leave application (darkhwast) ----
  // Any staff/worker applies from his own dashboard; main admin is
  // always notified. Company owners are notified (and may view the
  // list) ONLY if admin allows it in settings.leaveOwnerNotify.
  // Admin approves/rejects; approval marks leave in attendance.
  if (seg === 'leave-applications') {
    const ownerAllowed = getSettings().leaveOwnerNotify === true;
    const canSeeAll = isAdmin(user) || (user.role === 'owner' && ownerAllowed);
    if (req.method === 'GET' && !arg) {
      const all = items('leaveapplications').slice().reverse();
      return send(res, 200, {
        applications: canSeeAll ? all
          : all.filter(a => a.username === user.username),
        ownerNotify: ownerAllowed,
        pending: all.filter(a => a.status === 'pending').length,
      });
    }
    if (req.method === 'POST' && !arg) {
      const fromDate = String(body.fromDate || body.from || '').trim();
      const toDate = String(body.toDate || body.to || fromDate).trim();
      const reason = cleanStr(body.reason, 500);
      const type = ['sick','personal','emergency','other'].includes(body.type)
        ? body.type : 'personal';
      const dateRe = /^\d{4}-\d{2}-\d{2}$/;
      if (!dateRe.test(fromDate) || !dateRe.test(toDate))
        return err(res, 400, 'fromDate/toDate must be YYYY-MM-DD');
      const days = Math.round((Date.parse(toDate) - Date.parse(fromDate)) / 864e5) + 1;
      if (!(days >= 1 && days <= 90))
        return err(res, 400, 'leave dates invalid (1-90 days)');
      if (!reason) return err(res, 400, 'reason required');
      const app = addItem('leaveapplications', {
        username: user.isSuper ? 'admin' : user.username,
        name: user.isSuper ? 'مین ایڈمن' : user.name,
        role: user.role,
        staffId: user.linked_type === 'staff' ? user.linked_id : null,
        fromDate, toDate, days, type, reason,
        note: cleanStr(body.note, 500),
        status: 'pending', createdAt: nowISO(),
        decidedBy: '', decidedAt: '', decisionNote: '',
      });
      const title = 'چھٹی کی درخواست';
      const text = `${app.name} — ${fromDate} تا ${toDate} (${days} دن) — ${reason}`;
      // Main admin(s) always (not the applicant himself).
      for (const a of visibleUsers(db.prepare(
          "SELECT username FROM users WHERE role='admin' AND active=1").all()))
        if (a.username !== user.username) notify(a.username, title, text);
      // Company owners only when admin has allowed it.
      let ownersNotified = 0;
      if (ownerAllowed)
        for (const o of visibleUsers(db.prepare(
            "SELECT username FROM users WHERE role='owner' AND active=1").all()))
          if (o.username !== user.username) {
            notify(o.username, title, text); ownersNotified++;
          }
      audit(user.username, 'leave_application', { module: 'attendance',
        id: app.id, name: app.name, fromDate, toDate, days });
      return send(res, 201, { application: app, ownersNotified });
    }
    if (req.method === 'POST' && arg && sub === 'decision') {
      if (!adminOnly()) return;
      const app = itemById('leaveapplications', arg);
      if (!app) return err(res, 404, 'application not found');
      if (app.status !== 'pending')
        return err(res, 400, 'application already decided');
      const decision = body.decision === 'approved' ? 'approved'
        : body.decision === 'rejected' ? 'rejected' : '';
      if (!decision) return err(res, 400, 'decision must be approved|rejected');
      const next = { ...app, status: decision,
        decidedBy: user.isSuper ? 'مین ایڈمن' : user.name,
        decidedAt: nowISO(), decisionNote: cleanStr(body.note, 500) };
      delete next.id;
      updateItem('leaveapplications', app.id, next);
      if (decision === 'approved') {
        // Mark each approved day as leave in attendance (once).
        for (let d = Date.parse(app.fromDate);
             d <= Date.parse(app.toDate); d += 864e5) {
          const date = new Date(d).toISOString().slice(0, 10);
          const exists = items('attendance').some(a =>
            a.date === date && a.kind === 'leave' &&
            ((app.staffId && a.staffId === app.staffId) ||
             a.person === app.name));
          if (!exists) addItem('attendance', { date, person: app.name,
            staffId: app.staffId, kind: 'leave', status: 'leave',
            time: '', note: 'چھٹی درخواست منظور — ' + app.reason });
        }
      }
      if (app.username && app.username !== user.username)
        notify(app.username,
          decision === 'approved' ? 'چھٹی منظور ہو گئی' : 'چھٹی منظور نہیں ہوئی',
          `${app.fromDate} تا ${app.toDate}` +
          (next.decisionNote ? ' — ' + next.decisionNote : ''));
      audit(user.username, 'leave_' + decision, { module: 'attendance',
        id: app.id, name: app.name, fromDate: app.fromDate,
        toDate: app.toDate });
      return send(res, 200, { application: { id: app.id, ...next } });
    }
    if (req.method === 'POST' && arg && sub === 'cancel') {
      const app = itemById('leaveapplications', arg);
      if (!app) return err(res, 404, 'application not found');
      if (!isAdmin(user) && app.username !== user.username)
        return err(res, 403, 'only applicant or admin can cancel');
      if (app.status !== 'pending')
        return err(res, 400, 'only pending application can be cancelled');
      const next = { ...app, status: 'cancelled', decidedAt: nowISO() };
      delete next.id;
      updateItem('leaveapplications', app.id, next);
      audit(user.username, 'leave_cancelled', { module: 'attendance',
        id: app.id, name: app.name });
      return send(res, 200, { application: { id: app.id, ...next } });
    }
    return err(res, 404, 'not found');
  }

  // ---- messages / notifications / announcements ----
  if (seg === 'messages' && arg === 'recipients' && req.method === 'GET') {
    if (!need('messages')) return;
    return send(res, 200, { recipients: allowedRecipients(user).map(u =>
      ({ username: u.username, name: u.name, role: u.role })) });
  }
  if (seg === 'messages') {
    if (req.method === 'GET') {
      if (!need('messages')) return;
      const all = items('messages');
      // Main admin sees every message; others see sent + received.
      return send(res, 200, { messages: isAdmin(user) ? all
        : all.filter(m => m.from === user.username || m.to === user.username) });
    }
    if (req.method === 'POST') {
      if (!need('messages', 'add')) return;
      // Voice/text messages: storekeeper / owner / admin only.
      if (!['admin','owner','storekeeper'].includes(user.role))
        return err(res, 403, 'only admin, owner or storekeeper can send messages');
      const voice = body.voice || body.audio || null;
      const image = body.image || null;
      if (!String(body.text || '').trim() && !image && !voice)
        return err(res, 400, 'message empty');
      if (image && String(image).length >= 8e6) return err(res, 400, 'image too large');
      if (voice && String(voice).length >= 16e6) return err(res, 400, 'voice note too large');
      // Recipient: chosen person (admin, accounts, ...) — must be on the
      // admin-controlled allowed list for this sender. Default: main admin.
      let to = String(body.to || '').trim();
      if (!to || to === 'admin') {
        const admins = allowedRecipients(user).filter(u => u.role === 'admin');
        to = admins.length ? admins[0].username : 'admin';
      }
      const recipient = getUser(to);
      if (!recipient || !recipient.active || isSuperName(to))
        return err(res, 400, 'recipient not found');
      if (recipient.id === user.id) return err(res, 400, 'cannot message yourself');
      if (!allowedRecipients(user).some(u => u.username === to))
        return err(res, 403, 'recipient not allowed by admin');
      const kind = body.approval === true ? 'approval' : voice ? 'voice' : image ? 'image' : 'text';
      const m = addItem('messages', { from: user.username, fromName: user.name,
        to, toName: recipient.name, toRole: recipient.role, kind,
        text: String(body.text || ''), image, voice,
        approvalStatus: kind === 'approval' ? 'pending' : null,
        durationSec: num(body.durationSec) || null,
        date: todayStr(0), createdAt: nowISO() });
      notify(to, kind === 'voice' ? 'وائس نوٹ' : 'نیا پیغام',
        user.name + (kind === 'voice' ? ' نے وائس نوٹ بھیجا' : ' نے پیغام بھیجا'));
      audit(user.username, 'message_send', { module: 'messages', id: m.id,
        to, kind, before: null,
        after: sanitizeAudit({ to, kind, text: m.text, image, voice }) });
      return send(res, 201, { message: m });
    }
  }
  if (seg === 'messages' && arg && sub === 'decide' && req.method === 'POST') {
    if (!adminOnly()) return;
    const m = items('messages').find(x => String(x.id) === String(arg));
    if (!m || m.kind !== 'approval') return err(res, 404, 'approval not found');
    const status = body.decision === 'approved' ? 'approved' : 'rejected';
    const updated = updateItem('messages', m.id,
      { ...m, approvalStatus: status, decidedBy: user.name, decidedAt: nowISO() });
    notify(m.from, 'منظوری کا جواب',
      (status === 'approved' ? 'منظور ہو گیا: ' : 'منظور نہیں ہوا: ') + (m.text || ''));
    audit(user.username, 'message_approval_decide',
      { module: 'messages', id: m.id, status });
    return send(res, 200, { message: updated });
  }
  if (seg === 'announcements' && req.method === 'POST') {
    if (!adminOnly()) return;
    const title = String(body.title || 'اپ ڈیٹ'), text = String(body.text || '');
    if (!text.trim()) return err(res, 400, 'text required');
    const aud = String(body.audience || 'owners');
    const targets = visibleUsers(db.prepare('SELECT * FROM users WHERE active=1 AND id<>?').all(user.id))
      .filter(r => aud === 'all' ? true
        : aud.startsWith('role:') ? r.role === aud.slice(5) : r.role === 'owner');
    targets.forEach(r => notify(r.username, title, text));
    audit(user.username, 'announcement', { module: 'messages', audience: aud, count: targets.length, title, text });
    return send(res, 200, { sent: targets.length });
  }
  if (seg === 'notifications') {
    if (req.method === 'GET') {
      const rows = db.prepare('SELECT * FROM notifications WHERE username=? ORDER BY id DESC LIMIT 200')
        .all(user.username);
      return send(res, 200, { notifications: rows.map(r => ({ id: r.id, title: r.title,
        body: r.body, read: !!r.is_read, created: r.created })),
        unread: rows.filter(r => !r.is_read).length });
    }
    if (req.method === 'POST' && arg === 'read-all') {
      db.prepare('UPDATE notifications SET is_read=1 WHERE username=?').run(user.username);
      return send(res, 200, { ok: true });
    }
  }
  if (seg === 'audit' && req.method === 'GET') {
    if (!adminOnly()) return;
    const q = Object.fromEntries(url.searchParams);
    let rows = db.prepare('SELECT * FROM audit ORDER BY id DESC').all()
      .filter(r => !isSuperName(r.actor)).map(r => {
      let detail = {};
      try { detail = JSON.parse(r.detail); } catch { detail = { raw: r.detail }; }
      const module = detail.module ||
        (MODULES.find(m => r.action.startsWith(m + '_')) || '');
      return maskSuper({ id: r.id, actor: r.actor, action: r.action, module,
        detail: r.detail, detailParsed: detail, created: r.created });
    });
    if (q.user) rows = rows.filter(r => r.actor === q.user);
    if (q.module) rows = rows.filter(r => r.module === q.module);
    if (q.action) rows = rows.filter(r => r.action === q.action);
    if (q.from) rows = rows.filter(r => r.created.slice(0, 10) >= q.from);
    if (q.to) rows = rows.filter(r => r.created.slice(0, 10) <= q.to);
    if (arg === 'export.csv') {
      res.setHeader('Content-Disposition', 'attachment; filename="audit.csv"');
      return send(res, 200, toCSV(['id','created','actor','action','module','detail'],
        rows.map(r => ({ ...r, detail: JSON.stringify(r.detail) }))),
        'text/csv; charset=utf-8');
    }
    const limit = Math.min(Number(q.limit) || 300, 2000);
    return send(res, 200, { audit: rows.slice(0, limit), total: rows.length });
  }

  // ---- requests (contractor approvals) ----
  if (seg === 'requests') {
    if (req.method === 'GET') {
      if (!isAdmin(user) && user.role !== 'contractor' && !can(user, 'work', 'approve'))
        return err(res, 403, 'no permission');
      return send(res, 200, { requests: scopeRows(user, 'requests', items('requests')) });
    }
    if (req.method === 'POST' && !arg) {
      if (user.role !== 'contractor' && !isAdmin(user)) return err(res, 403, 'contractors only');
      const v = validateItem('requests', { ...body,
        contractor: user.role === 'contractor' ? user.name : body.contractor,
        contractorId: user.role === 'contractor' ? user.linked_id : body.contractorId });
      if (typeof v === 'string') return err(res, 400, v);
      const r = addItem('requests', { ...v, requestedBy: user.username });
      notifyAdmins('نئی درخواست', user.name + ' نے کام کی درخواست بھیجی');
      return send(res, 201, { request: r });
    }
    if (req.method === 'POST' && (sub === 'approve' || sub === 'reject')) {
      if (!need('work', 'approve')) return;
      const row = db.prepare("SELECT * FROM items WHERE module='requests' AND id=?").get(Number(arg));
      if (!row) return err(res, 404, 'request not found');
      const d = JSON.parse(row.data);
      if (d.status !== 'pending') return err(res, 400, 'already decided');
      d.status = sub === 'approve' ? 'approved' : 'rejected';
      db.prepare('UPDATE items SET data=?,updated=? WHERE id=?').run(JSON.stringify(d), nowISO(), row.id);
      if (sub === 'approve') {
        const { status, requestedBy, ...workData } = d;
        addItem('work', workData);
      }
      if (d.requestedBy)
        notify(d.requestedBy, sub === 'approve' ? 'درخواست منظور' : 'درخواست مسترد', d.type + ' ' + d.qty);
      audit(user.username, 'request_' + sub, { module: 'work', id: row.id,
        before: { status: 'pending' }, after: { status: d.status } });
      if (sub === 'approve')
        notifyOwnersOfChange(user, 'work', 'create',
          `${d.contractor} — ${d.type} ${d.qty} بوری`, perChangeOf(body, url));
      return send(res, 200, { ok: true, status: d.status });
    }
    return err(res, 404, 'not found');
  }

  // ---- contractor rates ----
  if (seg === 'contractors' && arg && sub === 'rates' && req.method === 'PUT') {
    if (!need('contractors', 'edit')) return;
    const c = itemById('contractors', arg);
    if (!c) return err(res, 404, 'contractor not found');
    const { id, ...data } = c;
    data.rates = { ...(data.rates || {}), ...cleanRates(body.rates || body) };
    const updated = updateItem('contractors', id, data);
    audit(user.username, 'contractor_rates', { module: 'contractors', id,
      before: { rates: c.rates }, after: { rates: data.rates } });
    notifyOwnersOfChange(user, 'contractors', 'update',
      `${c.name} — ریٹ تبدیل`, perChangeOf(body, url));
    return send(res, 200, { item: updated });
  }

  // ---- single work entry with shares (main -> subs/labour) ----
  if (seg === 'work' && req.method === 'POST' && !arg &&
      (body.assignments || body.mainContractorId)) {
    if (!need('work', 'add')) return;
    const main = body.mainContractorId ? itemById('contractors', body.mainContractorId)
      : items('contractors').find(c => c.name === body.contractor);
    if (!main) return err(res, 400, 'main contractor not found');
    const type = body.type;
    const mainRate = body.rate !== undefined && body.rate !== ''
      ? num(body.rate) : num((main.rates || {})[type]);
    const v = validateItem('work', { ...body, contractor: main.name,
      contractorId: main.id, rate: mainRate,
      amount: body.amount === undefined || body.amount === '' ? undefined : body.amount });
    if (typeof v === 'string') return err(res, 400, v);
    const assignments = Array.isArray(body.assignments) ? body.assignments : [];
    // shares overlap by design (sub's bags are part of main's, labour worked
    // on the same bags) — each share is priced independently, none may
    // exceed the total bags of the entry.
    if (assignments.some(a => num(a.qty) > v.qty))
      return err(res, 400, 'a share cannot exceed total bags');
    // resolve + price every share BEFORE writing anything
    const priced = [];
    for (const a of assignments) {
      const personType = a.personType === 'labour' ? 'labour' : 'contractor';
      const def = a.personId
        ? itemById(personType === 'labour' ? 'labourers' : 'contractors', a.personId)
        : items(personType === 'labour' ? 'labourers' : 'contractors')
            .find(x => x.name === a.person);
      if (!def) return err(res, 400, 'assigned person not found: ' + (a.person || a.personId));
      const rate = a.rate !== undefined && a.rate !== '' ? num(a.rate)
        : personType === 'contractor' ? num((def.rates || {})[type]) : num(def.rate);
      const qty = num(a.qty);
      if (!(qty >= 0) || !(rate >= 0)) return err(res, 400, 'share qty/rate must be >= 0');
      priced.push({ personType, personId: def.id, person: def.name,
        username: def.username || '', qty, rate, amount: qty * rate });
    }
    const entry = addItem('work', v);
    const shares = priced.map(p => addItem('workshares', {
      workId: entry.id, date: v.date, type, contractor: main.name,
      contractorId: main.id, bagSizeKg: v.bagSizeKg,
      totalKg: v.bagSizeKg ? p.qty * v.bagSizeKg : null, ...p }));
    if (main.username && main.username !== user.username)
      notify(main.username, 'نیا کام اندراج', `${type} ${v.qty} بوری — ${v.amount}`);
    for (const s of shares)
      if (s.username && s.username !== user.username)
        notify(s.username, 'آپ کا کام اندراج', `${type} ${s.qty} بوری — ${s.amount}`);
    audit(user.username, 'work_create', { module: 'work', id: entry.id,
      shares: shares.length, before: null, after: sanitizeAudit(entry) });
    notifyOwnersOfChange(user, 'work', 'create',
      `${main.name} — ${type} ${v.qty} بوری`, perChangeOf(body, url));
    return send(res, 201, { item: entry, shares });
  }
  if (seg === 'work' && req.method === 'GET' && !arg) {
    if (!need('work')) return;
    if (user.role === 'contractor' || user.role === 'labour') {
      const mine = scopeRows(user, 'work', items('work'));
      const shares = ownShares(user).map(s => ({ id: s.id, workId: s.workId,
        date: s.date, type: s.type, contractor: s.person, qty: s.qty,
        rate: s.rate, amount: s.amount, bagSizeKg: s.bagSizeKg ?? null,
        totalKg: s.totalKg ?? null, isShare: true, mainContractor: s.contractor }));
      return send(res, 200, { work: [...mine, ...shares] });
    }
    return send(res, 200, { work: items('work'), shares: items('workshares') });
  }

  // ---- app config (dashboard boxes + lists; admin/ZZ edits) ----
  if (seg === 'app-config') {
    if (req.method === 'GET')
      return send(res, 200, { config: appConfig(),
        builtinBoxes: BUILTIN_BOXES, icons: BOX_ICONS, modules: MODULES });
    if (req.method === 'PUT' || req.method === 'POST') {
      if (!adminOnly()) return;
      const before = appConfig();
      const next = { ...getSettings(),
        config: normalizeConfig(body.config || body) };
      saveSettings(next);
      audit(user.username, 'app_config_update',
        { module: 'dashboard', before, after: next.config });
      return send(res, 200, { config: next.config });
    }
    return err(res, 404, 'not found');
  }

  // ---- per-user / per-role dashboards (admin designs each person's) ----
  if (seg === 'my-dashboard' && req.method === 'GET') {
    const month = url.searchParams.get('month') || todayStr(0).slice(0, 7);
    if (!/^\d{4}-\d{2}$/.test(month)) return err(res, 400, 'month must be YYYY-MM');
    return send(res, 200, myDashboard(user, month));
  }
  if (seg === 'dashboards') {
    if (!adminOnly()) return;
    if (req.method === 'GET') {
      const roles = db.prepare('SELECT * FROM roles ORDER BY id').all()
        .map(r => ({ key: r.key, nameUr: r.name_ur, nameEn: r.name_en,
          custom: !!r.custom }));
      return send(res, 200, { layouts: getSettings().dashboards,
        builtinBoxes: BUILTIN_BOXES,
        customBoxes: appConfig().dashboard.custom,
        selfKeys: SELF_KEYS, roleDefaults: ROLE_DASH_BOXES,
        selfDefaults: Object.fromEntries(roles.map(r =>
          [r.key, selfDefaults(r.key)])),
        roles,
        users: visibleUsers(db.prepare(
          'SELECT * FROM users ORDER BY id').all()).map(pubUser) });
    }
    if (req.method === 'PUT' || req.method === 'POST') {
      const settings = getSettings();
      const next = { ...settings,
        dashboards: JSON.parse(JSON.stringify(settings.dashboards)) };
      if (body.dashboards && typeof body.dashboards === 'object') {
        next.dashboards = normalizeDashboards(body.dashboards,
          settings.config);
      } else {
        const scope = body.scope === 'role' ? 'roles'
          : body.scope === 'user' ? 'users' : null;
        const key = cleanStr(body.key, 64);
        if (!scope || !key || isSuperName(key))
          return err(res, 400, 'scope must be role|user with a key');
        if (scope === 'users' && !getUser(key))
          return err(res, 404, 'user not found');
        if (scope === 'roles' && !PRESET_ROLES[key] &&
            !db.prepare('SELECT key FROM roles WHERE key=?').get(key))
          return err(res, 404, 'role not found');
        if (body.layout === null) delete next.dashboards[scope][key];
        else {
          const layout = normalizeLayout(body.layout,
            [...BUILTIN_BOXES,
             ...settings.config.dashboard.custom.map(x => x.id)]);
          if (!layout) return err(res, 400, 'layout required');
          next.dashboards[scope][key] = layout;
        }
      }
      saveSettings(next);
      audit(user.username, 'dashboards_update',
        { module: 'dashboard', scope: body.scope || 'all',
          key: body.key || '' });
      return send(res, 200, { layouts: next.dashboards });
    }
    return err(res, 404, 'not found');
  }

  // ---- accountant statements / trial balance / ledger / quick entry ----
  if (seg === 'accountant' && ['statement','trial-balance','ledger-search','entry'].includes(arg)) {
    if (!need('accounts', arg === 'entry' ? 'add' : 'view')) return;
    if (arg !== 'entry' && !acctVis(user).statements)
      return err(res, 403, 'statement hidden by admin');
    const to = url.searchParams.get('to') || body.to || todayStr(0);
    const from = url.searchParams.get('from') || body.from || to.slice(0, 8) + '01';
    if (!DATE_RE.test(from) || !DATE_RE.test(to))
      return err(res, 400, 'date must be YYYY-MM-DD');
    if (arg === 'statement' && req.method === 'GET') {
      const type = url.searchParams.get('type') || 'party';
      if (!['party','bank','cash','account'].includes(type))
        return err(res, 400, 'type must be party|bank|cash|account');
      const st = statementFor(type, url.searchParams.get('name') || '', from, to);
      if (!acctVis(user).bankNumbers) for (const l of st.lines) {
        l.bankAccountNumber = '';
        l.description = String(l.description || '')
          .replace(/بینک اکاؤنٹ نمبر \S+/g, 'بینک'); }
      if (url.searchParams.get('format') === 'xlsx') {
        res.setHeader('Content-Disposition', 'attachment; filename="statement.xlsx"');
        return send(res, 200, makeXlsx([{ name: 'اسٹیٹمنٹ',
          title: 'اکاؤنٹ اسٹیٹمنٹ — ' + st.name, subtitle: `${from} → ${to}`,
          headers: ['date','description','reference','debit','credit','balance'].map(headerOf),
          rows: [{ date: from, description: 'ابتدائی بیلنس', reference: '',
            debit: '', credit: '', balance: st.openingBalance }, ...st.lines],
          totals: { debit: st.totalDebit, credit: st.totalCredit,
            balance: st.closingBalance } }],
          url.searchParams.get('lang') === 'en' ? 'en' : 'ur'),
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
      }
      return send(res, 200, st);
    }
    if (arg === 'trial-balance' && req.method === 'GET')
      return send(res, 200, trialBalance(from, to));
    if (arg === 'ledger-search' && req.method === 'GET') {
      const q = String(url.searchParams.get('q') || '').trim().toLowerCase();
      const hit = (...vals) => !q || vals.some(v =>
        String(v || '').toLowerCase().includes(q));
      const entries = items('accounts')
        .filter(r => r.date >= from && r.date <= to &&
          hit(r.person, r.account, r.category, r.note))
        .sort((a, b) => String(b.date).localeCompare(String(a.date)) || b.id - a.id);
      const bills = items('bills').filter(r => r.date >= from && r.date <= to &&
        hit(r.contractor, r.title));
      const payments = items('payments').filter(r => r.date >= from &&
        r.date <= to && hit(r.contractor, r.note, r.method));
      return send(res, 200, { q, from, to, entries, bills, payments,
        totals: { entriesIn: round3(entries.filter(r => r.type === 'in')
            .reduce((a, r) => a + (+r.amount || 0), 0)),
          entriesOut: round3(entries.filter(r => r.type === 'out')
            .reduce((a, r) => a + (+r.amount || 0), 0)),
          bills: round3(bills.reduce((a, r) => a + (+r.amount || 0), 0)),
          payments: round3(payments.reduce((a, r) => a + (+r.amount || 0), 0)) } });
    }
    if (arg === 'entry' && req.method === 'POST') {
      if (!acctCanEdit(user, 'cash'))
        return err(res, 403, 'cash view-only for accountant');
      const kind = body.kind;
      if (!['receipt','payment','journal'].includes(kind))
        return err(res, 400, 'kind must be receipt|payment|journal');
      const date = body.date || todayStr(0);
      const amount = num(body.amount);
      if (!DATE_RE.test(date) || !(amount > 0))
        return err(res, 400, 'date/amount required');
      const made = [];
      const mk = (account, type, category) => {
        const v = validateItem('accounts', { date, account, type,
          category: category || body.category || kind, amount,
          person: body.person || '', note: body.note || '' });
        if (typeof v === 'string') throw new Error(v);
        made.push(addItem('accounts', v));
      };
      try {
        if (kind === 'journal') {
          if (!body.debitAccount || !body.creditAccount)
            return err(res, 400, 'debitAccount/creditAccount required');
          mk(body.creditAccount, 'out', body.category || 'جرنل');
          mk(body.debitAccount, 'in', body.category || 'جرنل');
        } else mk(body.account || 'نقد', kind === 'receipt' ? 'in' : 'out');
      } catch (e) { return err(res, 400, e.message); }
      audit(user.username, 'accountant_entry', { module: 'accounts', kind, amount });
      return send(res, 201, { ok: true, kind, entries: made });
    }
    return err(res, 404, 'not found');
  }
  // ---- accountant gate OK + rate, pending/nikasi lists (fix28) ----
  if (seg === 'accountant' && arg === 'gates' && req.method === 'GET') {
    if (!need('accounts')) return;
    if (!acctVis(user).nikasi) return err(res, 403, 'nikasi hidden by admin');
    const status = url.searchParams.get('status') || 'all';
    const direction = url.searchParams.get('direction') || '';
    let rows = items('gate').filter(g => g.party || g.variety || g.goods);
    if (status === 'pending') rows = rows.filter(g => g.accountantStatus === 'pending');
    if (status === 'ok') rows = rows.filter(g => g.accountantStatus !== 'pending');
    if (['in','out'].includes(direction)) rows = rows.filter(g => g.direction === direction);
    rows.sort((a,b)=>String(b.date).localeCompare(String(a.date))||b.id-a.id);
    return send(res, 200, { status, direction,
      gates: rows.slice(0,100).map(gateAccountDetail),
      nikasi: gateListSummary('out', null), arrival: gateListSummary('in', null),
      pendingCount: items('gate').filter(g=>g.accountantStatus==='pending').length });
  }
  if (seg === 'accountant' && arg === 'gate-ok' && req.method === 'POST') {
    if (!need('accounts','add')) return;
    if (!acctCanEdit(user, 'nikasi'))
      return err(res, 403, 'nikasi view-only for accountant');
    const pass = body.gatePassId ? itemById('gate', body.gatePassId)
      : items('gate').find(g => g.gateNo === Number(body.gateNo));
    if (!pass) return err(res, 404, 'gate not found');
    let ratePerMaund = num(body.ratePerMaund ?? body.rate ?? pass.ratePerMaund);
    let ratePerKg = num(body.ratePerKg ?? pass.ratePerKg);
    if (!(ratePerMaund >= 0) || !(ratePerKg >= 0))
      return err(res, 400, 'rate must be >= 0');
    if (!ratePerMaund && ratePerKg) ratePerMaund = round3(ratePerKg * 40);
    if (!ratePerKg && ratePerMaund) ratePerKg = round3(ratePerMaund / 40);
    const weightKg = pass.forwardWeightKg ?? pass.netWeightKg ?? pass.totalKg ?? 0;
    const amount = body.amount === undefined || body.amount === '' || body.amount === null
      ? round3(weightKg / 40 * ratePerMaund) : num(body.amount);
    if (!(amount >= 0)) return err(res, 400, 'amount must be >= 0');
    const { id, ...data } = pass;
    Object.assign(data, { ratePerMaund, ratePerKg, amount,
      accountantStatus: body.ok === false ? 'pending' : 'ok',
      accountantOkBy: body.ok === false ? '' : user.username,
      accountantOkAt: body.ok === false ? '' : nowISO() });
    const updated = updateItem('gate', id, data);
    audit(user.username, 'gate_accountant_ok', { module:'accounts', id,
      gateNo: pass.gateNo, ratePerMaund, amount });
    return send(res, 200, { ok: true, gate: gateAccountDetail(updated) });
  }
  // ---- accountant gate search + gate payment (fix27) ----
  if (seg === 'accountant' && arg === 'gate') {
    if (req.method === 'GET') {
      if (!need('accounts')) return;
      const q = String(url.searchParams.get('q') || '').trim().toLowerCase();
      const qc = q.replace(/[\s\-]+/g,'');
      let rows = items('gate').filter(g => g.party || +g.amount > 0);
      if (q) rows = rows.filter(g =>
        [g.gateNo, g.passId, g.party, g.variety, g.goods, g.vehicle,
         g.kantaParchiNo].some(v => v!==null && v!==undefined &&
          (String(v).toLowerCase().includes(q) ||
           (qc && String(v).toLowerCase().replace(/[\s\-]+/g,'').includes(qc)))));
      rows.sort((a,b)=>String(b.date).localeCompare(String(a.date))||b.id-a.id);
      const ledgerAll = gatePartyLedger(null);
      const details = rows.slice(0,50).map(g => {
        const d = gateAccountDetail(g);
        const pl = ledgerAll[g.party] || {debit:0,credit:0};
        d.partyDebit = pl.debit; d.partyCredit = pl.credit;
        d.partyBalance = round3(pl.debit - pl.credit);
        d.partyBalanceLabel = d.partyBalance < 0 ? 'پارٹی کو دینے ہیں'
          : d.partyBalance > 0 ? 'پارٹی سے لینے ہیں' : 'حساب برابر';
        return d; });
      const defs = items('accountdefs');
      return send(res, 200, { q, gates: details,
        accounts: defs.map(d=>({name:d.name,kind:d.kind,bankName:d.bankName||'',accountTitle:d.accountTitle||'',accountNumber:d.accountNumber||''})) });
    }
    if (req.method === 'POST') { // gate payment/receipt cash or bank
      if (!need('accounts','add')) return;
      if (!acctCanEdit(user, 'partyLedger'))
        return err(res, 403, 'party ledger view-only for accountant');
      const pass = body.gatePassId ? itemById('gate', body.gatePassId)
        : items('gate').find(g => g.gateNo === Number(body.gateNo) &&
            (!body.date || g.date === body.gateDate || true));
      if (!pass) return err(res, 404, 'gate not found');
      const amount = num(body.amount), date = body.date || todayStr(0);
      if (!(amount > 0) || !DATE_RE.test(date))
        return err(res, 400, 'amount/date required');
      const account = String(body.account || 'نقد').trim();
      const entry = addItem('accounts', { date, account,
        type: pass.direction==='in' ? 'out' : 'in',
        category: pass.direction==='in' ? 'خرید ادائیگی' : 'فروخت وصولی',
        amount, person: pass.party, note: String(body.note || ('گیٹ نمبر '+pass.gateNo)),
        gatePassId: pass.id, gateNo: pass.gateNo, gatePayment: true });
      audit(user.username, 'gate_payment', { module:'accounts', id:entry.id,
        gateNo: pass.gateNo, amount, account });
      return send(res, 201, { ok:true, entry, gate: gateAccountDetail(pass) });
    }
    return err(res, 404, 'not found');
  }
  // ---- accountant section (اکاؤنٹنٹ): cash book, bank, party ledger,
  // payments/receipts, expenses, sales/purchase, daily closing ----
  if (seg === 'accountant' && arg === 'summary' && req.method === 'GET') {
    if (!need('accounts')) return;
    const to = url.searchParams.get('to') || todayStr(0);
    const from = url.searchParams.get('from') || to.slice(0, 8) + '01';
    if (!DATE_RE.test(from) || !DATE_RE.test(to))
      return err(res, 400, 'date must be YYYY-MM-DD');
    const defs = Object.fromEntries(items('accountdefs')
      .map(d => [d.name, d.kind]));
    const isBank = name => defs[name] === 'bank' ||
      /بینک|bank/i.test(String(name || ''));
    const rows = items('accounts').slice()
      .sort((a, b) => String(a.date).localeCompare(String(b.date)) || a.id - b.id);
    const inRange = r => r.date >= from && r.date <= to;
    const sum = (list, f) => round3(list.reduce((a, r) => a + f(r), 0));
    const cashAll = rows.filter(r => !isBank(r.account));
    const bankAll = rows.filter(r => isBank(r.account));
    const bal = list => round3(sum(list, r =>
      r.type === 'in' ? +r.amount || 0 : -(+r.amount || 0)));
    const range = rows.filter(inRange);
    const byCat = type => {
      const m = {};
      for (const r of range.filter(x => x.type === type)) {
        const k = r.category || 'دیگر';
        m[k] = round3((m[k] || 0) + (+r.amount || 0));
      }
      return Object.entries(m).map(([category, amount]) =>
        ({ category, amount })).sort((a, b) => b.amount - a.amount);
    };
    // Party ledger: diya (out) = debit, liya (in) = credit.
    const ledger = {};
    const partyRow = name => ledger[name] = ledger[name] ||
      { party: name, debit: 0, credit: 0, balance: 0,
        bills: 0, payments: 0, entries: 0 };
    for (const r of range) if (r.person && !r.gatePayment) {
      const p = partyRow(r.person); p.entries++;
      if (r.type === 'out') p.debit = round3(p.debit + (+r.amount || 0));
      else p.credit = round3(p.credit + (+r.amount || 0));
    }
    for (const b of items('bills').filter(inRange)) if (b.contractor) {
      const p = partyRow(b.contractor);
      p.bills = round3(p.bills + (+b.amount || 0));
      if (b.status !== 'paid') p.debit = round3(p.debit + (+b.amount || 0));
    }
    for (const b of items('payments').filter(inRange)) if (b.contractor) {
      const p = partyRow(b.contractor);
      p.payments = round3(p.payments + (+b.amount || 0));
      p.credit = round3(p.credit + (+b.amount || 0));
    }
    for (const [name,g] of Object.entries(gatePartyLedger(inRange))) {
      const p = partyRow(name);
      p.debit = round3(p.debit + g.debit); p.credit = round3(p.credit + g.credit);
      p.gateAmount = g.gateAmount; p.gatePaid = g.gatePaid; }
    for (const p of Object.values(ledger))
      p.balance = round3(p.debit - p.credit);
    // Daily cash closing with running balance (all-time up to each day).
    const closing = [];
    let running = 0;
    const byDate = {};
    for (const r of cashAll) {
      byDate[r.date] = byDate[r.date] || { date: r.date, cashIn: 0, cashOut: 0 };
      if (r.type === 'in') byDate[r.date].cashIn += +r.amount || 0;
      else byDate[r.date].cashOut += +r.amount || 0;
    }
    for (const d of Object.values(byDate)
        .sort((a, b) => a.date.localeCompare(b.date))) {
      running = round3(running + d.cashIn - d.cashOut);
      if (d.date >= from && d.date <= to)
        closing.push({ date: d.date, cashIn: round3(d.cashIn),
          cashOut: round3(d.cashOut),
          net: round3(d.cashIn - d.cashOut), closingBalance: running });
    }
    const khataTotals = {};
    for (const g of items('khatagates').filter(inRange)) {
      const t = khataType(g.type);
      khataTotals[t] = khataTotals[t] || { type: t,
        label: khataLabelOf(t), gates: 0, total: 0 };
      khataTotals[t].gates++;
      khataTotals[t].total = round3(khataTotals[t].total + (+g.total || 0));
    }
    const sales = sum(range.filter(r => r.type === 'in' &&
      /فروخت|sale/i.test(r.category || '')), r => +r.amount || 0);
    const purchase = sum(range.filter(r => r.type === 'out' &&
      /خرید|purchase/i.test(r.category || '')), r => +r.amount || 0);
    const vis = acctVis(user);
    const km = khataMoneySummary(inRange);
    if (!vis.kitchen) km.kitchen = { given:0, spent:0, balance:0, hidden:true };
    if (!vis.misc) km.misc = { total:0, paid:0, baqaya:0, hidden:true };
    km.list = km.list.filter(x =>
      (vis.kitchen || x.type !== 'kitchen') && (vis.misc || x.type !== 'misc'));
    return send(res, 200, { from, to, visibility: vis, access: acctAccess(user),
      contractorDetail: vis.contractor ? contractorAccountDetail(inRange) : [],
      salaryDetail: vis.salary ? salaryAccountDetail(inRange) : [],
      cash: vis.cash ? { balance: bal(cashAll),
        in: sum(range.filter(r => !isBank(r.account) && r.type === 'in'),
          r => +r.amount || 0),
        out: sum(range.filter(r => !isBank(r.account) && r.type === 'out'),
          r => +r.amount || 0) } : { balance:0, in:0, out:0, hidden:true },
      bank: { balance: bal(bankAll),
        in: sum(range.filter(r => isBank(r.account) && r.type === 'in'),
          r => +r.amount || 0),
        out: sum(range.filter(r => isBank(r.account) && r.type === 'out'),
          r => +r.amount || 0) },
      receipts: sum(range.filter(r => r.type === 'in'), r => +r.amount || 0),
      paymentsOut: sum(range.filter(r => r.type === 'out'),
        r => +r.amount || 0),
      sales, purchase,
      incomeByCategory: byCat('in'), expensesByCategory: byCat('out'),
      partyLedger: vis.partyLedger ? Object.values(ledger)
        .sort((a, b) => Math.abs(b.balance) - Math.abs(a.balance)) : [],
      dailyClosing: vis.cash ? closing : [],
      khataTotals: Object.values(khataTotals),
      stockFlow: stockFlow(to),
      bankAccounts: items('accountdefs').filter(d2 => d2.kind === 'bank')
        .map(d2 => ({ name: d2.name, bankName: d2.bankName || '',
          accountTitle: d2.accountTitle || '',
          accountNumber: vis.bankNumbers ? (d2.accountNumber || '') : '',
          balance: bal(rows.filter(r => r.account === d2.name)) })),
      accountCategories: appConfig().lists.accountCategories,
      customFields: appConfig().lists.customFields,
      nikasiTypes: appConfig().lists.nikasiTypes,
      // Jinse paise lene hain (balance>0) / jin ko dene hain (<0)
      receivables: !vis.partyLedger ? [] : Object.values(ledger).filter(x => x.balance > 0)
        .sort((a,b)=>b.balance-a.balance),
      payables: !vis.partyLedger ? [] : Object.values(ledger).filter(x => x.balance < 0)
        .sort((a,b)=>a.balance-b.balance),
      receivablesTotal: !vis.partyLedger ? 0 : round3(Object.values(ledger)
        .filter(x=>x.balance>0).reduce((a,x)=>a+x.balance,0)),
      payablesTotal: !vis.partyLedger ? 0 : round3(Object.values(ledger)
        .filter(x=>x.balance<0).reduce((a,x)=>a-x.balance,0)),
      khataMoney: km,
      repair: repairSummary(), udhaar: udhaarSummary(), qabliWapsi: qabliWapsiSummary(),
      gatePending: !vis.nikasi ? [] : items('gate').filter(g => g.accountantStatus === 'pending')
        .sort((a,b)=>b.id-a.id).slice(0, 100).map(gateAccountDetail),
      gateNikasi: vis.nikasi ? gateListSummary('out', inRange)
        : { direction:'out', count:0, pending:0, bags:0, totalKg:0, maund:0, amount:0, received:0, baqaya:0, gates:[], hidden:true },
      gateArrival: vis.nikasi ? gateListSummary('in', inRange)
        : { direction:'in', count:0, pending:0, bags:0, totalKg:0, maund:0, amount:0, received:0, baqaya:0, gates:[], hidden:true },
      entries: range.slice(-200).reverse().map(r => vis.bankNumbers ? r
        : { ...r, bankAccountNumber: '' }) });
  }
  // ---- owner dashboard + forward-weight selection ----
  // fix58 Accounts: single option, all stock + records; edit only
  // with admin approval, every accounts edit attributed visibly.
  if (seg === 'accounts-overview' && req.method === 'GET') {
    if (!isAdmin(user) && user.role !== 'storekeeper' && !can(user, 'accounts')) return err(res, 403, 'no permission: accounts:view');
    const mods = ['gate','stock','khatagates','kitchen','labour','packing','lab','repair','udhaar'];
    const counts = {};
    for (const m of mods) counts[m] = items(m).length;
    const recent = items('gate').slice(-20).reverse();
    // fix61: accounts sees ALL stock + records (not only counts);
    // recent edits by accounts person are visibly attributed.
    const attributed = [];
    for (const m of mods)
      for (const r of items(m))
        if (['accountant','accounts'].includes(r.editedByRole) || r.accountsEdited)
          attributed.push({ module: m, id: r.id,
            editedBy: r.editedBy || '', editedByName: r.editedByName || '',
            editedAt: r.editedAt || '',
            label: 'اکاؤنٹس والے نے تبدیلی کی ہے' });
    return send(res, 200, { counts, dashboard: dashboardOwner(todayStr(0), user),
      // Shan: accounts stock detail — paddy/rice/B1/B2 arrived,
      // used, remaining, where lying (hodi/shed/godam/chhatta).
      stockDetail: { paddy: stockBoard().byVariety,
        paddyLocations: locationBalances(),
        paddyLots: stockBoard().lots,
        riceGrades: riceGradeStock(),
        percentage: percentageSummary() },
      stockFlow: stockFlow(todayStr(0)),
      records: { gate: recent, stock: items('stock').slice(-50).reverse(),
        khataGates: items('khatagates').slice(-50).reverse(),
        lab: items('lab').slice(-50).reverse() },
      attributedEdits: attributed.slice(-50).reverse(),
      recentGates: recent, accountsCanEdit: getSettings().accountsCanEdit,
      noteUr: 'اکاؤنٹس والا سارا ریکارڈ دیکھ سکتا ہے؛ تبدیلی صرف ایڈمن کی منظوری سے، اور لکھا آئے گا کہ اکاؤنٹس والے نے تبدیلی کی ہے۔' });
  }
  if (seg === 'accounts-edit-approval' && req.method === 'POST') {
    if (!adminOnly()) return;
    const next = { ...getSettings(), accountsCanEdit: body.approved === true };
    saveSettings(next);
    audit(user.username, 'accounts_edit_approval', { module: 'accounts', approved: next.accountsCanEdit });
    return send(res, 200, { accountsCanEdit: next.accountsCanEdit });
  }
  if (seg === 'dashboard-owner' && req.method === 'GET') {
    if (!need('dashboard')) return;
    const date = url.searchParams.get('date') || todayStr(0);
    if (!DATE_RE.test(date)) return err(res, 400, 'date must be YYYY-MM-DD');
    checkLowStockNotify();
    return send(res, 200, dashboardOwner(date, user));
  }
  if (seg === 'daily-summary' && req.method === 'GET') {
    if (!need('reports') && !need('dashboard')) return;
    const date = url.searchParams.get('date') || todayStr(0);
    if (!DATE_RE.test(date)) return err(res, 400, 'date must be YYYY-MM-DD');
    return send(res, 200, dailyReportSummary(date));
  }
  if (seg === 'daily-summary' && arg === 'send' && req.method === 'POST') {
    if (!adminOnly()) return;
    const date = DATE_RE.test(body.date || '') ? body.date : todayStr(0);
    const sumry = dailyReportSummary(date);
    notifyAdmins('روزانہ رپورٹ ' + date, sumry.textUr);
    for (const o of visibleUsers(db.prepare(
        "SELECT username FROM users WHERE role='owner' AND active=1").all()))
      notify(o.username, 'روزانہ رپورٹ ' + date, sumry.textUr);
    audit(user.username, 'daily_summary_send', { module: 'reports', date });
    return send(res, 200, { ok: true, ...sumry });
  }
  if (seg === 'dashboard-weight' && req.method === 'POST') {
    if (!isAdmin(user) && user.role !== 'storekeeper')
      return err(res, 403, 'only admin or storekeeper can select weight');
    const sel = { company:'company', companyKg:'company', party:'party',
      partyKg:'party', afterCut:'afterCut', afterCutKg:'afterCut' }[body.selectedWeight];
    if (!sel) return err(res, 400, 'selectedWeight must be company|party|afterCut');
    const next = { ...getSettings(), selectedWeight: sel };
    saveSettings(next);
    audit(user.username, 'dashboard_weight', { module: 'dashboard', selectedWeight: sel });
    return send(res, 200, { selectedWeight: sel,
      weights: dashboardOwner(todayStr(0)).weights });
  }
  // ---- khata summary / OK bill / item search ----
  if (seg === 'khata' && arg && sub === 'summary' && req.method === 'GET') {
    const type = khataType(arg);
    if (!khataKnown(type)) return err(res, 404, 'khata type not found');
    if (!need(khataPermOf({ type }))) return;
    return send(res, 200, khataSummary(user, type,
      url.searchParams.get('contractorId')));
  }
  if (seg === 'khata' && arg && sub === 'ok' && req.method === 'POST') {
    if (!adminOnly()) return;
    const type = khataType(arg);
    if (!khataKnown(type)) return err(res, 404, 'khata type not found');
    if (khataGoodsOnly(type)) return err(res, 400,
      'goods-only khata, no contractor khata-ok bill');
    const contractorId = body.contractorId ? Number(body.contractorId) : null;
    const summary = khataSummary(user, type, contractorId);
    const ref = summary.perContractor[0] || {};
    const contractor = String(body.contractor || ref.contractor || '').trim();
    const mobile = String(body.mobile || ref.mobile || '').trim();
    const gates = items('khatagates').filter(g => khataType(g.type) === type &&
      (!contractorId || g.contractorId === contractorId));
    const billText = [`کھاتہ: ${khataLabelOf(type)}`, contractor ? `نام: ${contractor}` : '',
      ...gates.map(g => `گیٹ ${g.gateNo} — ${g.date} — ${g.total}`),
      `اب تک کام: ${summary.total}`, `ایڈوانس/ڈیمانڈ لیا: ${summary.advance || 0}`,
      `ادا: ${summary.paid}`,
      summary.baqaya ? `بقایا: ${summary.baqaya}` : '',
      summary.extra ? `ایکسٹرا: ${summary.extra}` : '']
      .filter(Boolean).join('\n');
    const target = visibleUsers(db.prepare('SELECT * FROM users WHERE active=1').all())
      .find(u => (contractorId && u.linked_id === contractorId) ||
        (contractor && u.name === contractor));
    const to = target ? target.username
      : (items('contractors').find(c => c.id === contractorId) || {}).username || '';
    const message = addItem('messages', { from: user.username,
      fromName: user.name, to, toName: contractor, kind: 'text',
      text: billText, image: null, voice: null, durationSec: null,
      date: todayStr(0), createdAt: nowISO(), khataType: type, contractorId });
    let notified = false;
    if (target) { notify(target.username, 'کھاتہ بل', billText); notified = true; }
    const digits = mobile.replace(/[^0-9]/g, '');
    const whatsappUrl = 'https://wa.me/' + digits +
      '?text=' + encodeURIComponent(billText);
    audit(user.username, 'khata_ok', { module: khataPermOf({ type }), type,
      contractorId, total: summary.total, baqaya: summary.baqaya });
    return send(res, 200, { ok: true, type, summary, billText, message,
      notified, whatsappUrl });
  }
  // fix60: bill (one gate) OK -> then print / share / WhatsApp options
  if (seg === 'khata' && arg && sub === 'gate-ok' && req.method === 'POST') {
    if (!adminOnly()) return;
    const type = khataType(arg);
    if (!khataKnown(type)) return err(res, 404, 'khata type not found');
    if (khataGoodsOnly(type)) return err(res, 400, 'goods-only khata');
    const gate = items('khatagates').find(g => g.id === Number(body.gateId) &&
      khataType(g.type) === type);
    if (!gate) return err(res, 404, 'bill gate not found');
    const { id: _gid, ...gateData } = gate;
    const saved = updateItem('khatagates', gate.id, { ...gateData,
      billOk: true, billOkAt: nowISO(), billOkBy: user.username });
    const summary = khataSummary(user, type, gate.contractorId);
    const period = (gate.dateFrom && gate.dateTo && gate.dateFrom !== gate.dateTo)
      ? `${gate.dateFrom} تا ${gate.dateTo}` : gate.date;
    const billText = [`Al Ittefaq Rice Mill — ${khataLabelOf(type)}`,
      `بل گیٹ: ${gate.gateNo} — ${period}`,
      gate.contractor ? `نام: ${gate.contractor}` : '',
      ...(gate.items || []).map(i => `• ${i.name} — ${i.qty} x ${i.rate} = ${i.amount}`),
      ...(gate.dateRows || []).map(r => `• ${r.date} — ${r.workers} مزدور x ${r.rate} = ${r.amount}`),
      `بل کل: ${gate.total}`, `اب تک کام: ${summary.total}`,
      `ایڈوانس/ڈیمانڈ لیا: ${summary.advance || 0}`, `ادا: ${summary.paid}`,
      summary.baqaya ? `بقایا: ${summary.baqaya}` : '',
      summary.extra ? `ایکسٹرا: ${summary.extra}` : '', 'بل اوکے ✓']
      .filter(Boolean).join('\n');
    const digits = String(gate.mobile || '').replace(/[^0-9]/g, '');
    audit(user.username, 'khata_bill_ok', { module: khataPermOf({ type }),
      type, gateId: gate.id, gateNo: gate.gateNo, total: gate.total });
    return send(res, 200, { ok: true, gate: saved, summary, billText,
      whatsappUrl: 'https://wa.me/' + digits + '?text=' +
        encodeURIComponent(billText) });
  }
  if (seg === 'item-search' && req.method === 'GET') {
    if (!canAnyKhata(user)) return err(res, 403, 'no permission: misc:view');
    const q = String(url.searchParams.get('q') || '').trim().toLowerCase();
    const qc = q.replace(/[\s\-]+/g, '');
    const results = [];
    if (q) for (const g of scopeRows(user, 'khatagates', searchItems('khatagates')))
      for (const it of (g.items || []))
        if ([it.name, it.vehicle, it.parchiNo, it.party, it.brand,
              it.bardanaType].some(v => v &&
              (String(v).toLowerCase().includes(q) ||
              (qc && String(v).toLowerCase().replace(/[\s\-]+/g, '')
                .includes(qc)))))
          results.push({ id: g.id, type: g.type,
            khata: khataLabelOf(khataType(g.type)),
            gateNo: g.gateNo ?? null,
            date: g.date, createdAt: addedAt(g) || null,
            contractor: khataGoodsOnly(khataType(g.type)) ? '' : (g.contractor || ''),
            contractorId: khataGoodsOnly(khataType(g.type)) ? null
              : (g.contractorId ?? null), item: it.name,
            qty: it.qty, unit: it.unit || '', rate: it.rate, amount: it.amount,
            _sort: { createdAt: addedAt(g), date: g.date || '', id: g.id } });
    // Last added first, then older (same tarteeb as global search).
    results.sort((a, b) => latestFirst(a._sort, b._sort));
    for (const r of results) delete r._sort;
    return send(res, 200, { q, results,
      totals: { count: results.length,
        qty: round3(results.reduce((a, r) => a + (+r.qty || 0), 0)),
        amount: round3(results.reduce((a, r) => a + (+r.amount || 0), 0)) } });
  }
  if (seg === 'staff' && arg && sub === 'detail' && req.method === 'GET') {
    const staffRow = itemById('staff', arg);
    if (!staffRow) return err(res, 404, 'staff not found');
    const ownStaff = staffRow.name === user.name ||
      (user.linked_type === 'staff' && user.linked_id &&
        staffRow.id === user.linked_id);
    // A worker may open his OWN record even without attendance tick;
    // another person's record needs the attendance permission, and
    // worker/staff/labour/bori never see someone else's record.
    if (!ownStaff) {
      if (['worker','staff','labour','bori'].includes(user.role))
        return err(res, 403, 'only own record');
      if (!need('attendance')) return;
    }
    const month = url.searchParams.get('month') || todayStr(0).slice(0, 7);
    if (!/^\d{4}-\d{2}$/.test(month)) return err(res, 400, 'month must be YYYY-MM');
    return send(res, 200, staffDetail(user, staffRow, month));
  }


  // ---- kanta (weighbridge): first/second weight, parchi, gate+stock ----

  if (seg === 'kanta' && arg === 'parties') {
    // Party codes: admin assigns code -> party name; entering the code
    // at the kanta auto-fills party + whole history (GET .../history).
    const partyHistory = code => {
      const rows = items('kanta').filter(r =>
        String(r.partyCode || '').toLowerCase() ===
          String(code).toLowerCase())
        .sort((a, b) => String(b.createdAt || '').localeCompare(
          String(a.createdAt || '')) || b.id - a.id);
      const sum = f => round3(rows.reduce((a, r) => a + (+f(r) || 0), 0));
      return { code, entries: rows, totals: { count: rows.length,
        bags: sum(r => r.bags), netWeightKg: sum(r => r.netWeightKg),
        maund: sum(r => r.maund),
        pending: rows.filter(r => r.status === 'pending').length } };
    };
    if (req.method === 'GET' && sub && parts[4] === 'history') {
      if (!can(user, 'kanta') && !can(user, 'gate'))
        return err(res, 403, 'no permission: kanta:view');
      const party = items('kantaparties').find(x =>
        x.code.toLowerCase() === String(sub).toLowerCase());
      return send(res, 200, { party: party || null,
        ...partyHistory(sub) });
    }
    if (req.method === 'GET' && !sub) {
      if (!can(user, 'kanta') && !can(user, 'gate') && !can(user, 'stock'))
        return err(res, 403, 'no permission: kanta:view');
      return send(res, 200, { parties: items('kantaparties')
        .sort((a, b) => String(a.code).localeCompare(String(b.code))) });
    }
    if (!adminOnly()) return;
    const cleanParty = b => {
      const code = String(b.code || '').trim().slice(0, 40);
      const name = String(b.name || b.party || '').trim().slice(0, 160);
      if (!code) return 'code required';
      if (!name) return 'party name required';
      return { code, name, phone: String(b.phone || '').trim().slice(0, 40),
        note: String(b.note || '').trim().slice(0, 300),
        active: b.active !== false };
    };
    if (req.method === 'POST' && !sub) {
      const v = cleanParty(body);
      if (typeof v === 'string') return err(res, 400, v);
      if (items('kantaparties').some(x =>
          x.code.toLowerCase() === v.code.toLowerCase()))
        return err(res, 400, 'party code already exists');
      const created = addItem('kantaparties', v);
      audit(user.username, 'kanta_party_create',
        { module: 'kanta', id: created.id, code: v.code, name: v.name });
      return send(res, 201, { item: created });
    }
    const row = itemById('kantaparties', Number(sub));
    if (!row) return err(res, 404, 'party code not found');
    if (req.method === 'PUT') {
      const v = cleanParty({ ...row, ...body });
      if (typeof v === 'string') return err(res, 400, v);
      if (items('kantaparties').some(x => x.id !== row.id &&
          x.code.toLowerCase() === v.code.toLowerCase()))
        return err(res, 400, 'party code already exists');
      const updated = updateItem('kantaparties', row.id, v);
      audit(user.username, 'kanta_party_update',
        { module: 'kanta', id: row.id, code: v.code });
      return send(res, 200, { item: updated });
    }
    if (req.method === 'DELETE') {
      db.prepare('DELETE FROM items WHERE id=?').run(row.id);
      audit(user.username, 'kanta_party_delete',
        { module: 'kanta', id: row.id, code: row.code });
      return send(res, 200, { ok: true });
    }
    return err(res, 404, 'not found');
  }
  if (seg === 'kanta' && arg === 'codes') {
    // Product codes (دھان کوڈ / چاول کوڈ / دیگر): admin creates
    // code + name + variety; kanta operator reads them at the scale.
    if (req.method === 'GET') {
      if (!can(user, 'kanta') && !can(user, 'gate') && !can(user, 'stock'))
        return err(res, 403, 'no permission: kanta:view');
      return send(res, 200, { codes: items('kantacodes')
        .sort((a, b) => String(a.code).localeCompare(String(b.code))) });
    }
    if (!adminOnly()) return;
    const cleanCode = b => {
      const code = String(b.code || '').trim().slice(0, 40);
      const name = String(b.name || '').trim().slice(0, 120);
      if (!code) return 'code required';
      if (!name) return 'name required';
      const category = ['paddy','rice','other'].includes(b.category)
        ? b.category : 'other';
      return { code, name, variety: String(b.variety || '').trim(),
        category, active: b.active !== false };
    };
    if (req.method === 'POST' && !sub) {
      const v = cleanCode(body);
      if (typeof v === 'string') return err(res, 400, v);
      if (items('kantacodes').some(c =>
          c.code.toLowerCase() === v.code.toLowerCase()))
        return err(res, 400, 'code already exists');
      const created = addItem('kantacodes', v);
      audit(user.username, 'kanta_code_create',
        { module: 'kanta', id: created.id, code: v.code, name: v.name });
      return send(res, 201, { item: created });
    }
    const row = itemById('kantacodes', Number(sub));
    if (!row) return err(res, 404, 'code not found');
    if (req.method === 'PUT') {
      const v = cleanCode({ ...row, ...body });
      if (typeof v === 'string') return err(res, 400, v);
      if (items('kantacodes').some(c => c.id !== row.id &&
          c.code.toLowerCase() === v.code.toLowerCase()))
        return err(res, 400, 'code already exists');
      const updated = updateItem('kantacodes', row.id, v);
      audit(user.username, 'kanta_code_update',
        { module: 'kanta', id: row.id, code: v.code });
      return send(res, 200, { item: updated });
    }
    if (req.method === 'DELETE') {
      db.prepare('DELETE FROM items WHERE id=?').run(row.id);
      audit(user.username, 'kanta_code_delete',
        { module: 'kanta', id: row.id, code: row.code });
      return send(res, 200, { ok: true });
    }
    return err(res, 404, 'not found');
  }
  if (seg === 'kanta') {
    const canView = can(user, 'kanta') || can(user, 'gate');
    const canAdd = can(user, 'kanta', 'add') || can(user, 'gate', 'add');
    const nextParchi = () => {
      const row = db.prepare("SELECT v FROM meta WHERE k='kanta_seq'").get();
      const counter = row ? Number(row.v) || 0 : 0;
      const maxExisting = items('kanta')
        .reduce((m, r) => Math.max(m, +r.parchiNo || 0), 0);
      return Math.max(counter, maxExisting) + 1;
    };
    const claimParchi = () => {
      const n = nextParchi();
      db.prepare("INSERT INTO meta(k,v) VALUES('kanta_seq',?) ON CONFLICT(k) DO UPDATE SET v=excluded.v")
        .run(String(n));
      return n;
    };
    // Completed kanta -> gate pass (auto gate number) + stock lot when
    // variety arrival; rice/paddy nikasi deducts via gate-out movement.
    const completeKanta = row => {
      if (row.gatePassId || row.netWeightKg === null) return row;
      const v = validateItem('gate', {
        date: row.date, direction: row.direction, goods: row.product,
        party: row.party, partyNumber: row.partyNumber,
        variety: row.variety, category: row.category,
        vehicles: [{ vehicle: row.vehicle, bags: row.bags,
          bagSizeKg: row.bagSizeKg, kg: row.netWeightKg }],
        bags: row.bags, bagSizeKg: row.bagSizeKg,
        totalKg: row.netWeightKg,
        kantaParchiNo: String(row.parchiNo), kantaWeight: row.netWeightKg,
        companyWeightKg: row.netWeightKg,
        location: row.location, chhataNumber: row.chhataNumber,
        note: row.note });
      if (typeof v === 'string') return v;
      const { item } = createGatePass(user, v,
        { notifyOwners: perChangeOf(body, url) });
      const { id, ...data } = row;
      Object.assign(data, { gateNo: item.gateNo, gatePassId: item.id,
        passId: item.passId, status: 'complete' });
      return updateItem('kanta', id, data);
    };
    if (req.method === 'GET' && arg === 'next') {
      if (!canView && !canAdd)
        return err(res, 403, 'no permission: kanta:view');
      return send(res, 200, { nextParchiNo: nextParchi() });
    }
    if (req.method === 'GET' && !arg) {
      if (!canView) return err(res, 403, 'no permission: kanta:view');
      const q = String(url.searchParams.get('q') || '').trim().toLowerCase();
      const qc = q.replace(/[\s\-]+/g, '');
      const date = url.searchParams.get('date');
      const status = url.searchParams.get('status');
      let rows = items('kanta');
      if (['gatekeeper','guard'].includes(user.role) && !isAdmin(user))
        rows = rows.filter(r => r.createdBy === user.username);
      if (date) rows = rows.filter(r => r.date === date);
      if (status) rows = rows.filter(r => r.status === status);
      if (q) rows = rows.filter(r =>
        [r.parchiNo, r.gateNo, r.vehicle, r.party, r.product, r.productCode,
         r.variety, r.partyCode, r.operator, r.passId, r.note].some(v => v !== null && v !== undefined &&
          (String(v).toLowerCase().includes(q) ||
           (qc && String(v).toLowerCase().replace(/[\s\-]+/g, '')
             .includes(qc)))));
      rows.sort((a, b) => String(b.createdAt || '').localeCompare(
        String(a.createdAt || '')) || b.id - a.id);
      return send(res, 200, { kanta: rows, nextParchiNo: nextParchi() });
    }
    if (req.method === 'POST' && !arg) {
      if (!canAdd) return err(res, 403, 'no permission: kanta:add');
      // Offline queue idempotency: same clientId never creates twice.
      if (body.clientId) {
        const dup = items('kanta').find(r => r.clientId === body.clientId);
        if (dup) return send(res, 200, { item: dup, duplicate: true });
      }
      const v = validateItem('kanta', body);
      if (typeof v === 'string') return err(res, 400, v);
      if (!v.operator || isSuperName(v.operator))
        v.operator = user.isSuper ? '' : user.name;
      let row = addItem('kanta', { ...v, parchiNo: claimParchi(),
        gateNo: null, gatePassId: null, passId: null,
        status: v.secondWeightKg === null ? 'pending' : 'complete',
        createdBy: user.username, createdByName: user.name,
        createdAt: nowISO() });
      if (row.status === 'complete') {
        const done = completeKanta(row);
        if (typeof done === 'string') return err(res, 400, done);
        row = done;
      }
      audit(user.username, 'kanta_create', { module: 'kanta', id: row.id,
        parchiNo: row.parchiNo, gateNo: row.gateNo, vehicle: row.vehicle,
        party: row.party, netWeightKg: row.netWeightKg, status: row.status });
      return send(res, 201, { item: maskSuper(row) });
    }
    if (req.method === 'PUT' && arg) {
      if (!canAdd && !can(user, 'kanta', 'edit') && !isAdmin(user))
        return err(res, 403, 'no permission: kanta:edit');
      const row = itemById('kanta', Number(arg));
      if (!row) return err(res, 404, 'kanta entry not found');
      if (row.gatePassId) return err(res, 400,
        'kanta entry already completed and locked with gate pass');
      const v = validateItem('kanta', { ...row, ...body,
        clientId: row.clientId,
        operator: body.operator || row.operator ||
          (user.isSuper ? '' : user.name) });
      if (typeof v === 'string') return err(res, 400, v);
      const { id, ...data } = row;
      Object.assign(data, v, {
        status: v.secondWeightKg === null ? 'pending' : 'complete' });
      let updated = updateItem('kanta', id, data);
      if (updated.status === 'complete') {
        const done = completeKanta(updated);
        if (typeof done === 'string') return err(res, 400, done);
        updated = done;
      }
      audit(user.username, 'kanta_update', { module: 'kanta', id,
        parchiNo: updated.parchiNo, gateNo: updated.gateNo,
        netWeightKg: updated.netWeightKg, status: updated.status });
      return send(res, 200, { item: maskSuper(updated) });
    }
    return err(res, 404, 'not found');
  }

  // ---- factory cameras REMOVED (Shan evening fix61) ----
  if (seg === 'cameras') { return err(res, 404, 'cameras khata removed');
    // eslint-disable-next-line no-unreachable
    if (false) {
    if (req.method === 'GET' && !arg) {
      if (!need('cameras')) return;
      return send(res, 200, { cameras: items('cameras')
        .filter(c => isAdmin(user) || c.enabled !== false)
        .map(publicCamera) });
    }
    if (!adminOnly()) return;
    if (req.method === 'POST' && !arg) {
      const v = validateCamera(body);
      if (typeof v === 'string') return err(res, 400, v);
      const created = addItem('cameras', v);
      audit(user.username, 'cameras_create',
        { module: 'cameras', id: created.id, name: v.name });
      return send(res, 201, { camera: publicCamera(created) });
    }
    const row = itemById('cameras', arg);
    if (!row) return err(res, 404, 'camera not found');
    if (req.method === 'PUT') {
      const v = validateCamera(body, row);
      if (typeof v === 'string') return err(res, 400, v);
      const updated = updateItem('cameras', row.id, v);
      audit(user.username, 'cameras_update',
        { module: 'cameras', id: row.id, name: v.name });
      return send(res, 200, { camera: publicCamera(updated) });
    }
    if (req.method === 'DELETE') {
      db.prepare('DELETE FROM items WHERE module=? AND id=?')
        .run('cameras', row.id);
      audit(user.username, 'cameras_delete',
        { module: 'cameras', id: row.id, name: row.name });
      return send(res, 200, { ok: true });
    }
    return err(res, 404, 'not found');
    }
  }

  if (seg === 'lab' && arg === 'lots' && req.method === 'GET') {
    if (!need('lab')) return;
    const out = labLots();
    const q = String(url.searchParams.get('q') || '').toLowerCase();
    const kind = url.searchParams.get('kind');
    if (q) out.lots = out.lots.filter(l => JSON.stringify(l).toLowerCase().includes(q));
    if (kind) out.lots = out.lots.filter(l => l.sampleKind === kind);
    return send(res, 200, out);
  }
  if (seg === 'qabli-wapsi' && arg === 'summary' && req.method === 'GET') {
    if (!can(user,'repair','view') && !can(user,'udhaar','view')) return err(res,403,'no permission: qabliWapsi:view');
    return send(res, 200, qabliWapsiSummary());
  }
  if (seg === 'percentage' && req.method === 'GET') {
    if (!can(user,'packing','view') && !can(user,'stock','view')) return err(res,403,'no permission');
    return send(res, 200, percentageSummary());
  }
  if (seg === 'packing-stock' && req.method === 'GET') {
    if (!can(user,'packing','view') && !can(user,'stock','view')) return err(res,403,'no permission');
    return send(res, 200, packingStockSummary());
  }
  if (seg === 'lab-report' && req.method === 'GET') {
    if (!can(user,'lab','view') && !can(user,'gate','view')) return err(res,403,'no permission');
    return send(res, 200, labReportSummary());
  }
  if (seg === 'repair' && arg === 'summary' && req.method === 'GET') {
    if (!need('repair')) return;
    return send(res, 200, repairSummary());
  }
  if (seg === 'udhaar' && arg === 'summary' && req.method === 'GET') {
    if (!need('udhaar')) return;
    if (!udhaarVisibleTo(user))
      return err(res, 403, 'udhaar hidden by admin');
    return send(res, 200, udhaarSummary());
  }

  // ---- Office: Excel-like sheets + Word-like docs (accountant) ----
  // Permission: accounts tick + admin's excel visibility/access setting.
  if (seg === 'officedocs' && arg === 'import' && req.method === 'POST') {
    if (!need('accounts', 'add')) return;
    if (!acctVis(user).excel || !acctCanEdit(user, 'excel'))
      return err(res, 403, 'excel hidden/view-only by admin');
    const filename = String(body.filename || 'file').slice(0, 160);
    let doc;
    try {
      const buf = Buffer.from(String(body.fileBase64 || ''), 'base64');
      if (!buf.length) return err(res, 400, 'file required');
      if (/\.docx$/i.test(filename))
        doc = cleanOfficeDoc({ kind: 'doc',
          title: filename.replace(/\.docx$/i, ''),
          paragraphs: parseDocx(buf) });
      else
        doc = cleanOfficeDoc({ kind: 'sheet',
          title: filename.replace(/\.xlsx$/i, ''),
          sheets: parseXlsxAll(buf) });
    } catch (e) { return err(res, 400, 'office file read failed: ' + e.message); }
    if (typeof doc === 'string') return err(res, 400, doc);
    doc.createdBy = user.username; doc.updatedBy = user.username;
    const created = addItem('officedocs', doc);
    audit(user.username, 'officedocs_import',
      { module: 'accounts', id: created.id, title: doc.title, kind: doc.kind });
    return send(res, 201, { item: created });
  }
  if (seg === 'officedocs' && arg && sub &&
      ['export.xlsx', 'export.docx'].includes(sub) && req.method === 'GET') {
    if (!need('accounts')) return;
    if (!acctVis(user).excel)
      return err(res, 403, 'excel hidden by admin');
    const row = itemById('officedocs', arg);
    if (!row) return err(res, 404, 'not found');
    const safe = String(row.title || 'office').replace(/[^\w\- ]+/g, '')
      .trim().slice(0, 60) || 'office';
    if (sub === 'export.xlsx') {
      if (row.kind !== 'sheet') return err(res, 400, 'not a sheet');
      res.setHeader('Content-Disposition',
        `attachment; filename="${safe}.xlsx"`);
      return send(res, 200, makeOfficeXlsx(row),
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    }
    if (row.kind !== 'doc') return err(res, 400, 'not a document');
    res.setHeader('Content-Disposition',
      `attachment; filename="${safe}.docx"`);
    return send(res, 200, makeDocx(row),
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document');
  }
  // ---- generic modules ----
  const CRUD = ['stock','work','contractors','bills','payments','attendance','gate',
    'accounts','accountdefs','store','storeitems','labour','labourers','kitchen',
    'kitchenitems','maintenance','bori','boriworkers','contacts','gallery','galleryfolders',
    'khatagates','khatapayments','staff','staffsalary','packing','lab','repair','udhaar','officedocs','trainer','stocklocations'];
  if (CRUD.includes(seg)) {
    const isKhata = ['khatagates','khatapayments'].includes(seg);
    let mod = isKhata ? khataPermOf(body) : permModule(seg);
    // Packing write: admin, or storekeeper only when admin granted it in
    // settings (packingStorekeeperAccess, default off). Staff/salary
    // write: admin only (guard only marks attendance, owner only views).
    const writeGate = action => {
      // fix58: accounts person creates no bills/ledgers/khatas;
      // edits only when admin approved (accountsCanEdit).
      if (['accountant','accounts'].includes(user.role) && !isAdmin(user)) {
        // fix61: no bills/ledgers/new khatas created by accounts person
        if (action === 'add' &&
            ['bills','payments','accounts','accountdefs','khatagates',
             'khatapayments'].includes(seg))
          { err(res, 403, 'accounts person cannot create bills/ledgers/khatas'); return false; }
        if (['edit','delete'].includes(action) &&
            !getSettings().accountsCanEdit)
          { err(res, 403, 'accounts edit needs admin approval'); return false; }
      }
      if (seg === 'packing' && !isAdmin(user) &&
          !(user.role === 'storekeeper' &&
            getSettings().packingStorekeeperAccess && can(user, 'packing', action))) {
        err(res, 403, 'packing write needs admin grant'); return false; }
      if (['staff','staffsalary'].includes(seg) && !isAdmin(user)) {
        err(res, 403, 'admin only'); return false; }
      if (seg === 'officedocs' &&
          (!acctVis(user).excel || !acctCanEdit(user, 'excel'))) {
        err(res, 403, 'excel hidden/view-only by admin'); return false; }
      return true;
    };
    if (req.method === 'GET' && !arg) {
      if (isKhata) {
        const typeQ = url.searchParams.get('type');
        if (typeQ) { if (!khataKnown(khataType(typeQ))) return err(res, 404, 'khata type not found'); if (!need(khataPermOf({ type: typeQ }))) return; }
        else if (!canAnyKhata(user)) return err(res, 403, 'no permission: misc:view');
      } else if (!need(mod)) return;
      if (seg === 'udhaar' && !udhaarVisibleTo(user))
        return err(res, 403, 'udhaar hidden by admin');
      if (seg === 'officedocs' && !acctVis(user).excel)
        return err(res, 403, 'excel hidden by admin');
      let rows = scopeRows(user, seg, items(seg));
      if (isKhata && url.searchParams.get('type'))
        rows = rows.filter(r => khataType(r.type) === khataType(url.searchParams.get('type')));
      if (isKhata && url.searchParams.get('contractorId'))
        rows = rows.filter(r => r.contractorId === Number(url.searchParams.get('contractorId')));
      return send(res, 200, { [seg]: rows.map(r => stripRow(user, seg, r)) });
    }
    if (req.method === 'POST' && !arg) {
      if (isKhata && !khataKnown(khataType(body.type)))
        return err(res, 400, 'unknown khata type');
      if (!writeGate('add')) return;
      if (!need(mod, 'add')) return;
      // resolve linked names/rates for labour & bori entries
      if (seg === 'labour') {
        const d = body.labourerId ? itemById('labourers', body.labourerId)
          : items('labourers').find(x => x.name === body.labourer);
        if (d) { body.labourer = d.name; body.labourerId = d.id;
          body.contractor = body.contractor || d.contractor;
          if (body.rate === undefined) body.rate = d.rate; }
      }
      if (seg === 'bori') {
        const d = body.workerId ? itemById('boriworkers', body.workerId)
          : items('boriworkers').find(x => x.name === body.worker);
        if (d) { body.worker = d.name; body.workerId = d.id;
          if (body.rate === undefined) body.rate = d.rate; }
      }
      if (seg === 'attendance' && body.staffId && !body.person) {
        const st = itemById('staff', body.staffId);
        if (st) body.person = st.name;
      }
      if (isKhata && !khataGoodsOnly(khataType(body.type)) && body.contractorId &&
          (!body.contractor || !body.mobile)) {
        const c = itemById('contractors', body.contractorId);
        if (c) { body.contractor = body.contractor || c.name;
          body.mobile = body.mobile || c.phone || ''; }
      }
      if (seg === 'staffsalary' && body.staffId && !body.staff) {
        const st = itemById('staff', body.staffId);
        if (st) body.staff = st.name;
      }
      const v = validateItem(seg, body);
      if (typeof v === 'string') return err(res, 400, v);
      if (seg === 'khatagates') {
        if (!v.gateNo) v.gateNo = claimKhataGateNo(v.type, v.khataKey);
        v.createdBy = user.username; v.createdAt = nowISO();
      }
      if (seg === 'gate' && v.kantaParchiNo &&
          items('gate').some(g => String(g.kantaParchiNo || '').trim() ===
            v.kantaParchiNo))
        return err(res, 400, 'kanta parchi already used on another gate');
      if (seg === 'gate') { // automatic gate number + locked pass + stock lot
        const { item, stockLot } = createGatePass(user, v,
          { notifyOwners: perChangeOf(body, url) });
        return send(res, 201, { item, stockLot, gateNo: item.gateNo });
      }
      if (seg === 'gallery') {
        if (!itemById('galleryfolders', v.folderId))
          return err(res, 400, 'gallery folder not found');
        v.createdBy = user.username; v.createdAt = nowISO();
      }
      if (seg === 'galleryfolders' || seg === 'contacts') { v.createdBy = user.username; v.createdAt = nowISO(); }
      if (seg === 'officedocs') { v.createdBy = user.username; v.updatedBy = user.username; }
      if (seg === 'stock' && v.variety) {
        const def = ensureVariety(v.variety, v.category);
        v.variety = def.name; v.varietyId = def.id; v.name = def.name;
        if (!v.date) v.date = todayStr(0);
        if (v.gatePassId) v.locked = true;
      }
      if (seg === 'contractors' && v.level === 'sub') {
        const parent = v.parentId ? itemById('contractors', v.parentId) : null;
        if (!parent || parent.level !== 'main')
          return err(res, 400, 'sub-contractor needs a main contractor parent');
      }
      if (seg === 'store' && v.kind === 'issue') {
        const bal = storeSummary().perItem.find(i => i.name === v.item);
        if (bal && v.qty > bal.balance) return err(res, 400, 'issue qty exceeds store balance ' + bal.balance);
      }
      if (seg === 'work' && v.variety && v.deductStock &&
          ['processing','loading'].includes(v.type) && v.qty > 0) {
        const rem = remainingBags(v.variety);
        if (v.qty > rem)
          return err(res, 400, `bags exceed remaining stock ${rem} for ${v.variety}`);
      }
      if (seg === 'udhaar' && !udhaarVisibleTo(user))
        return err(res, 403, 'udhaar hidden by admin');
      if (['repair','udhaar'].includes(seg)) {
        const rows = items(seg);
        if (!v.gateNo)
          v.gateNo = rows.reduce((a,r) => Math.max(a, +r.gateNo || 0), 0) + 1;
        else if (rows.some(r => +r.gateNo === v.gateNo))
          return err(res, 400, 'gate number already exists');
        if (v.status === 'returned') v.returnGateNo = v.gateNo;
      }
      const created = addItem(seg, v);
      if (seg === 'work') syncWorkStockMove(user, created);
      if (seg === 'packing') syncPackingLabour(user, created);
      if (seg === 'repair') syncRepairReturn(user, created);
      if (seg === 'khatagates') syncKhataBharaiStock(user, created);
      if (!isAdmin(user) && seg === 'attendance')
        notifyAdmins('حاضری اندراج', user.name);
      if (seg === 'lab' && v.sampleKind === 'rice') {
        // fix61: rice sample notification to owner / admin-chosen people
        const targets = new Set(getSettings().labNotifyUsernames || []);
        for (const u of visibleUsers(db.prepare(
            "SELECT * FROM users WHERE role='owner' AND active=1").all()))
          targets.add(u.username);
        for (const name of targets)
          if (name !== user.username)
            notify(name, 'چاول نمونہ لیا گیا',
              `${v.variety || ''} ${v.sampleTime || ''} — ${v.sampler || v.labPerson || ''}`.trim());
      }
      if (seg === 'stock') {
        // one stock entry reaches everyone permitted to see stock;
        // owners go through the admin-controlled notification switches
        for (const u of visibleUsers(db.prepare('SELECT * FROM users WHERE active=1').all()))
          if (!user.isSuper && u.id !== user.id && u.role !== 'owner' && can(u, 'stock'))
            notify(u.username, 'اسٹاک اپ ڈیٹ', `${v.name} — ${v.qty} ${v.unit}`);
      }
      audit(user.username, seg + '_create', { module: mod, id: created.id,
        before: null, after: sanitizeAudit(v) });
      notifyOwnersOfChange(user, mod, 'create',
        `${user.name} — ${mod} نیا اندراج` +
        (v.name ? `: ${v.name}` : v.title ? `: ${v.title}` : ''),
        perChangeOf(body, url));
      return send(res, 201, { item: created });
    }
    const row = db.prepare('SELECT * FROM items WHERE module=? AND id=?').get(seg, Number(arg));
    if (row) row.data = JSON.stringify(maskSuper(JSON.parse(row.data)));
    if (!row) { // permission errors win over not-found (no existence leak)
      if (req.method === 'PUT' && !can(user, mod, 'edit') && !can(user, 'gate', 'edit'))
        return err(res, 403, `no permission: ${mod}:edit`);
      if (req.method === 'DELETE' && !can(user, mod, 'delete') && !can(user, 'gate', 'delete'))
        return err(res, 403, `no permission: ${mod}:delete`);
      return err(res, 404, 'not found');
    }
    const old = JSON.parse(row.data);
    if (isKhata) mod = khataPermOf(old);
    if (req.method === 'GET') { // detail (gate pass / stock lot / any module)
      if (!need(mod)) return;
      const visible = scopeRows(user, seg, items(seg)).some(r => r.id === row.id);
      if (!visible) return err(res, 403, 'no permission');
      const item = stripRow(user, seg, { id: row.id, ...old });
      if (seg === 'gate' && old.stockLotId)
        item.stockLot = itemById('stock', old.stockLotId);
      if (seg === 'stock' && old.gatePassId)
        item.gatePass = itemById('gate', old.gatePassId);
      return send(res, 200, { item });
    }
    // Locked gate passes / stock lots: creator cannot edit or delete after
    // saving. Only main admin or an explicitly granted gate:edit /
    // gate:delete tick may — even if the creator holds stock:edit.
    const locked = (seg === 'gate' || seg === 'stock') && !!old.locked;
    if (req.method === 'PUT') {
      if (!writeGate('edit')) return;
      if (seg === 'khatagates' && !isAdmin(user) &&
          ((body.date && body.date !== old.date) ||
           (body.gateNo && Number(body.gateNo) !== Number(old.gateNo))))
        return err(res, 400, 'only admin can change khata date/gateNo');
      if (locked) {
        if (!isAdmin(user) && !can(user, 'gate', 'edit'))
          return err(res, 403, 'locked entry: admin or gate-edit access required');
      } else if (!need(mod, 'edit')) return;
      if (seg === 'gate' && body.date && body.date !== old.date && !isAdmin(user))
        return err(res, 400, 'gate entry date cannot be changed');
      const v = validateItem(seg, { ...old, ...body });
      if (typeof v === 'string') return err(res, 400, v);
      if (seg === 'maintenance' && v.status !== old.status) {
        const order = ['pending','in_progress','done'];
        if (order.indexOf(v.status) < order.indexOf(old.status) && !isAdmin(user))
          return err(res, 400, 'status cannot move backwards');
      }
      if (seg === 'contractors' && v.level === 'sub') {
        const parent = v.parentId ? itemById('contractors', v.parentId) : null;
        if (!parent || parent.level !== 'main' || parent.id === row.id)
          return err(res, 400, 'sub-contractor needs a main contractor parent');
      }
      // protected identity/lock fields survive every edit
      if (seg === 'gate') Object.assign(v, { gateNo: old.gateNo, passId: old.passId,
        locked: true, createdBy: old.createdBy, createdByName: old.createdByName,
        createdAt: old.createdAt, stockLotId: old.stockLotId ?? null,
        date: isAdmin(user) && body.date ? body.date : old.date });
      if (seg === 'stock') Object.assign(v, { locked: !!old.locked,
        gateNo: old.gateNo ?? v.gateNo, gatePassId: old.gatePassId ?? v.gatePassId,
        createdBy: old.createdBy, createdByName: old.createdByName,
        createdAt: old.createdAt });
      if (seg === 'gallery' || seg === 'galleryfolders' || seg === 'contacts' ||
          seg === 'khatagates')
        Object.assign(v, { createdBy: old.createdBy, createdAt: old.createdAt });
      if (seg === 'officedocs')
        Object.assign(v, { createdBy: old.createdBy, updatedBy: user.username });
      if (seg === 'khatagates' && old.sourcePackingId)
        v.sourcePackingId = old.sourcePackingId;
      if (['repair','udhaar'].includes(seg)) {
        if (old.gateNo) v.gateNo = old.gateNo;
        if (v.status === 'returned') v.returnGateNo = v.gateNo;
      }
      if (seg === 'gallery' && !itemById('galleryfolders', v.folderId))
        return err(res, 400, 'gallery folder not found');
      if ((seg === 'gate' || seg === 'stock') && v.variety) {
        const def = ensureVariety(v.variety, v.category);
        v.variety = def.name; v.varietyId = def.id;
        if (seg === 'stock') v.name = def.name;
      }
      if (seg === 'gate' && v.kantaParchiNo &&
          items('gate').some(g => g.id !== row.id &&
            String(g.kantaParchiNo || '').trim() === v.kantaParchiNo))
        return err(res, 400, 'kanta parchi already used on another gate');
      // fix61: visible attribution on every edit; accounts edits say so
      Object.assign(v, { editedBy: user.username, editedByName: user.name,
        editedByRole: user.role, editedAt: nowISO(),
        accountsEdited: ['accountant','accounts'].includes(user.role) && !isAdmin(user),
        editedLabelUr: ['accountant','accounts'].includes(user.role) && !isAdmin(user)
          ? 'اکاؤنٹس والے نے تبدیلی کی ہے' : '' });
      Object.assign(v, maskSuper(v));
      db.prepare('UPDATE items SET data=?,updated=? WHERE id=?').run(JSON.stringify(v), nowISO(), row.id);
      let item = { id: row.id, ...v };
      if (seg === 'gate') {
        if (v.variety && v.direction === 'in' && !v.stockLotId) {
          const lot = addItem('stock', { category: v.category, name: v.variety,
            variety: v.variety, varietyId: v.varietyId, party: v.party,
            partyNumber: v.partyNumber || '',
            date: v.date, gateNo: v.gateNo, gatePassId: row.id,
            vehicles: v.vehicles, qty: v.bags, bags: v.bags, unit: 'بوری',
            bagSizeKg: v.bagSizeKg, totalKg: v.totalKg, maund: v.maund,
            warehouse: v.warehouse || '', locked: true,
            createdBy: old.createdBy, createdByName: old.createdByName,
            createdAt: old.createdAt });
          v.stockLotId = lot.id;
          db.prepare('UPDATE items SET data=?,updated=? WHERE id=?')
            .run(JSON.stringify(v), nowISO(), row.id);
          item = { id: row.id, ...v, stockLot: lot };
        } else if (v.stockLotId) {
          item.stockLot = syncLotFromPass(item);
        }
      }
      if (seg === 'gate') { try { syncGateLabour(user, item); syncGateSample(user, item); } catch {} }
      if (seg === 'stock' && v.gatePassId) item.gatePass = syncPassFromLot(item);
      if (seg === 'work') syncWorkStockMove(user, item);
      if (seg === 'packing') syncPackingLabour(user, item);
      if (seg === 'repair') item = syncRepairReturn(user, item);
      if (seg === 'khatagates') syncKhataBharaiStock(user, item);
      audit(user.username, seg + '_update', { module: mod, id: row.id, locked,
        before: sanitizeAudit(old), after: sanitizeAudit(v) });
      notifyOwnersOfChange(user, mod, 'update',
        `${user.name} — ${mod} تبدیل` + (v.name ? `: ${v.name}` : ''),
        perChangeOf(body, url));
      return send(res, 200, { item });
    }
    if (req.method === 'DELETE') {
      if (!writeGate('delete')) return;
      if (locked) {
        if (!isAdmin(user) && !can(user, 'gate', 'delete'))
          return err(res, 403, 'locked entry: admin or gate-delete access required');
      } else if (!need(mod, 'delete')) return;
      db.prepare('DELETE FROM items WHERE id=?').run(row.id);
      if (seg === 'galleryfolders')
        db.prepare("DELETE FROM items WHERE module='gallery' AND json_extract(data,'$.folderId')=?")
          .run(row.id);
      if (seg === 'work') {
        db.prepare("DELETE FROM items WHERE module='workshares' AND json_extract(data,'$.workId')=?")
          .run(row.id);
        db.prepare("DELETE FROM items WHERE module='stockmoves' AND json_extract(data,'$.workId')=?")
          .run(row.id);
      }
      if (seg === 'packing')
        db.prepare("DELETE FROM items WHERE module='khatagates' AND json_extract(data,'$.sourcePackingId')=?")
          .run(row.id);
      if (seg === 'khatagates')
        db.prepare("DELETE FROM items WHERE module='packing' AND json_extract(data,'$.sourceKhataGateId')=?")
          .run(row.id);
      if (seg === 'gate') {
        db.prepare("DELETE FROM items WHERE module='stockmoves' AND json_extract(data,'$.gatePassId')=?")
          .run(row.id);
        db.prepare("DELETE FROM items WHERE module='accounts' AND json_extract(data,'$.gatePassId')=?")
          .run(row.id);
        db.prepare("DELETE FROM items WHERE module='khatagates' AND json_extract(data,'$.sourceGateId')=?")
          .run(row.id);
        db.prepare("DELETE FROM items WHERE module='lab' AND json_extract(data,'$.sourceGateId')=?")
          .run(row.id);
        db.prepare("DELETE FROM items WHERE module='trainer' AND json_extract(data,'$.sourceGateId')=?")
          .run(row.id); }
      if (seg === 'gate' && old.stockLotId)
        db.prepare("DELETE FROM items WHERE module='stock' AND id=?").run(old.stockLotId);
      if (seg === 'stock' && old.gatePassId) {
        const pass = itemById('gate', old.gatePassId);
        if (pass) { const { id, ...data } = pass; data.stockLotId = null;
          updateItem('gate', id, data); }
      }
      audit(user.username, seg + '_delete', { module: mod, id: row.id, locked,
        before: sanitizeAudit(old), after: null });
      notifyOwnersOfChange(user, mod, 'delete',
        `${user.name} — ${mod} حذف` + (old.name ? `: ${old.name}` : ''),
        perChangeOf(body, url));
      return send(res, 200, { ok: true });
    }
    return err(res, 404, 'not found');
  }
  return err(res, 404, 'not found');
}

if (require.main === module) {
  server.listen(PORT, () => console.log(`Al Ittefaq backend on :${PORT} db=${DB_PATH}`));
}
module.exports = { server, db, MODULES, ACTIONS, PRESET_ROLES,
  evalFormula, evalSheetCell, sheetDisplay };
