# Abu Cargo — iPhone ilovasi (Swift) va App Store'ga joylash

Ilova **SwiftUI** (Swift) tilida yozilgan va Android ilova ishlatadigan **Firebase bazasiga** ulanadi.
iPhone va Android mijozlari bir xil trek-kodlarni, statuslarni, reklamani va push-xabarlarni ko'radi.

**Kirish usullari:**
- **Apple bilan kirish** (iPhone'dagi iCloud / Apple ID) — bitta tugma, parolsiz, Face ID bilan
- **Google bilan kirish** — Android'dagi akkaunt bilan kirish uchun (oldingi kodi va treklari saqlanadi)

> ⚠️ Apple ID va Google — Firebase'da **ikki xil akkaunt** hisoblanadi. Androidda Google bilan ro'yxatdan
> o'tgan mijoz iPhone'da ham **Google** bilan kirsa, o'sha mijoz kodi (masalan ABU4433) va treklari ko'rinadi.
> Apple bilan kirsa, yangi profil ochiladi.

**Ilovada:** Mening tovarlarim (treklar, 3 bosqich, narx, №/joy), trek qo'shish/o'chirish, reklama paneli
(matn/rasm/video), QR-kod, kalkulyator, profil, til (RU/UZ/KK), WhatsApp, akkauntni o'chirish, push-xabarlar.
Xodim paneli iPhone'da yo'q — u avvalgidek kompyuterda: https://abu-cargo.web.app

---

## 0. Nima kerak

| Nima | Izoh |
|---|---|
| **Mac kompyuter** (Xcode 16 yoki yangi) | iOS ilovani faqat Mac'da yig'ib, App Store'ga yuborish mumkin. Mac bo'lmasa: ijaraga bulutli Mac (MacinCloud, ~$1/soat) yoki Codemagic xizmati |
| **Apple Developer Program** | $99/yil, https://developer.apple.com/programs/ — shaxsiy akkaunt yetarli |
| iPhone | sinab ko'rish uchun |

---

## Mac yo'q bo'lsa — Codemagic (bulutdagi Mac)

Ilovani **Codemagic** xizmati o'z Mac kompyuterlarida yig'adi va App Store'ga yuklaydi. Siz hammasini
Windows'dagi brauzerdan boshqarasiz. Bepul tarifda oyiga 500 daqiqa beriladi, bitta yig'ish ~10–15 daqiqa.
Sozlamalar [codemagic.yaml](codemagic.yaml) faylida tayyor.

**A. Kodni tekshirish (Apple akkaunti hali kerak emas)**
1. https://github.com da akkaunt oching → **New repository** → nomi `abu-cargo-ios`, **Private** → Create.
2. `ios` papkasini shu repozitoriyga yuklang (buni Claude qiladi — faqat repozitoriy manzilini bering).
3. https://codemagic.io → **Sign up with GitHub** → `abu-cargo-ios` ni qo'shing → workflow: **iOS check** → Start build.
4. Xato chiqsa, log'ni Claude'ga bering — tuzatadi. Yashil bo'lsa — kod tayyor.

**B. App Store'ga yuklash**
1. Apple Developer Program'ga a'zo bo'ling ($99/yil). Eng osoni — iPhone'dagi **Apple Developer** ilovasi orqali.
2. Quyidagi **1-** va **2-bo'limlarni** bajaring (hammasi brauzerda).
3. App Store Connect → **Users and Access → Integrations → App Store Connect API → +**
   - nomi "Codemagic", Access: **App Manager** → Generate → `.p8` faylni yuklab oling, **Issuer ID** va **Key ID** ni yozib oling.
4. Codemagic → **Team settings → Integrations → Developer Portal → Connect** → nomi aynan **`Abu Cargo ASC`**, Issuer ID, Key ID va `.p8` faylni kiriting.
5. Codemagic → **Team settings → Code signing identities**:
   - **iOS certificates → Generate certificate** → turi *Apple Distribution*;
   - **iOS provisioning profiles → Fetch profiles** → `kz.abucargo.app` (App Store) profilini tanlang
     (yo'q bo'lsa developer.apple.com → Profiles → + → App Store Connect → `kz.abucargo.app` orqali yarating, keyin qayta Fetch).
6. Firebase sozlamasi (GoogleService-Info.plist) repozitoriyda tayyor — hech narsa qilish shart emas.
7. Workflow **iOS release** → Start build. Tugagach ilova **TestFlight**'da paydo bo'ladi.
8. iPhone'ga **TestFlight** ilovasini o'rnatib sinab ko'ring, keyin **4-** va **5-bo'lim**dagi kabi
   App Store Connect'da Submit qiling (5-bo'limdagi Xcode qadamlari kerak emas).

