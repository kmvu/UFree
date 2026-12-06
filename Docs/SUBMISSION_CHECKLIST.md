# App Store submission checklist

Use this after the pilot decision rule in the product overview is met. The engineering in this list is in the repo. The console steps are still yours.

## Before you upload

- [ ] Family pilot: half of seeded pairs complete the loop and reopen the next Friday without a reminder.
- [ ] Spark ceiling in [SPARK_BUDGET.md](SPARK_BUDGET.md) is accepted, or Blaze is explicitly approved.
- [ ] Apple Developer: App Group `group.com.khangvu.UFree` on `com.khangvu.UFree` and `com.khangvu.UFree.widget`. Regenerate the App Store profile with `bundle exec fastlane match appstore --force` so the widget and the app group are in the profile. The next TestFlight upload will fail codesign until this is done.
- [ ] Replace the TestFlight button on `public/index.html` with the App Store URL once the listing exists.
- [ ] Privacy answers match [APP_STORE_PRIVACY.md](APP_STORE_PRIVACY.md).
- [ ] Review notes are [APP_REVIEW_NOTES.md](APP_REVIEW_NOTES.md).
- [ ] Age rating, screenshots, and the preview are filled in App Store Connect. English metadata is in `fastlane/metadata/en-US`. Vietnamese is in `fastlane/metadata/vi`.
- [ ] You have read the Vietnamese strings in `UFree/Localizable.xcstrings` and corrected tone, especially "nudge" and the reply labels.
- [ ] Quality Check is green on `main`, including the iPad layout job.
- [ ] On a real iPhone: dark mode, Reduce Motion, the reply haptics, and an Instruments launch and scroll pass.

## After approval

- Phased release.
- Ask for an App Store review only after a confirmed hang.
- Submit the Featuring Nomination in App Store Connect. Selection is editorial. The nomination is the step you control.
