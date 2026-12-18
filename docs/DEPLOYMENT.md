# تعیناتی اور اپ ڈیٹ — Deployment & Updates

## سرور پر لگانا / Deploy backend
1. سرور/ہوسٹنگ پر Node 22+ ہو۔ `backend/` کاپی کریں۔
2. `.env.example` سے `.env` بنائیں: مضبوط `TOKEN_SECRET`، `DB_PATH` مستقل جگہ پر۔
3. چلائیں: `node server.js` (بہتر: systemd سروس یا pm2 جیسا نگران، تاکہ خود دوبارہ اٹھے)۔
4. سامنے HTTPS ریورس پراکسی (Caddy/Nginx) لگائیں۔ ایپ میں سرور کا HTTPS پتہ ڈالیں۔
5. پہلے لاگ اِن کے بعد تمام نمونہ پاس ورڈ (1234) بدلیں۔
6. `data.db` کا روزانہ بیک اپ رکھیں (کاپی کسی دوسری جگہ)۔

## GitHub پر کوڈ بھیجنا / Push to GitHub (شان خود لاگ اِن کرے گا)
```bash
cd al-ittefaq-app
git init && git add . && git commit -m "Al Ittefaq app phase 1"
git branch -M main
git remote add origin https://github.com/<username>/al-ittefaq-app.git
git push -u origin main
```
- پش ہوتے ہی `backend-tests` ورک فلو خود ٹیسٹ چلائے گا۔
- APK کے لیے GitHub پر Actions ٹیب → "Build Android APK" → Run، یا ورژن ٹیگ `v1.0.0` بھیجیں۔
  تیار APK اسی رن کے Artifacts میں ملے گا۔
- راز کبھی کوڈ میں نہیں: `.env`، `*.db`، سائننگ کی — `.gitignore` میں شامل ہیں۔
  سائننگ کے راز GitHub Settings → Secrets میں جائیں گے۔

## اپ ڈیٹ کا طریقہ / Updating
- ڈیٹا/اکاؤنٹ/اجازت: ایڈمن پینل سے — کوئی اپ ڈیٹ نہیں چاہیے۔
- سرور کوڈ: بیک اپ لیں → نیا کوڈ رکھیں → سروس دوبارہ چلائیں۔ ڈیٹا بیس وہی رہے گا۔
- ایپ: نیا ورژن نمبر → APK بنائیں (Actions) → سب کو نیا APK/پلے اسٹور اپ ڈیٹ۔
  پرانا ڈیٹا اور اکاؤنٹ سرور پر محفوظ رہتے ہیں۔
- ڈیٹا بیس ساخت کی تبدیلی ہمیشہ migration کے ساتھ اور بیک اپ کے بعد۔
