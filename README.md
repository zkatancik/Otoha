# Otoha Remote

Remote for Harman Kardon, Yamaha, Denon, Marantz and more.

Otoha Remote controls network stereos, receivers, powered speakers and streamers from an iPhone. It also learns volume, mute and optional power buttons from an original infrared handset through a compatible blaster. Look up your model, available controls, evidence and setup requirements in **Supported devices** in the app or in the [device directory](docs/supported-devices.md) or the [public model list](https://otoharemote.com/devices). The [3D equipment index](design/product-library.md) links each listed device to its portrait, GLB and editable Blender library.

![The same HK 3770 remote on iPhone Duo, unfolded beside the listening room, closed on the cover, and propped in tabletop pose](design/app-store/Otoha-Duo-gallery.jpg)

On iPhone Duo, change the volume from the cover, unfold the phone to see the listening room beside your remote, or prop it on the coffee table with the controls below the fold. [Watch the listening room and cover clips](https://otoharemote.com/#preview). The screenshots and clips show Lifetime Ad-Free, an optional one-time purchase.

## Get connected

1. Turn on your stereo and connect it to your home router. Use a network cable if the stereo requires one. Join the same home Wi-Fi on your iPhone.
2. Open Otoha. The setup guide marks the front display of an example HK 3770. Choose **Network** to locate its Ethernet jack. Tap **Find my stereo** and allow local network access when prompted.
3. Tap your stereo’s name to connect. Otoha checks that it answers. On eligible models, choose **Connect an IR blaster** for optional standby wake or **Continue without a blaster**.
4. Your remote opens with the recommended controls ready to arrange. Tap **Done** to start using it.

With one saved stereo, Otoha opens its remote directly. With two or more, **Your stereos** opens first. Tap a stereo to use its remote, or tap **Devices** on the remote to return. Open **Settings → Add device** to connect another stereo. Use the minus button beside a saved device to remove its remote from this iPhone. If discovery misses a stereo, choose **Enter a stereo address** and enter the IPv4 address from the stereo’s network settings. Check that it’s on, join the same home Wi-Fi, and allow Otoha Remote under **Settings → Privacy & Security → Local Network** on your iPhone.

A short lock or app switch keeps the selected remote ready. Otoha pauses polling in the background and checks the stereo’s identity before sending another network control. After 15 minutes in the background, it checks the saved connection again when you return.

## Stereos with an infrared remote

Choose **Teach an infrared remote** on the setup screen, name the stereo, and select a supported learning blaster. Teach Volume Up, Volume Down and Mute. Add Power On and Standby if the handset has separate buttons for them. Point the blaster at the stereo during use. Learned stereos appear alongside network stereos in **Your stereos**. [Infrared setup and blaster compatibility](docs/infrared-wake.md)

## Optional infrared wake

An IR blaster, such as a BroadLink RM mini 3, sends the same infrared signal as your handheld remote. It lets the phone wake a receiver that has dropped off the home network in standby. If Wi-Fi power-on already works for you, choose **Continue without a blaster**. You can add a blaster later under **Power → Infrared wake** on eligible models. [Blaster instructions](docs/infrared-wake.md) · [Standby behavior by model](docs/standby-wake.md)

## Personalize your remote

Open Otoha full screen on the Duo to see your equipment beside the same remote you use on the cover screen. In Split View, the remote fills its pane. The remote keeps your volume rocker, favorite inputs, widget order and More controls page. In flat portrait and tabletop layouts, the scene sits above the controls. Select TV to light the screen, Phono to spin the record, or CD to move the tray. Volume presses send notes up from the speakers, and mute or pause settles their cones. Commands also flash a small light on the selected stereo. Tap the illustrated equipment for its settings. The free version places its banner below the controls, clear of the hinge.

The folded and unfolded remote share the same saved widget arrangement and favorite inputs.

Touch and hold a control or an empty area until the controls jiggle. Keep your finger down and drag a control. Its neighbors slide aside, and a space opens where it will land. Lift to drop it there. To put Power and Sound mode side by side, tap **Pair with Sound mode** or **Pair with Power** on either control. Tap **Split row** to separate them. You can also drag onto the left or right half of the other control to choose which side it takes. Start on the Volume label or mute key when moving Volume. The rocker keeps its hold-to-adjust gesture.

Hold a dragged control over the page switcher to carry it between **Front page** and **More controls**. You can also tap **+** to add a control or its **−** badge to move it to **More controls**. With VoiceOver, use **Edit** and adjust a control up or down to move it. Reduce Motion keeps the controls steady while editing.

When iPhone Duo shows its side toolbar, tap the pencil to edit or the gear to open Settings. Choose **Rename stereo**, **Customize remote**, or **Ads & purchases** directly in the panel. The **+** button adds a stereo, and **×** closes Settings. While editing the remote, **+** adds a control and the checkmark finishes editing.

A drop saves the layout for this stereo. Release outside the controls to cancel a drag. Tap **Done** or an empty space below the controls to use the remote. While editing, tap the sliders on a panel or open **••• → Choose panel controls** and pick a panel. Select the buttons you want on the remote, then tap **Done**. For example, choose **Tuner → Frequency keypad** to put all ten digits on the tuner panel. Use **Choose favorite inputs** in the same menu to pin sources. Both choices are saved per stereo. You can also undo this editing session or restore the recommended layout.

Panels add rows as you select more controls. If those rows exceed the available space, scroll the front page to reach them. All remaining widgets share one vertically scrollable **More controls** page. Use the footer to switch pages, or swipe up from the front page outside the rocker. At the top of **More controls**, swipe down to return. With VoiceOver, adjust **Remote page**. Tap the receiver portrait and choose **Rename stereo** to name it in Otoha, or **Use default name** to restore its advertised name with the serial suffix trimmed. You can also check the connection, manage saved devices or configure infrared wake on supported models. For an HK 3700 or HK 3770, **Locate the network jack** highlights the Ethernet connection on its rear panel.

## Listening controls

On a Harman Kardon remote, open **More controls** or the remote’s options menu. You can pin **Tuner**, **Sound & speakers** and, on BDS receivers, **Disc controls** to the front page. Tap a control’s heading for its full list. **Playback** and **Receiver menu** also have extra keys on supported models.

On the HK 3700 and 3770, select **FM**, tap **Tuner → Direct entry**, then tap the station digits in order (for 101.5, enter 1, 0, 1, 5). **Speakers A** and **Speakers B** switch the corresponding outputs. On BDS receivers, **Disc controls** includes disc menus, eject and repeat. Later BDS models also offer bass and treble. On Wi-Fi Aura and Aura Plus, **Sound & speakers** includes bass and EQ presets. On the original Wi-Fi Onyx it offers stereo widening.

On iOS 18 or later, open Otoha once with your stereo linked.
In Control Center, touch and hold an empty area, tap **Add a Control**, and search for **Otoha Remote**.
Add **Volume Down**, **Volume Up**, or **Mute** to control the stereo over home Wi-Fi.
Each volume button starts at one receiver step per tap.
To change it, enter Control Center edit mode, tap the volume button, and choose **1 step**, **3 steps**, or **5 steps** under **Steps per tap**.
You can set each button separately.
If a button added before the update doesn’t show **Steps per tap**, remove it and add it again.
For continuous adjustment, tap **Open Volume** and hold the volume rocker on a compatible receiver.

Add **Stereo Power** to switch your linked stereo on or put it in standby.
For a dedicated button, tap it in edit mode and set **Power action** to **Turn On** or **Standby (Off)**.
You can add it twice to keep both commands handy.
Power uses the same Wi-Fi or paired infrared wake options as the remote.

On iOS 17 or later, touch and hold the Lock Screen, choose **Customize**, and tap the widget area below the clock.
Select **Otoha Remote** and add **Stereo Remote**.
The circular widget opens the remote.
The rectangular widget shows the stereo’s name and its supported volume and mute buttons.
Tap the name to open the remote, or **Choose a stereo** to get started.
Unlock your iPhone to use the volume buttons.

Both the Lock Screen widget and Control Center use the last stereo whose remote you opened.
If you removed that stereo and several remain, open a remote to choose a new target.
On Wi-Fi Aura and Onyx, use **Mute** to silence the speaker and **Open Volume** to set a level or unmute.

The following controls describe the HK 3770. Other models use their own source list and supported controls. Wi-Fi Aura and Onyx offer a requested absolute speaker level, discrete mute and unmute, and standby.

- **Volume** moves one step when you tap **−** or **+**. Move the orange grip up for louder or down for quieter, and hold it there to keep adjusting. Push it farther for faster repeats. Return to center or lift your thumb to stop. With VoiceOver, swipe up or down on **Volume rocker** for a single step. On Aura and Onyx, choose a percentage with the rocker or the level slider, then tap **Set** to send it.
- **Harman Volume** defaults to the observed HK 3770 cycle **High → Off → Low → High**. Tap **Sound mode** to cycle once. Use its arrow to select a named mode after syncing. To sync, open **Sound mode options → Match stereo display** and tap the mode shown on the receiver’s display. If your receiver follows a different order, adjust **Mode after Off** before tapping the displayed mode. Otoha remembers the cycle order and last tracked mode for each receiver across app launches and reconnections. Choosing a named mode sends the required number of spaced presses. Sync again if another remote changes the mode or Otoha reports an interrupted press.
- **Phono and TV** are the default quick inputs. Press **More** in the input bank to see the remaining inputs, including CD, Bluetooth, radio, USB/iPod and network sources. An orange light marks the last quick input requested through Otoha. The receiver has no confirmed source readback.
- **Power** offers network wake, standby, and the receiver’s sleep timer. A closed network control port prevents an IP wake. A BroadLink RM mini can wake the receiver from standby with its discrete infrared On command.

## Ads, purchases and friend codes

The free app reserves a footer on the welcome, device selection and remote screens.
Once StoreKit confirms free access and regional consent permits a request, an adaptive banner can appear below **Go ad-free**.
Short viewports use a compact banner when it fits, and the unfolded remote keeps the footer inside its control pane.
The purchase button opens the lifetime offer even when no advertiser fills the footer.
Supported Devices can show a labeled native ad among the results.
Every free installation can receive a full-screen ad on a return from the background after three separate visits with a successful stereo command.
It must already be loaded and can appear at most once in 24 hours.
First launches and volume shortcuts go directly to the app.
After a full-screen ad closes, inline ads can return after 30 seconds.

After the first layout, **Done** opens the free and lifetime purchase choices.
The weekly purchase reminder and **Ads & purchases** in Settings also offer Lifetime Ad-Free.
A verified lifetime purchase, restoration or offer code removes all three ad placements and disables advertising measurement prompts.
The US price is $7.99 once.
Other storefronts show their local price.

### Try it in the iPhone simulator

Open `ios/Otoha.xcodeproj` in Xcode, select the **Otoha** scheme and an iPhone simulator, and press **⌘R**. A fresh install opens **Connect your stereo**. Complete pairing and layout to see **Your remote is ready**. To test only StoreKit without a stereo, open **Setup options → Ads & purchases**. The scheme uses local transactions with no charge.

1. Tap **Remove ads for life** and confirm the displayed price in the Xcode purchase sheet. Settings shows **Lifetime ad-free access is active**.
2. Keep that transaction, open **Ads & purchases → More choices**, and tap **Restore purchases**.
3. To try a friend code, delete the simulator’s **Lifetime Ad-Free** transaction in Xcode under **Debug → StoreKit → Manage Transactions**. Relaunch Otoha and open **Ads & purchases → More choices → Redeem a code**. Choose **Friends and family** and confirm the free offer. [Apple’s guide to testing offer codes](https://developer.apple.com/documentation/storekit/supporting-offer-codes-in-your-app)

### Release setup

The unpublished Otoha app is priced at $0.00. The **Lifetime Ad-Free** non-consumable uses product ID `com.zkatancik.otoha.lifetime_no_ads`, a US base price of $7.99, and Apple’s equivalent storefront prices. The purchase draft includes its English description and review screenshot. Submit the first in-app purchase with the app version when it is ready for review. [App Store Connect purchase record](https://appstoreconnect.apple.com/apps/6841102676/distribution/iaps/6841105332)

Release builds use Otoha’s **Remote footer**, **Returning remote visit** and **Supported devices** AdMob units.
Debug builds use Google’s demo IDs for each format.
The app counts successful visits and records the last full-screen ad impression on the device.
Production impressions depend on app readiness, consent and advertiser demand. [Otoha ad units](https://admob.google.com/v2/apps/9773509580/adunits/list) · [Google’s consent setup](https://developers.google.com/admob/ios/privacy)

### Give someone lifetime ad-free access

Open the **Friends and family** offer in App Store Connect. Choose **Create One-Time Use Codes**, pick an expiry and download the batch. Apple currently issues at least 500 codes per batch. Keep the file private and give one distinct code to each person, including yourself. The first person to redeem a code claims it. The expiry is the deadline to claim it. The recipient keeps ad-free access and can restore it with the same App Store account. [Manage Otoha’s friend codes](https://appstoreconnect.apple.com/apps/6841102676/distribution/iaps/6841105332/offer-codes/4ff54bd9-8907-4453-b3a9-0922cd6efe79)

Apple enables production codes once the app is **Ready for Distribution** and the purchase is **Approved**. Before release, use **Create Sandbox Codes** for sandbox accounts. For local testing, run the **Otoha** scheme in Xcode or run its StoreKit tests with **Product → Test**. [Apple’s offer-code guide](https://developer.apple.com/help/app-store-connect/manage-in-app-purchases/create-offer-codes-for-in-app-purchases/)

## Build and distribution

The iOS target requires iOS 17 or later and builds with Xcode 27.1 or newer. For a computer-free installation, distribute the signed iPhone app through TestFlight or the App Store. See the [internal TestFlight release command](docs/production-diagnostics.md#internal-testflight-releases) for CLI signing, upload, and tester availability checks. This source checkout does not provide a public install link.

The standard build uses Bonjour for supported players and blasters, plus individually addressed discovery for SSDP, eISCP and BroadLink on home networks of up to 1,022 hosts per subnet. Local Network permission is sufficient. Each receiver must identify itself and answer its control connection before the phone saves it. Each phone keeps its own saved stereos and their settings.

For larger networks, receivers that only send multicast announcements, and Global Caché blaster discovery, build with `-xcconfig ios/Multicast.xcconfig`. This enables multicast SSDP, broadcast discovery and Global Caché beacons. Apple must grant the signing team Multicast Networking for that configuration. [Apple’s local networking requirements](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)

See [production diagnostics and patch releases](docs/production-diagnostics.md) for error reporting, incident investigation and App Store updates.

See [receiver protocol notes](docs/receiver.md) for handset framing and known device behavior.

## License

Otoha’s original source code, including its build scripts and tests, is source-available under the [PolyForm Perimeter License 1.0.0](LICENSE). You can build the app for your own stereo, modify it and share fixes under the license. Providing a competing product based on this code requires separate permission. That includes publishing a substitute remote app, whether paid, ad-supported or free.

Otoha reserves rights in its original visual assets, including the app icon, illustrations, 3D models, screenshots and promotional videos. Reuse of those assets requires separate permission unless otherwise permitted by law. The code license grants no trademark rights in the Otoha name or logo.

Third-party materials retain their own licenses. Bundled notices include those for [Instrument Sans](ios/Otoha/Fonts/InstrumentSans-LICENSE.txt), [Barlow Semi Condensed](ios/Otoha/Fonts/BarlowSemiCondensed-LICENSE.txt), [Three.js](ios/Otoha/ModelViewer/Three-LICENSE.txt) and [Draco](ios/Otoha/ModelViewer/Draco-LICENSE.txt).