---

## 1. Apple Developer saytida (bir marta)

1. https://developer.apple.com/account → **Certificates, Identifiers & Profiles** → **Identifiers** → **+**
   - App IDs → App → Bundle ID: **`kz.abucargo.app`**, nomi: Abu Cargo
   - Capabilities: ✅ **Sign In with Apple**, ✅ **Push Notifications** → Save
2. **Keys** → **+** → nomi "Abu Cargo Push" → ✅ **Apple Push Notifications service (APNs)** → yuklab oling (`AuthKey_XXXX.p8`).
   **Key ID** va **Team ID** ni yozib oling (Team ID — Membership sahifasida, 10 ta belgi).
   ⚠️ .p8 faylni faqat bir marta yuklab olish mumkin — yo'qotmang.

## 2. Firebase console'da (abu-cargo loyihasi)

1. **Project settings → General → Add app → iOS**
   - Bundle ID: **`kz.abucargo.app`**, nickname: Abu Cargo iOS → Register
   - **GoogleService-Info.plist** ni yuklab oling (keyingi qadamlarni "Next" bilan o'tkazib yuboring)
2. **Authentication → Sign-in method → Add new provider → Apple** → Enable → Save
   (iPhone ilovasi uchun Services ID va kalit shart emas — faqat yoqish kifoya)
3. **Project settings → Cloud Messaging → Apple app configuration → APNs Authentication Key → Upload**
   - 1-bosqichdagi `.p8` fayl, Key ID, Team ID
4. Server funksiyasini yangilash (iPhone push-xabari ovozli bo'lishi uchun) — buni Claude qiladi, siz ruxsat bersangiz:
   `firebase deploy --only functions --project abu-cargo`
5. Maxfiylik sahifasi (Apple ID haqida qo'shildi) — `firebase deploy --only hosting --project abu-cargo`

## 3. Mac'da loyihani ochish

1. `Abu_Cargo/ios` papkasini Mac'ga ko'chiring.
2. `GoogleService-Info.plist` ni **`ios/AbuCargo/`** papkasiga qo'ying.
3. Terminal'da:
   ```bash
   cd ios
   ./setup.sh SIZNING_TEAM_ID
   open AbuCargo.xcodeproj
   ```
   (`setup.sh` XcodeGen'ni o'rnatadi, Google kirish sozlamasini plist'dan oladi va Xcode loyihasini yaratadi.)
4. Xcode → Settings → Accounts → Apple ID bilan kiring.
5. iPhone'ni ulang, yuqorida qurilmani tanlang → **▶ Run**. Birinchi marta Firebase paketlarini yuklash 3–5 daqiqa oladi.
6. Sinab ko'ring: Apple bilan kirish, Google bilan kirish, profil, trek qo'shish, reklama, push (Firebase'dan statusni o'zgartirib), akkauntni o'chirish.
7. Testlar: **Product → Test** (⌘U).

## 4. App Store Connect'da ilova yaratish

https://appstoreconnect.apple.com → **Apps → +  New App**
- Platform: iOS · Name: **Abu Cargo** · Primary language: **Russian** · Bundle ID: `kz.abucargo.app` · SKU: `abucargo-ios`

**App Information**
- Category: **Business** (yoki Utilities)
- Privacy Policy URL: **https://abu-cargo.web.app/privacy.html**
- Age rating: hammasiga "No" → **4+**

**App Privacy** (Data collection → Yes):
| Ma'lumot | Linked to user | Tracking | Maqsad |
|---|---|---|---|
| Name | Ha | Yo'q | App Functionality |
| Email Address | Ha | Yo'q | App Functionality |
| Phone Number | Ha | Yo'q | App Functionality |
| User ID | Ha | Yo'q | App Functionality |
| Other User Content (trek-kodlar) | Ha | Yo'q | App Functionality |

**Narx:** Free · **Mamlakatlar:** Kazakhstan (+ Uzbekistan, Russia — xohishga ko'ra)

**Matnlar** — `play/store_listing.md` dagi qisqa/to'liq tavsifni olish mumkin (Apple'da: Subtitle ≤30 belgi,
Description, Keywords ≤100 belgi, masalan: `карго,посылки,Китай,трек,доставка,Алматы,Карабулак`).

**Skrinshotlar:** iPhone 6.9" (1320×2868) — kamida 3 ta. Xcode'da iPhone 16 Pro Max simulyatorida
ilovani ochib, ⌘S bilan olinadi (Tovarlarim, Trek tafsiloti, QR-kod, Kalkulyator).

**App Review Information:**
- Sign-in required: ✅. Tekshiruvchi o'zining Apple ID'si bilan kira oladi. Izoh (inglizcha) yozing:
  > Cargo tracking app for clients of Abu Cargo (China → Almaty → Karabulak, Kazakhstan). Sign in with Apple,
  > fill name + phone, then tap "Add track" and enter any code like JT5546927168258. Statuses are set by staff.
  > Accounts that the company marks as "assistant" or "admin" see a staff panel (barcode scanning with the camera,
  > weighing, hand-over, reports) instead of the customer screens; customers never see it. Account deletion: Profile → Delete account.
- Kontakt: ismingiz, telefon, email.

## 5. Yuklash va yuborish

1. Xcode → yuqorida **Any iOS Device (arm64)** tanlang.
2. Har yangi yuklashda versiyani oshiring: Target → General → **Build** (1, 2, 3 …), kerak bo'lsa **Version** (1.0.0).
   (yoki `project.yml` dagi `CURRENT_PROJECT_VERSION` / `MARKETING_VERSION`, keyin `xcodegen generate`)
3. **Product → Archive** → Organizer → **Distribute App → App Store Connect → Upload**.
4. 10–30 daqiqadan keyin App Store Connect → **TestFlight** da build paydo bo'ladi → o'z iPhone'ingizga TestFlight orqali o'rnatib sinang.
5. App Store sahifasida → **Build** bo'limida shu build'ni tanlang → **Add for Review → Submit**.
6. Apple tekshiruvi odatda 1–3 kun.

---

## Tez-tez uchraydigan muammolar

| Muammo | Yechim |
|---|---|
| Google bilan kirishda ilova yopiladi | `GoogleService-Info.plist` Google yoqilgandan keyin yuklanmagan → qayta yuklab, `./setup.sh` |
| Apple bilan kirish: "invalid credential" | Firebase → Authentication → Apple provider yoqilmagan |
| Push kelmaydi | APNs kaliti Firebase'ga yuklanmagan yoki iPhone'da bildirishnoma ruxsati berilmagan. Simulyatorda push ishlamaydi — haqiqiy iPhone kerak |
| "No signing certificate" | Xcode → Settings → Accounts → Apple ID qo'shing; Target → Signing → Team tanlang |
| Reviewer rad etdi: 4.8 Login | Apple bilan kirish tugmasi bor — izohda shuni ko'rsating |

## Fayllar

```
ios/
  project.yml            Xcode loyihasi tavsifi (XcodeGen)
  setup.sh               Mac'da bir marta ishga tushiriladi
  Config.xcconfig        Team ID va Google sozlamasi (setup.sh to'ldiradi)
  AbuCargo/App/          Ilova kirish nuqtasi
  AbuCargo/Core/         Model, Firebase, Apple/Google kirish, push, tarjimalar
  AbuCargo/Views/        Ekranlar
  AbuCargo/Resources/    Ikonka, logo, Info.plist, entitlements, PrivacyInfo
  AbuCargoTests/         Testlar (mijoz kodi, trek-kod, 4 kunlik hisob)
  tools/gen_strings.js   Tarjimalarni Android ilovadan ko'chiradi: node ios/tools/gen_strings.js
```
