# سرور کہاں رکھیں؟ — Where to host the server

یہ دستاویز سادہ زبان میں بتاتی ہے کہ الاتفاق رائس مل ایپ کا سرور (بیک اینڈ + ڈیٹا)
کہاں چلایا جائے، مفت آپشنز کی حقیقت کیا ہے، ڈیٹا کیسے محفوظ رہے گا، اور کل کو
سرور بدلنا پڑے تو ڈیٹا ضائع کیے بغیر کیسے بدلا جائے گا۔
This guide explains, in plain language, where the Al Ittefaq app server
(backend + data) should run, what the free options really give, how the
data stays safe, and how to move servers later without losing anything.

پہلے ایک بنیادی بات: **ڈیٹا فون میں نہیں، سرور پر ہے۔** ہر فون کی ایپ اسی ایک
سرور سے جڑتی ہے، اسی لیے سب کو ایک جیسا اور تازہ حساب دکھتا ہے۔ سرور وہ کمپیوٹر
ہے جو دن رات چلتا رہے اور انٹرنیٹ پر دستیاب ہو۔
One basic point first: **the data lives on the server, not on the phones.**
Every phone's app connects to that one server, which is why everyone sees
the same, up-to-date figures. The server is a computer that stays on day
and night and is reachable over the internet.

---

## ۱۔ مفت اور سستے آپشنز کا موازنہ — Comparing free and low-cost options

