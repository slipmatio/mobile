# Google developer verification

1. Set your own app ID as `PRODUCT_BUNDLE_IDENTIFIER` in `Skip.env`.

2. Create your signing key. Keep the alias `slipmat`, because the build uses it:

   ```bash
   keytool -genkeypair -keystore Android/app/keystore.jks -alias slipmat \
     -keyalg RSA -keysize 4096 -validity 10000
   ```

3. Add the password to `.env` in the repo root:

   ```bash
   ANDROID_KEYSTORE_PASSWORD=your-password
   ```

4. Back up `Android/app/keystore.jks` and `.env`. Without them you cannot update the installed app.

5. Sign up at <https://android.google.com/developerconsole>. Select **Full distribution** and
   **Personal**.

6. Verify your identity with a government photo ID and a proof of address.

7. On the **Packages** page, add your app ID and the SHA-256 fingerprint of your key:

   ```bash
   keytool -list -v -keystore Android/app/keystore.jks -alias slipmat
   ```

8. If Google asks for proof of ownership, add its snippet to `Android/app/src/main/assets/`. Run
   `gradle -p Android assembleRelease` and upload
   `.build/Android/app/outputs/apk/release/app-release.apk`.
