# Phase 7 push gate

Background push is not part of this launch. Do not enable the Blaze plan, deploy Cloud Functions, add the push entitlement, or link Firebase Messaging until the founder explicitly approves that spend.

When that approval is given, the work is:

- Deploy the existing `functions/index.js` (nudge push and weekend digest) with a reviewed `firebase.json` functions config.
- Add the Push Notifications entitlement and Firebase Cloud Messaging.
- Register for remote notifications again. Those calls were removed on purpose while push is off.
- Add lock-screen actions for I'm in, Maybe, and Busy.
- Add a budget alert so a traffic spike cannot surprise the bill.
- A Live Activity for a pending nudge belongs here too, because it needs a remote update.

Until then, nudges appear when the other person opens UFree, and weekend reminders stay on-device.