| آپشن / Option | قیمت / Cost | اچھی بات / Good | خطرہ / احتیاط — Risk / caution | ہمارے لیے موزوں؟ / Fit for us |
|---|---|---|---|---|
| **Oracle Cloud Always Free** (مفت ورچوئل مشین / free virtual machine) | واقعی مفت، لمبے عرصے کے لیے / Truly free, long-term | اصل سرور ملتا ہے: ڈسک مستقل، ڈیٹا بیس فائل محفوظ، ہماری ایپ ویسے ہی چلے گی جیسے بنی ہے / A real server: persistent disk, the database file stays put, our app runs exactly as built | سائن اِن پر **کارڈ** مانگتا ہے (شناخت کے لیے؛ Always Free پر چارج نہیں ہونا چاہیے، مگر کارڈ دینا شان کا اپنا فیصلہ ہے)۔ بالکل خالی/غیر استعمال شدہ مشین Oracle واپس لے سکتا ہے (**idle reclamation**) — ہماری مشین روز استعمال ہوگی، پھر بھی یہ خطرہ ذہن میں رہے۔ سیٹ اَپ خود کرنا پڑتا ہے (مشین بنانا، پورٹس کھولنا، Docker لگانا) / Signup requires a **card** for identity (Always Free should not be charged, but giving a card is Shan's own decision). Oracle may reclaim completely idle machines (**idle reclamation**) — ours will be used daily, but keep the risk in mind. Setup is manual (create the machine, open ports, install Docker) | **ہاں — مفت میں بہترین انتخاب**، اگر کارڈ دینا قابلِ قبول ہو / **Yes — the best free choice**, if the card requirement is acceptable |
| **Supabase (Free)** | مفت درجہ / Free tier | اچھی مفت ڈیٹا بیس سروس (Postgres)، تقریباً **500 MB** ڈیٹا بیس جگہ / A good free database service (Postgres), about **500 MB** of database space | ہماری ایپ **Node + SQLite** پر بنی ہے؛ Supabase Node سرور نہیں چلاتا، صرف ڈیٹا بیس دیتا ہے — یعنی اسے استعمال کرنے کے لیے بیک اینڈ دوبارہ لکھنا پڑے گا۔ مفت پروجیکٹ تقریباً **ایک ہفتہ غیر استعمال** پر رک (pause) جاتا ہے، اور مفت درجے پر **خودکار بیک اپ نہیں** ملتا / Our app is built on **Node + SQLite**; Supabase does not run a Node server, it only provides a database — using it would mean rewriting the backend. A free project **pauses after roughly a week of inactivity**, and the free tier has **no automatic backups** | **نہیں** — موجودہ ایپ کے لیے موزوں نہیں / **No** — not a fit for the app as built |
| **Render (Free)** | مفت درجہ / Free tier | لگانا آسان، Node چل جاتا ہے / Easy to deploy, runs Node | مفت سروس تقریباً **15 منٹ غیر استعمال** پر سو جاتی ہے (پہلا لاگ اِن سست)۔ اس کی ڈسک **عارضی (ephemeral)** ہے — ری اسٹارٹ/اپ ڈیٹ پر ہماری `data.db` فائل **مٹ سکتی ہے**۔ مفت Postgres بھی تقریباً **30 دن** میں ختم ہو جاتا ہے / The free service **sleeps after about 15 minutes idle** (first login is slow). Its disk is **ephemeral** — our `data.db` file can be **wiped** on restart/update. Free Postgres also **expires after about 30 days** | **ہرگز نہیں اصل ڈیٹا کے لیے** — صرف عارضی ٹیسٹ کے لیے بھی احتیاط / **Never for real mill data** |
| **چھوٹا ادائیگی والا VPS** (کسی بھی معتبر کمپنی سے / from any reputable provider) | **معمولی ماہانہ خرچ** (اصل قیمت کمپنی/پلان کے مطابق ہوگی؛ یہاں کوئی قیمت طے نہیں کی گئی) / A **small monthly cost** (exact price depends on provider/plan; none is quoted here) | سب سے پُرسکون راستہ: مستقل ڈسک، سونا نہیں، واپس لینے کا خطرہ نہیں، سپورٹ ملتی ہے / The calmest path: persistent disk, no sleeping, no reclamation risk, real support | ماہانہ ادائیگی؛ اکاؤنٹ اور ادائیگی شان خود کرے گا / Monthly payment; Shan creates the account and pays himself | **ہاں — سب سے قابلِ اعتماد**، جب مفت کا جھنجھٹ نہ چاہیے ہو / **Yes — the most reliable**, when free-tier hassle is not wanted |

### سفارش — Recommendation

- **اگر کارڈ دینا ٹھیک ہے تو Oracle Cloud Always Free سے شروع کریں** — مفت میں
  اصل سرور، اور ہماری ایپ بغیر تبدیلی کے چلے گی۔
- **اگر کارڈ نہیں دینا چاہتے، یا پُرسکون مستقل حل چاہیے، تو چھوٹا VPS لیں** —
  معمولی ماہانہ خرچ کے بدلے ذہنی سکون۔
- Supabase اور Render کے مفت درجے اصل مل کے ڈیٹا کے لیے **نہیں** ہیں (وجوہات اوپر)۔
- **مفت سے شروع کر کے بعد میں منتقل ہونا بالکل ممکن ہے اور ڈیٹا ضائع نہیں ہوگا** —
  طریقہ نیچے "سرور بدلنا" میں دیا ہے۔ اس لیے آج کا فیصلہ ہمیشہ کے لیے قید نہیں ہے۔

- **If giving a card is acceptable, start with Oracle Cloud Always Free** —
  a real server for free, and our app runs unchanged.
- **If you would rather not give a card, or want a calm permanent home,
  take a small VPS** — peace of mind for a small monthly cost.
- The Supabase and Render free tiers are **not** for real mill data
  (reasons above).
- **Starting free and moving later is completely fine, with no data loss** —
  the steps are under "Moving servers" below. Today's choice is not a
  life sentence.

---

## ۲۔ ڈیٹا کی حفاظت — Keeping the data safe

- سارا ڈیٹا — اکاؤنٹ، اجازتیں، اسٹاک، کام، بلز، ادائیگیاں، حاضری، گیٹ — **ایک ہی
  فائل `data.db`** میں ہے، سرور پر Docker والیوم (`data`) کے اندر۔ یہی سادگی
  حفاظت بھی ہے: اس ایک فائل کی کاپی = پورے نظام کا بیک اپ۔
- **روزانہ بیک اپ کا معمول** (رات کو، جب کام بند ہو):
  1. ایڈمن پینل سے بیک اپ ایکسپورٹ لیں (اگر دستیاب ہو) اور/یا سرور پر `data.db`
     کی کاپی اتاریں:
     ```bash
     docker compose stop backend
     docker compose cp backend:/data/data.db ./backup-YYYY-MM-DD.db
     docker compose start backend
     ```
     (تاریخ اصل دن کی لکھیں۔ سرور چند لمحے بند رہے گا، اسی لیے رات کا وقت بہتر ہے۔)
  2. کاپی **سرور سے باہر** رکھیں — اپنے کمپیوٹر/فون، Google Drive، یا USB پر۔
     صرف سرور پر پڑا بیک اپ، سرور خراب ہونے پر کام نہیں آئے گا۔
  3. پچھلے کئی دنوں کی کاپیاں رکھیں، صرف آخری والی نہیں۔
- **ایکسل ایکسپورٹ** بھی وقتاً فوقتاً اتار کر رکھیں (اسٹاک/کام/بلز وغیرہ) — یہ
  پڑھنے کے قابل اضافی حفاظت ہے، مگر اصل بیک اپ `data.db` ہی ہے کیونکہ اکاؤنٹ
  اور اجازتیں اسی میں ہیں۔
- **GitHub صرف کوڈ کے لیے ہے — ڈیٹا اور راز کبھی نہیں۔** ریپو پرائیویٹ رکھیں؛
  `data.db`، `.env`، پاس ورڈ اور `TOKEN_SECRET` کبھی GitHub پر نہ جائیں
  (`.gitignore` اسی لیے بنایا گیا ہے)۔
- اصل استعمال سے پہلے تمام نمونہ پاس ورڈ (`1234`) بدلیں اور `.env` میں مضبوط،
  لمبا `TOKEN_SECRET` رکھیں۔

- All data — accounts, permissions, stock, work, bills, payments,
  attendance, gate — lives in **one file, `data.db`**, inside the Docker
  volume (`data`) on the server. That simplicity is also safety: a copy
  of this one file is a backup of the whole system.
- **Daily backup routine** (at night, when work is done):
  1. Take the admin backup export (if available) and/or copy `data.db`
     off the server:
     ```bash
     docker compose stop backend
     docker compose cp backend:/data/data.db ./backup-YYYY-MM-DD.db
     docker compose start backend
     ```
     (Use the actual date. The server pauses for a few moments, which is
     why night-time is best.)
  2. Keep the copy **off the server** — your computer/phone, Google Drive,
     or a USB stick. A backup that only exists on the server does not help
     if the server itself fails.
  3. Keep several days of copies, not only the latest.
- Also download **Excel exports** from time to time (stock/work/bills etc.)
  as a readable extra safety net — but the real backup is `data.db`,
  because accounts and permissions live in it.
- **GitHub is for CODE ONLY — never data or secrets.** Keep the repo
  private; `data.db`, `.env`, passwords and `TOKEN_SECRET` must never go
  to GitHub (that is what `.gitignore` is for).
- Before real use, change every sample password (`1234`) and set a strong,
  long `TOKEN_SECRET` in `.env`.

---

## ۳۔ HTTPS اور ڈومین — HTTPS and a domain name

- ایپ اور سرور کے درمیان پاس ورڈ اور حساب کتاب سفر کرتا ہے، اس لیے **HTTPS لازمی
  ہے** — بغیر اس کے راستے میں کوئی ڈیٹا پڑھ سکتا ہے۔ صرف IP اور پورٹ
  (`http://...:8080`) اصل استعمال کے لیے کافی نہیں۔
- طریقہ: سرور کے سامنے **ریورس پراکسی (Caddy یا Nginx)** لگتی ہے جو HTTPS سنبھالتی
  ہے اور اندر بیک اینڈ (`localhost:8080`) سے بات کرتی ہے۔ ہمارے
  `docker-compose.yml` میں Caddy کی تیار مثال تبصرے (comment) میں موجود ہے۔
- **ڈومین نام** (مثلاً `mill.example.com` جیسا اپنا پتہ) اختیاری مگر بہت مفید ہے:
  Caddy اسی ڈومین پر خودکار مفت HTTPS سرٹیفکیٹ لگا دیتا ہے، اور کل کو سرور بدلے
  تو ایپ میں پتہ بدلنے کی بجائے صرف ڈومین نئے سرور کی طرف موڑنا پڑتا ہے۔
  ڈومین لینا ہو تو وہ بھی شان کی منظوری اور ادائیگی سے ہوگا۔
- HTTPS لگ جانے کے بعد compose میں بیک اینڈ کی پورٹ صرف مقامی کر دیں
  (`"127.0.0.1:8080:8080"`) تاکہ باہر سے رسائی صرف HTTPS سے ہو۔

- Passwords and accounts travel between the app and the server, so
  **HTTPS is essential** — without it, someone on the path could read the
  data. A bare IP and port (`http://...:8080`) is not enough for real use.
- How: a **reverse proxy (Caddy or Nginx)** sits in front of the server,
  handles HTTPS, and talks to the backend (`localhost:8080`) inside. A
  ready-made Caddy example is included, commented out, in our
  `docker-compose.yml`.
- A **domain name** (your own address, like `mill.example.com`) is
  optional but very useful: Caddy then sets up a free automatic HTTPS
  certificate for it, and if the server ever moves, you just point the
  domain at the new server instead of changing the address in every app.
  Buying a domain, if wanted, is also Shan's approval and payment.
- Once HTTPS is on, make the backend port local-only in compose
  (`"127.0.0.1:8080:8080"`) so outside access is HTTPS-only.

---

## ۴۔ سرور پر پہلی بار لگانا — First-time setup on the server

سرور (Oracle مفت مشین یا VPS) مل جانے کے بعد، سرور پر یہ قدم ہیں:
Once the server exists (Oracle free machine or a VPS), the steps on it are:

```bash
# 1) کوڈ لائیں (پرائیویٹ GitHub سے یا کاپی کر کے) / Get the code (private GitHub or copy)
# 2) راز والی فائل بنائیں / Create the secrets file
cp .env.example .env
#    .env کھول کر TOKEN_SECRET میں لمبی بے ترتیب عبارت لکھیں
#    Edit .env and set TOKEN_SECRET to a long random string.
#    (DB_PATH compose خود /data/data.db رکھتا ہے / compose sets DB_PATH itself)

# 3) چلائیں / Start it
docker compose up -d --build

# 4) جانچیں / Check it is alive
curl http://localhost:8080/api/health
#    جواب میں {"ok":true,...} آنا چاہیے / should return {"ok":true,...}
```

پھر HTTPS/ڈومین لگائیں (اوپر والا حصہ)، ایپ میں سرور کا HTTPS پتہ ڈالیں،
پہلا لاگ اِن کر کے تمام نمونہ پاس ورڈ بدلیں، اور روزانہ بیک اپ کا معمول شروع کریں۔
Then add HTTPS/domain (section above), put the server's HTTPS address in
the app, log in once and change all sample passwords, and start the daily
backup routine.

نوٹ: سرور پر Docker موجود نہ ہو تو پہلے وہ لگانا ہوگا، اور Oracle/VPS کے فائر وال
میں ضروری پورٹس (80، 443؛ ٹیسٹ کے لیے عارضی طور پر 8080) کھولنی ہوں گی۔
Note: if Docker is not on the server yet it must be installed first, and
the needed ports (80, 443; temporarily 8080 for testing) must be opened
in the Oracle/VPS firewall.

---

## ۵۔ سرور بدلنا (منتقلی) — Moving to another server

مفت سے ادائیگی والے پر، یا کسی بھی وجہ سے سرور بدلنا ہو تو ڈیٹا اور اکاؤنٹ
ویسے کے ویسے منتقل ہوتے ہیں:
Moving from free to paid, or for any other reason, keeps all data and
accounts exactly as they are:

1. **بیک اپ لیں**: پرانے سرور سے تازہ `data.db` کاپی اتاریں (اوپر والا طریقہ)
   اور اپنے پاس محفوظ رکھیں۔ / **Back up**: copy a fresh `data.db` off the
   old server (method above) and keep it safe.
2. **نیا سرور تیار کریں**: کوڈ رکھیں، `.env` بنائیں — کوشش کریں کہ
   `TOKEN_SECRET` **وہی پرانا** ہو (بدل جائے تو بھی ڈیٹا محفوظ رہتا ہے، بس سب
   کو دوبارہ لاگ اِن کرنا پڑے گا) — پھر `docker compose up -d --build` چلائیں۔
   / **Prepare the new server**: put the code there, create `.env` — ideally
   with the **same** `TOKEN_SECRET` (if it changes, data is still safe,
   everyone just logs in again) — then run `docker compose up -d --build`.
3. **ڈیٹا بحال کریں**: بیک اپ فائل نئے سرور کے والیوم میں رکھیں:
   ```bash
   docker compose stop backend
   docker compose cp ./backup-YYYY-MM-DD.db backend:/data/data.db
   # کاپی شدہ فائل کی ملکیت سرور والے صارف کو دیں، ورنہ سرور اسے لکھ نہیں پائے گا
   # Give the copied file to the server's user, or it cannot write to it:
   docker compose run --rm --user root backend chown node:node /data/data.db
   docker compose start backend
   ```
   / **Restore the data**: put the backup file into the new server's volume
   (commands above, including the ownership fix).
4. **پتہ موڑیں**: ڈومین ہو تو اسے نئے سرور کی طرف کر دیں (ایپ میں کچھ بدلنا
   نہیں پڑے گا)؛ ڈومین نہ ہو تو ایپ کی ترتیبات میں نیا سرور URL ڈالیں۔
   / **Point the address**: if there is a domain, point it at the new
   server (nothing to change in the app); otherwise enter the new server
   URL in the app settings.
5. **جانچیں**: اپنے ایڈمن اکاؤنٹ سے لاگ اِن کریں، اسٹاک/بلز/اجازتیں دیکھ کر
   تسلی کریں، ایک مالک اور گارڈ کے اکاؤنٹ سے بھی آزمائیں۔ سب ٹھیک ہو تب پرانا
   سرور بند کریں۔ / **Verify**: log in with your admin account, check
   stock/bills/permissions, and test one owner and the guard account too.
   Only then switch the old server off.

---

## ۶۔ اپ ڈیٹ کا معمول — Update routine (summary)

1. **ڈیٹا/اکاؤنٹ/اجازت کی تبدیلی** — ایڈمن پینل سے، فوراً سب فونوں پر؛ کوئی
   اپ ڈیٹ نہیں چاہیے۔ / **Data/account/permission changes** — from the admin
   panel, instantly on all phones; no update needed.
2. **سرور کوڈ کی تبدیلی** — پہلے بیک اپ، پھر نیا کوڈ رکھ کر
   `docker compose up -d --build`؛ ڈیٹا والیوم وہی رہتا ہے، اکاؤنٹ اور حساب
   محفوظ۔ / **Server code changes** — back up first, put the new code in
   place, run `docker compose up -d --build`; the data volume stays, so
   accounts and figures are preserved.
3. **ایپ کی تبدیلی** — نیا APK/پلے اسٹور اپ ڈیٹ؛ ڈیٹا سرور پر ہے، اس لیے دوبارہ
   کچھ درج نہیں کرنا پڑتا۔ / **App changes** — a new APK/Play Store update;
   data is on the server, so nothing needs re-entering.
4. ہر بڑی تبدیلی سے پہلے بیک اپ؛ ڈیٹا بیس کی ساخت بدلے تو migration کے ساتھ۔
   / Back up before every big change; database-structure changes always
   come with a migration.

---

## ۷۔ شان کو خود کیا کرنا ہے — What Shan must do himself

- سرور/ہوسٹنگ اور GitHub کے **اکاؤنٹ خود بنانا اور خود لاگ اِن کرنا**۔
- Oracle چنیں تو **کارڈ خود دینا** (یہ فیصلہ اور عمل صرف شان کا ہے)۔
- **پاس ورڈ کبھی چیٹ میں نہ بھیجیں** — نہ سرور کا، نہ GitHub کا، نہ ایڈمن کا۔
- **منظوری کے بغیر کوئی خریداری نہیں** — VPS ہو، ڈومین ہو یا کوئی پلان، پہلے
  شان کی واضح منظوری، پھر ادائیگی شان خود کرے گا۔
- روزانہ بیک اپ کی کاپی اپنے پاس رکھنا (یا جسے یہ ذمہ داری دیں، اس سے تصدیق
  لیتے رہنا)۔

- **Create the server/hosting and GitHub accounts himself and sign in
  himself.**
- If Oracle is chosen, **provide the card himself** (that decision and
  action are Shan's alone).
- **Never send passwords in chat** — not the server's, not GitHub's, not
  the admin one.
- **No purchase without approval** — VPS, domain, or any plan: Shan's
  clear approval first, then Shan pays himself.
- Keep the daily backup copy with himself (or confirm regularly with
  whoever he delegates it to).
