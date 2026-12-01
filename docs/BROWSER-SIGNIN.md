# Browser sign-in, and moving an account to another device

Mozilla's sign-in servers sit behind a security check that sometimes refuses sign-ins that do not come from a real browser. The Windows and Android apps have a built-in way around it: **Sign in with the browser**, where the account is added on Mozilla's own sign-in page inside the app. Accounts made with Google or Apple sign-in (no password) also need browser sign-in.

## 1. Sign in with the browser in Minab VPN Plus

1. Install Minab VPN Plus on Windows or Android ([downloads](https://github.com/meiyou313/Minab-VPN-Plus#inbox-download)).
2. Open **Accounts** and change **Sign-in method** from **Sign in directly** to **Sign in with the browser**.
3. Tap or click **Add account** and sign in on Mozilla's page. Any verification code or CAPTCHA is handled right there.

## 2. Move the account to another device

In the app where the account was added, open **Accounts**, open the menu beside **Add account**, and choose **Save a backup**. The file is a zip archive containing your accounts and settings (excluding logs and cached routing lists).

- On another Android or Windows device running Minab VPN Plus, open **Accounts → Import a backup** and pick the file.
- An existing account adopts the imported sign-in tokens; the destination device keeps its own local settings.

The backup file holds your account credentials, so transfer it only over a private channel.
