# App Store privacy answers

Match these answers to [UFree/PrivacyInfo.xcprivacy](../UFree/PrivacyInfo.xcprivacy) and the [privacy policy](https://ufree-313a2.web.app/privacy).

| Data | Linked to the user | Used for tracking | Purpose |
|---|---|---|---|
| Name | Yes | No | App functionality |
| Phone number | Yes | No | App functionality. Stored only as a hash. |
| User ID | Yes | No | App functionality |
| Product interaction | Yes | No | Analytics |
| Crash data | Yes | No | App functionality |

Tracking: No. Tracking domains: none.

Required-reason API: UserDefaults, reason CA92.1 (app functionality that stays on device, including the widget snapshot and onboarding flags).

The phone number row stays even though the raw number is not uploaded, because discovery starts from a number the user types or from contacts that are hashed on device.
