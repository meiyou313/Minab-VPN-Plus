<div align="center" dir="ltr">

[🇺🇸 English](../../README.md) &nbsp;/&nbsp; **🇮🇷 فارسی**

</div>
<br>

<p align="center"><img src="../images/logo.png" width="128" alt="Minab VPN Plus"></p>

<h1 align="center">Minab VPN Plus</h1>

<div dir="rtl">

> **منبع پروژه:** این برنامه بر پایه مخزن [armanlife/arman-vpn-client](https://github.com/armanlife/arman-vpn-client) (مجوز GPLv3) ساخته شده است.

</div>

<div align="center">

[![Downloads](https://img.shields.io/github/downloads/meiyou313/Minab-VPN-Plus/total?style=flat-square&logo=github&label=Downloads)](https://github.com/meiyou313/Minab-VPN-Plus/releases)
[![Last Version](https://img.shields.io/github/v/release/meiyou313/Minab-VPN-Plus?style=flat-square&label=Version)](https://github.com/meiyou313/Minab-VPN-Plus/releases/latest)
[![License](https://img.shields.io/github/license/meiyou313/Minab-VPN-Plus?style=flat-square&label=License)](../../LICENSE)

</div>

<div dir="rtl">

## درباره Minab VPN Plus

**Minab VPN Plus** یک کلاینت VPN متن باز برای **اندروید**، **اندروید TV** و **ویندوز** است که با هسته Go و رابط کاربری Flutter ساخته شده و ترافیک شما را از طریق تونل‌های امن HTTP/1.1، HTTP/2 و HTTP/3 عبور می‌دهد.

## قابلیت‌های پایش خودکار در بخش Location

هر دو قابلیت در صفحه **Location** کنار هم قرار دارند و مستقیم در هسته Go اجرا می‌شوند تا هنگام جابه‌جایی بین صفحه‌ها یا خاموش شدن صفحه گوشی در پس زمینه بدون وقفه کار کنند:

- **چرخش هوشمند سرور (Smart Auto-Failover)**
  - پس از انجام تست تاخیر واقعی (Real Delay)، می‌توانید چند کشور منتخب را به عنوان سرورهای پشتیبان انتخاب کنید.
  - بازه زمانی بررسی از **۵ ثانیه تا ۲ دقیقه** قابل تنظیم است.
  - برای هر سرور می‌توانید **تعداد تست برای تایید قطعی** (`۱` تا `۵` بار، پیش‌فرض `۲`) را مشخص کنید تا اختلال لحظه‌ای باعث جابه‌جایی اشتباه نشود.
  - هم‌زمان با تست سلامت سرور متصل، پینگ واقعی همه سرورهای منتخب در پس زمینه به‌روزرسانی می‌شود و در صورت تایید قطعی، اتصال به‌طور خودکار به سالم‌ترین سرور با **کمترین پینگ** منتقل می‌شود.
- **اتصال دوباره خودکار (Auto-Reconnect)**
  - دارای کلید و بازه زمانی مستقل از **۵ ثانیه تا ۲ دقیقه**.
  - سلامت اتصال فعال را به‌صورت دوره‌ای بررسی می‌کند و پس از **۲ بار تست ناموفق پیاپی**، تونل را سریع بازنشانی کرده و دوباره به **همان سرور** وصل می‌شود.
- **حالت فعال بودن هر دو قابلیت با هم**
  - اگر هر دو گزینه روشن باشند، پس از تایید قطعی ابتدا **اتصال دوباره به همان سرور** انجام و تست می‌شود؛ در صورت ناموفق بودن، بلافاصله از پینگ‌های زنده برای جابه‌جایی به کم‌پینگ‌ترین سرور سالم در فهرست منتخب استفاده می‌شود.

## سایر امکانات

- **پلتفرم‌های پشتیبانی‌شده:** اندروید، اندروید TV (سازگار با کنترل تلویزیون) و ویندوز (پروکسی سیستم، فقط پروکسی و حالت TUN).
- **مدیریت چند حساب:** جابه‌جایی خودکار بین حساب‌های فایرفاکس پیش از اتمام سهمیه ماهانه.
- **مسیریابی هوشمند:** تفکیک برنامه‌ها در اندروید و ویندوز (TUN) و قوانین دامنه و IP.
- **دور زدن محدودیت شبکه:** فرگمنت TLS، پروکسی SOCKS5 بالادستی، DNS رمزنگاری‌شده (DoH) و [پشتیبانی از رله](../relay/README.md).
- **پشتیبان‌گیری و زبان‌ها:** ذخیره و بازیابی تنظیمات و حساب‌ها در یک فایل؛ پشتیبانی کامل از فارسی (راست‌به‌چپ) و انگلیسی.

## 📥 دانلود مستقیم

<table>
<thead align="right">
<tr><th>سیستم‌عامل</th><th>دانلود</th></tr>
</thead>
<tbody align="right">
<tr><td>اندروید</td><td><a href="https://github.com/meiyou313/Minab-VPN-Plus/releases/latest/download/Minab-VPN-Plus-Android-universal.apk"><img src="https://img.shields.io/badge/APK-Universal-1a7f37?logo=android&logoColor=white" alt="APK Universal"></a><br><a href="https://github.com/meiyou313/Minab-VPN-Plus/releases/latest/download/Minab-VPN-Plus-Android-arm64-v8a.apk"><img src="https://img.shields.io/badge/APK-ARMv8-2da44e?logo=android&logoColor=white" alt="APK ARMv8"></a><br><a href="https://github.com/meiyou313/Minab-VPN-Plus/releases/latest/download/Minab-VPN-Plus-Android-armeabi-v7a.apk"><img src="https://img.shields.io/badge/APK-ARMv7-4ac26b?logo=android&logoColor=white" alt="APK ARMv7"></a><br><a href="https://github.com/meiyou313/Minab-VPN-Plus/releases/latest/download/Minab-VPN-Plus-Android-x86_64.apk"><img src="https://img.shields.io/badge/APK-x64-6fdd8b?logo=android&logoColor=white" alt="APK x64"></a></td></tr>
<tr><td>اندروید TV</td><td><a href="https://github.com/meiyou313/Minab-VPN-Plus/releases/latest/download/Minab-VPN-Plus-Android-universal.apk"><img src="https://img.shields.io/badge/APK-Universal-1a7f37?logo=android&logoColor=white" alt="APK Universal"></a></td></tr>
<tr><td>ویندوز</td><td><a href="https://github.com/meiyou313/Minab-VPN-Plus/releases/latest/download/Minab-VPN-Plus-Windows-Setup-x64.exe"><img src="https://img.shields.io/badge/Setup-x64-0550ae?logo=windows&logoColor=white" alt="Setup x64"></a><br><a href="https://github.com/meiyou313/Minab-VPN-Plus/releases/latest/download/Minab-VPN-Plus-Windows-x64.zip"><img src="https://img.shields.io/badge/Portable-x64-0969da" alt="Portable x64"></a></td></tr>
</tbody>
</table>

**کدام فایل را دانلود کنم؟**

- **اندروید و اندروید TV:** اگر مطمئن نیستید، نسخه **Universal** را بگیرید؛ روی همه دستگاه‌ها نصب می‌شود. نسخه **ARMv8** برای بیشتر گوشی‌های جدید مناسب است و حجم کمتری دارد.
- **ویندوز:** فایل **Setup** نصب‌کننده معمولی ویندوز است و نسخه **Portable** بدون نیاز به نصب از هر پوشه‌ای اجرا می‌شود.

## ساخت خودکار روی گیتهاب

تمام تست‌ها و خروجی‌های اندروید و ویندوز توسط GitHub Actions در فایل `.github/workflows/build.yml` انجام و ساخته می‌شوند.

## مجوز و سلب مسئولیت

این برنامه تحت مجوز [GPLv3](../../LICENSE) منتشر شده، یک کلاینت مستقل و غیررسمی است و هیچ ارتباطی با موزیلا ندارد.

</div>
