# Device integrations

## Invitation links

The Apple and Android development clients accept a ten-character invitation at `https://twogether.example.test/invite#CODE`, where `CODE` stands for the newly issued code. The host is a reserved example. It has no hosted page. Send the **code** through the system share sheet for a working test. You can also paste the complete synthetic link into the code field. The fragment keeps the code out of the HTTP path and query. A link is sensitive even when it is short-lived. Never log, commit or post a real invitation.

The handler accepts the exact scheme, host, path and a single hexadecimal fragment. It rejects alternate hosts, ports, user info, encoded characters, queries and redirects. Receiving an invitation only fills a review field. No pair changes until the user chooses **Pair with my partner** and the server accepts the invitation. Signed-out sessions must authenticate. A paired account cannot replace its partner. Incoming codes stay in memory. Signing out clears them. [Shared cases](../shared/invites-v1.json) are synthetic parser inputs and grant no access.

### Enable verified links only after a domain is available

1. Establish an owner-controlled HTTPS domain, signed application identities, explicit user consent and an accessible fallback page. Update the allowed prefix and the platform configuration together. Do not send the fragment to analytics or server logs.
2. For Apple, enable [Associated Domains](https://developer.apple.com/documentation/xcode/supporting-associated-domains) for the signed targets and add the exact `applinks` domain. Serve `/.well-known/apple-app-site-association` with the matching application identifiers and an exact `/invite` component. The existing SwiftUI scene accepts browsing activities and open URL events.
3. For [Android App Links](https://developer.android.com/training/app-links/add-applinks), configure the matching host and `android:autoVerify="true"` only in the approved build. Serve `/.well-known/assetlinks.json` with the exact package and release signing certificate fingerprint. Verify a fresh install. The example Debug intent filter deliberately leaves automatic verification off.
4. Test a cold and warm launch, an invalid code, a link while signed out, a link while already paired and a link after expiration on both platforms. Test fallback on an unassociated device. Do not enable sharing public URLs until the tests pass.

There is no registered public domain or release link entitlement in this project. The parser tests and app-level confirmation tests cannot verify OS domain association.

## Personal reminder

In a paired development build choose **Us → Personal reminder**. Set the device's quiet hours and pick a local clock time for an unanswered question. Press **Set one reminder** only if you want this device to ask for notification permission. The default is off. Permission denial leaves writing available. Open the same panel to cancel a pending reminder. The choice is one-time. No recurring server jobs or message delivery services are involved.

The service checks membership, the question key, the caller's open state, the IANA time zone, local quiet hours and the shared reset. It returns the first valid upcoming instant and a bounded expiration. The app checks again after the permission prompt, including whether the user already answered somewhere else. The device stores the binding with the session in protected storage. An opaque ID is the only application data carried in the notification. Its fixed, passive copy contains no relationship content.

- **Apple** uses [a local notification request](https://developer.apple.com/documentation/usernotifications/scheduling-a-notification-locally-from-your-app) with UTC date components, no sound and no repeat. The request is removed on observed cancellation, completion, expiration, relationship change or sign-out. The OS can defer delivery. A second device cannot retract an already queued local reminder while the first is asleep or disconnected. Revalidate the current state before routing any tap.
- **Android** uses the [notification runtime permission](https://developer.android.com/develop/ui/views/notifications/notification-permission) when applicable and [one inexact alarm](https://developer.android.com/develop/background-work/services/alarms/schedule). Only the Debug manifest contains the non-exported receiver. It checks the encrypted local ticket and requests a fresh snapshot before delivery. If a device sleeps past the window, goes offline, changes zones or loses its credentials, it stays silent. A reboot can clear the alarm. The feature has no exact delivery guarantee.
- **Both** compare the tap ID, account, current relationship, prompt, civil date, local zone and expiration. A stale tap cannot show an old note. Only the current authenticated Today view may open. There is no route to privileged actions.

The [time vectors](../shared/reminder-v1.json), SQL suite and injected test devices exercise boundary behavior without sending a real notification. System permission and delivery timing still require device review before release. Windows and Linux have no local scheduler in this version.
