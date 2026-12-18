# WTTB · Warda Tries to Bake

WTTB is an Android-first Flutter project for browsing the bakery menu, placing a
demo order, editing inventory, and getting help with orders and custom cakes.
The home screen uses the supplied WTTB logo, bakery photos, and delivery schedule.

## Connected Android build

The connected Android app is for customers. The bakery team uses a separate
browser page to manage orders, inventory, announcements and support.

1. On the bakery PC, start the server from PowerShell 7 for USB testing. Restart
   it if an earlier WTTB server is still running.

   ```powershell
   .\server\start-wttb.ps1 -ServerAddress 127.0.0.1
   ```

   The script prints the server address and the path to your demo owner login.
   A first start makes a local database for WTTB and generates a unique owner
   password. Keep `server/.env` and `server/data/` out of Git. The bakery
   contact is `wardatriestobake@gmail.com`, separate from the demo owner login.
2. Connect the phone by USB, enable USB debugging, and run
   `adb reverse tcp:8787 tcp:8787`. Install a connected debug APK built with
   `--dart-define=WTTB_API_URL=http://127.0.0.1:8787`. If needed, set that address
   under **Account → Change server** and sign in again.
3. Create a customer account and place a test order. On the bakery PC, open
   the [owner page](http://127.0.0.1:8787/owner/) and sign in with the demo owner
   credentials. Open **Orders**, select the order and update its status. Check
   **Track order** and **Notifications** on the customer phone.
4. Ask about a damaged cake and submit the support form. Open **Owner
   tools → Complaint tickets** to reply and resolve it. The customer can
   follow the ticket from **Help → My tickets**.
5. Record an expense under **Owner tools → Sales and expenses**. Mark the
   order paid to show how paid sales and expenses affect the monthly report.
   Mark the order delivered to enable a product review on the customer account.

This local test uses SQLite **on the PC**, shared through the Express server.
Keep the PC and server running while the phone is using the local connection.

### Build the owner website

From the project folder, run:

```powershell
flutter build web --target lib/owner_portal.dart --base-href /owner/ --output build/owner-web --no-web-resources-cdn
```

The Express server serves the generated files at `/owner/`. For a hosted
deployment, include `build/owner-web` alongside the `server` folder and open
`/owner/` on the bakery API's HTTPS address. Use the existing owner account.
On the owner page, **Owner tools → Notifications → Send announcement** sends
an in-app notification to customer accounts.

## Google sign-in for Android

1. In the Firebase Console, create or open the WTTB project, enable **Google** under **Authentication → Sign-in method**, and register the Android app as `com.wardatriestobake.wttbapp`.
2. Add the SHA-1 and SHA-256 fingerprints for the keystore that signs the APK. Run `gradlew.bat signingReport` from `android` to get them. Download the updated `google-services.json` into `android/app/` and rebuild the APK.
3. Run `npm install` in `server`. For a deployed backend, set `FIREBASE_PROJECT_ID` to the same project's ID. The local PowerShell startup script reads it from `google-services.json`.
4. Use an HTTPS bakery API for Google sign-in. For local Android debugging, start the server on `127.0.0.1`, connect the phone by USB, and run `adb reverse tcp:8787 tcp:8787`. In **Account → Change server**, enter `http://127.0.0.1:8787`.

Returning customers can link Google to their existing WTTB account by entering their WTTB password when prompted. Firebase verifies the Google identity, and WTTB issues its own session for account and order access.

## Backend files

| File | Purpose |
| --- | --- |
| `server/index.js` | Account authentication, catalog, orders, tickets, reviews and reports |
| `server/database.js` | Shared storage and transactional updates, SQLite or MongoDB |
| `server/rules.js` | Delivery schedule, prices, stock rules and complaint classification |
| `server/assistant.js` | Retrieval from bakery data, private order lookup and optional model replies |
| `lib/bakery_api.dart` | Flutter's connection to the Express server |
| `lib/connected_pages.dart` | Sign-in, profile, tickets, reviews, notifications and accounting screens |

For public access, deploy the server behind HTTPS and set up a dedicated
MongoDB Atlas database using `MONGODB_URI`. See `server/.env.example` for server
settings. An AI model can run locally on the PC or use a server-side provider
configured by `LLM_URL` and `LLM_MODEL`. The app still uses the stored bakery
data for prices and rules when generation is unavailable. The in-app
notification inbox stores order and support updates. **Enable phone alerts**
can show Android notifications while WTTB is open. Public hosting, Firebase
background push delivery and automatic emails require separate service setup.

## Run in Android Studio

1. Open the `wttbapp` folder that contains `pubspec.yaml`.
2. Start the bakery server as described above. Connect the PC and phone to
   the same Wi-Fi.
3. In **Run → Edit Configurations**, select the Flutter configuration with
   `lib/main.dart` as its Dart entrypoint. In **Additional run args**, enter
   `--dart-define=WTTB_API_URL=http://192.168.10.17:8787`. Use the address
   printed by the server if it differs.
4. On the phone, enable **USB debugging** in **Developer options**, then use
   a data-capable USB cable to connect it to the PC. Unlock the phone and
   approve the USB debugging prompt.
5. Select the phone in Android Studio's device menu and press **Run**.
   Sign up and try a test order from the phone.

To build an Android APK from a terminal in the project folder:

```powershell
flutter pub get
flutter build apk --debug --target-platform android-arm64
```

The ARM64 APK is at `build/app/outputs/flutter-apk/app-debug.apk`. For a different
phone architecture, remove the `--target-platform android-arm64` flag.

## Demo walkthrough

1. Open **Classic Cakes**, choose Chocolate Ganache Cake and a size, and add it
   to the bag. The home schedule and checkout reflect Monday through Thursday
   delivery for Classic Cakes and Cookies.
2. Place a demo order. Open **Help** and tap **Track order** to see its status.
3. In connected mode, open the owner website and move the order from **Placed**
   to **Preparing** or **Out for delivery**. Then ask the chatbot for the status.
4. Ask **How do I order a customized cake?** and open the quote form. The
   starting price is Rs 1,500 and the owner confirms the final price.
5. Ask **My cake arrived damaged**. The damage form asks when the damage
   happened and whether the customer wants the bakery to fix it.
6. Ask about a policy the bakery has not provided. The assistant offers a
   contact form. On the owner website under **Support**, verify the destination email
   before doing a real handoff. The initial address is from the supplied website.

## Where the code lives

| File | What to look for |
| --- | --- |
| `lib/main.dart` | App launch, navigation, home, category screens and product details |
| `lib/catalog.dart` | Menu items, sizes, prices and catalogue categories |
| `lib/checkout.dart` | Bag, checkout and order tracking |
| `lib/store.dart` | SQLite storage, inventory rules, orders and the knowledge table |
| `lib/support.dart` | Detects order issues and retrieves menu and policy passages |
| `lib/support_page.dart` | Chat, custom-cake and damage forms, email handoff |
| `lib/owner.dart` | Owner PIN, inventory photos, order updates and policy editing |

## Data and delivery

The APK stores orders, inventory and support records on the device. It supports
demonstrating the customer and owner flows on one phone. A live storefront
serving customers on different phones needs a shared backend, authentication
and a fulfilment/payment workflow.

Cookie flavours are included as quote requests pending prices and pack sizes.
The Best Sellers selection is editable. Stock starts untracked until you enter
quantities in the owner dashboard. Uploaded product photos are stored locally.

The default assistant retrieves text from the app's menu and policy database.
It uses rules for tracking and handoffs, and returns grounded menu or policy text
without needing a model server. A generative model is optional. Set
`WTTB_GENERATOR_URL` to a trusted HTTPS chat-completions endpoint and set
`WTTB_GENERATOR_MODEL` when building the app. That endpoint receives the
question and retrieved public bakery passages. Order lookups stay in the app.

The standard email flow saves the request on the device and opens the phone's
email composer with the owner address, subject and message filled in. The
customer taps **Send** in their email app. For in-app sending, set
`WTTB_SUPPORT_ENDPOINT` to a HTTPS relay you operate that accepts a JSON POST
with `subject` and `message`. The relay controls the destination and returns
success after accepting the email. Keep any mail-provider credentials on that
server.

## Checks

```powershell
flutter analyze
flutter test
```
