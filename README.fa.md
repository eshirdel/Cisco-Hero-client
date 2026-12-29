# Cisco Hero Client

[English](README.md)

<img src="assets/AppIcon.png" width="120" alt="آیکن Cisco Hero Client">

اپ و فرمان مستقل macOS برای اتصال به VPNهای سازگار با Cisco AnyConnect با استفاده از OpenConnect.

## نصب

به macOS 14 یا جدیدتر، [Homebrew](https://brew.sh/) و ابزارهای Xcode نیاز داری. برای نصب ابزارهای Xcode دستور `xcode-select --install` رو اجرا کن.

```sh
git clone https://github.com/eshirdel/Cisco-Hero-client.git
cd Cisco-Hero-client
./script/install.sh
```

نصب‌کننده در صورت نیاز OpenConnect رو نصب می‌کنه و **Cisco Hero Client** رو در Applications قرار می‌ده.

## راه‌اندازی و اتصال

۱. اپ رو باز کن و در «راه‌اندازی اتصال»، نام میزبان یا آدرس HTTPS سرور، نام کاربری و رمز رو وارد کن. اگر برای سرور IP ثابتی لازم نداری، فیلد IP جایگزین رو خالی بذار.

۲. اگر سرور TOTP می‌خواد، کلید Base32 یا لینک `otpauth://totp` رو وارد کن. برای ورود فقط با رمز، فیلد رو خالی بذار تا **OTP not set** نمایش داده بشه. با داشتن کلید، فقط سه رقم اول کد فعلی نمایش داده می‌شه.

۳. از دکمه‌های «اتصال» و «قطع اتصال» استفاده کن. هر چهار مورد بعداً قابل ویرایش‌اند و در Keychain محلی مک ذخیره می‌شن.

```sh
company-vpn on
company-vpn off
company-vpn status
```

macOS ممکنه برای تغییر مسیر شبکه تأیید مدیر بخواد. اگر عبور ترافیک اینترنت از تونل تأیید نشه، اپ اتصال رو قطع می‌کنه. سرور باید از ورود بدون مرورگر پشتیبانی کنه.
