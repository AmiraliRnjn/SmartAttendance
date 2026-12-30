# SmartAttendance — سامانه‌ی هوشمند حضور و غیاب دانشگاه

استاد جلسه را شروع می‌کند، گوشی او **QR متغیر** نشان می‌دهد و **بیکن BLE** می‌فرستد؛ دانشجو هر دو را می‌خواند و سرور تصمیم می‌گیرد.

## معماری

```text
Flutter (استاد)  ── QR (امضاشده، ۳۰ ثانیه) ──►  Flutter (دانشجو)
      │          ── BLE service UUID ────────►        │
      └──────────────► Django REST API ◄──────────────┘
                       PostgreSQL / SQLite
```

فناوری‌ها: Django 6.1، DRF، Simple JWT، Flutter 3.44، `provider`، `mobile_scanner`، `qr_flutter`، `universal_ble` (اسکن)، `flutter_ble_peripheral` (ارسال)، `geolocator`، `flutter_secure_storage`.

```text
backend/attendance_system/
  config/      تنظیمات و قالب یکسان خطا
  accounts/    کاربر سفارشی، پروفایل‌ها، JWT، نقش‌ها
  courses/     کلاس، درس، ثبت‌نام
  attendance/  جلسه، Challenge، حضور، Audit؛ قوانین در services.py
mobile/lib/
  core/        API، مدل‌ها، تاریخ شمسی، اتصال به سخت‌افزار (platform.dart)
  features/    auth، student، teacher
```

### تصمیم‌های فنی
- **QR** با HMAC سمت سرور امضا می‌شود؛ هر ۲۰ ثانیه می‌چرخد و ۳۰ ثانیه معتبر است تا دانشجو فرصت تکمیل داشته باشد.
- **BLE** یک UUID تصادفی و مستقل از QR است (`5a77a77e` + ۸ رقم شناسه‌ی جلسه + بخش تصادفی). از service UUID استفاده شده چون iOS اجازه‌ی ارسال manufacturer data نمی‌دهد.
- **اتصال دستگاه:** حساب دانشجو به اولین گوشی متصل می‌شود و هر گوشی در هر جلسه فقط یک حضور ثبت می‌کند. آزادسازی: پنل ادمین ← Student profiles ← action.
- **ثبت یکتا:** تراکنش، قفل ردیف و `UniqueConstraint`.
- **universal_ble به‌جای flutter_blue_plus:** مجوز BSD؛ flutter_blue_plus برای استفاده‌ی انتفاعی مجوز تجاری می‌خواهد.
- جلسه‌ی فراموش‌شده بعد از `SESSION_MAX_HOURS` دیگر حضور نمی‌پذیرد.

## نصب Backend (Python 3.12+)

```bash
cd backend/attendance_system
python -m venv .venv && source .venv/bin/activate   # Windows: .venv\Scripts\activate
pip install -r requirements.txt
cp .env.example .env            # برای توسعه DJANGO_DEBUG=True
python manage.py migrate
python manage.py seed_demo      # admin, teacher1, student1, student2 + رمز چاپ‌شده
python manage.py runserver 0.0.0.0:8000
```

متغیرها در `.env.example` توضیح داده شده‌اند. برای گوشی واقعی، IP کامپیوتر را به `DJANGO_ALLOWED_HOSTS` اضافه کنید.

**Production:** `DJANGO_DEBUG=False`، کلید قوی، PostgreSQL، HTTPS، `collectstatic`، اجرای `gunicorn config.wsgi` پشت reverse proxy (فایل‌های static را proxy سرو کند) و تنظیم `NUM_PROXIES`. با چند worker، `REDIS_URL` را تنظیم و `redis` را نصب کنید تا محدودیت نرخ مشترک باشد.

## اجرای Flutter (Flutter 3.44)

```bash
cd mobile
flutter pub get
flutter run                                                   # امولاتور
flutter run --dart-define=API_BASE_URL=http://192.168.1.10:8000   # گوشی واقعی
```

HTTP بدون TLS فقط در build از نوع debug مجاز است؛ برای release آدرس HTTPS بدهید. امولاتور Bluetooth LE واقعی ندارد؛ برای جریان حضور **دو گوشی واقعی** لازم است.

