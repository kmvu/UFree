# Spark read budget

Spark stops serving Firestore for the whole project when the daily read quota is exhausted. Public launch can stay on Spark only while daily active use stays under the ceiling below. This is a static estimate from the listeners in the app, not a production billing export. Confirm it in Firebase Console after the family pilot, and run a device Instruments pass (Time Profiler and Hitches) before submission. This environment cannot attach Instruments to a personal iPhone.

## What one open session reads

| Listener | Where | Initial snapshot |
|---|---|---|
| Friends | `FriendRepository` user document | 1 user document |
| Incoming requests | `FriendRepository` friendRequests query | 1 document per pending request |
| Notifications | `FirebaseNotificationRepository` | 1 document per inbox item returned |
| Friend schedules | `FirebaseAvailabilityRepository` | 1 document per friend per day in the listened range |

A session with 5 friends, a 7-day window, an empty request list, and 10 inbox items is about `1 + 0 + 10 + 35 = 46` document reads before any updates. Three opens in a day, with a few extra reads when someone edits a day, is about 150 reads per daily active user.

## Ceiling

The Spark daily read quota is 50,000.

`50,000 / 150 ≈ 330` daily active users if every one of them opens the app three times and keeps the listeners running. Treat **200 daily active users** as the planning ceiling so updates and retries have room. Above that, the app goes dark for everyone until the quota resets or the project moves to Blaze.

The widget does not add reads. It shows a snapshot the app already wrote on device.

## What to watch

Firebase Console → Firestore → Usage, after the family pilot has a normal weekend. If a single active pair is far above 150 reads a day, the listeners are broader than this estimate and the ceiling drops.