## مدیریت
در `/admin/`: کاربر را با نقش بسازید (پروفایل خودکار ساخته می‌شود و شماره‌ی آن برابر username است)، کلاس و مختصات، درس و استاد، و ثبت‌نام‌ها را تعریف کنید. Audit فقط‌خواندنی است.

## API

همه به‌جز `token` و `token/refresh` به `Authorization: Bearer <access>` نیاز دارند. خطاها: `{"code": "...", "detail": "..."}`.

| متد و مسیر (`/api/`) | دسترسی | توضیح |
|---|---|---|
| POST `auth/token/` | عمومی | `username`, `password`؛ ۱۰ بار در دقیقه |
| POST `auth/token/refresh/` | دارنده‌ی refresh | چرخش توکن |
| POST `auth/logout/` | کاربر | `refresh` را باطل می‌کند |
| GET `auth/me/` | کاربر | نقش و مشخصات |
| GET `courses/` | کاربر | درس‌های مرتبط |
| GET `sessions/?status=active` | کاربر | جلسه‌های مرتبط |
| POST `sessions/` | استاد درس | `course`, `require_location`, `rssi_threshold` |
| GET `sessions/{id}/` | مرتبط | جزئیات |
| GET `sessions/{id}/challenge/` | استاد جلسه | `qr`, `ble_uuid`, `expires_in`, `refresh_in` |
| POST `sessions/{id}/end/` | استاد جلسه | پایان |
| GET `sessions/{id}/attendance/` | استاد جلسه، ادمین | حاضران و غایبان |
| POST `sessions/{id}/attendance/` | استاد جلسه، ادمین | ثبت دستی `student_id` |
| POST `attendance/verify/` | دانشجو | `session_id`, `qr`, `ble_uuid`, `rssi_samples`, `device_id`, و در صورت نیاز `latitude`, `longitude`, `accuracy` |
| GET `students/me/attendance/` | دانشجو | سوابق حضور و غیاب |

## تست

```bash
python manage.py test                          # SQLite (تست هم‌زمانی رد می‌شود)
POSTGRES_DB=... POSTGRES_USER=... POSTGRES_PASSWORD=... python manage.py test
cd mobile && flutter analyze && flutter test
```
CI در `.github/workflows/ci.yml` همه را اجرا می‌کند و APK دیباگ می‌سازد.

### چک‌لیست تست روی گوشی واقعی
1. ورود استاد و دانشجو، درخواست مجوزها.
2. شروع جلسه: نمایش و چرخش QR و پیام «بیکن فعال است».
3. ثبت حضور از فاصله‌ی ۱، ۵ و ۱۰ متر و پشت دیوار؛ مقدار `rssi_median` را در ادمین ببینید و `BLE_RSSI_THRESHOLD` را تنظیم کنید.
4. بلوتوث خاموش، اینترنت قطع، رد مجوزها، قفل‌شدن صفحه‌ی استاد.

## محدودیت‌های امنیت و BLE
- **امنیت صددرصدی وجود ندارد.** حمله‌ی Relay (ارسال زنده‌ی QR و UUID به فرد غایب و جعل بیکن) ممکن است.
- `rssi_samples`، `device_id` و موقعیت را کلاینت گزارش می‌کند؛ کلاینت دستکاری‌شده می‌تواند آن‌ها را جعل کند. RSSI فقط سیگنال کمکی است و به مدل گوشی و محیط وابسته است.
- `device_id` با نصب مجدد عوض می‌شود و باید ادمین آن را آزاد کند.
- **Play Integrity و App Attest پیاده‌سازی نشده‌اند** (به حساب توسعه‌دهنده و اعتبارسنجی سمت سرور نیاز دارند).
- همه‌ی گوشی‌های Android قابلیت BLE Advertising ندارند؛ ثبت دستی راه جایگزین است.
- ارسال و اسکن فقط با اپ باز (foreground). در iOS ارسال UUID در پس‌زمینه برای اسکنر Android قابل اتکا نیست. **iOS تست نشده است.**
- در Android 11 و پایین‌تر، اسکن BLE به مجوز و روشن‌بودن موقعیت مکانی نیاز دارد.
- حساب‌ها را ادمین می‌سازد؛ ثبت‌نام آزاد، تغییر رمز در اپ و خروجی Excel هنوز وجود ندارد.
