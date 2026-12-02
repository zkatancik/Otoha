# Otoha Remote

Remote for Harman Kardon, Yamaha, Denon, Marantz and more.

Otoha Remote controls network stereos, receivers, powered speakers and streamers from an iPhone. It also learns volume, mute and optional power buttons from an original infrared handset through a compatible blaster. Look up your model, available controls, evidence and setup requirements in **Supported devices** in the app or in the [device directory](docs/supported-devices.md) or the [public model list](https://otoharemote.com/devices). The [3D equipment index](design/product-library.md) links each listed device to its portrait, GLB and editable Blender library.

![The same HK 3770 remote on iPhone Duo, unfolded beside the listening room, closed on the cover, and propped in tabletop pose](design/app-store/Otoha-Duo-gallery.jpg)

On iPhone Duo, change the volume from the cover, unfold the phone to see the listening room beside your remote, or prop it on the coffee table with the controls below the fold. [Watch the listening room and cover clips](https://otoharemote.com/#preview). The screenshots and clips show Lifetime Ad-Free, an optional one-time purchase.

## Get connected

1. Turn on your stereo and connect it to your home router. Use a network cable if the stereo requires one. Join the same home Wi-Fi on your iPhone.
2. Open Otoha. The setup guide marks the front display of an example HK 3770. Choose **Network** to locate its Ethernet jack. Tap **Find my stereo** and allow local network access when prompted.
3. Select your stereo by name and tap **Connect to stereo**. Otoha checks that it answers. On eligible models, choose **Connect an IR blaster** for optional standby wake or **Continue without a blaster**.
4. Your remote opens with the recommended controls ready to arrange. Tap **Done** to start using it.

With one saved stereo, Otoha opens its remote directly. With two or more, **Your stereos** opens first. Tap a stereo to use its remote, or tap **Devices** on the remote to return. Open **Settings → Add device** to connect another stereo. Use the minus button beside a saved device to remove its remote from this iPhone. If discovery misses a stereo, choose **Enter a stereo address** and enter the IPv4 address from the stereo’s network settings. Check that it’s on, join the same home Wi-Fi, and allow Otoha Remote under **Settings → Privacy & Security → Local Network** on your iPhone.

## Stereos with an infrared remote

Choose **Teach an infrared remote** on the setup screen, name the stereo, and select a supported learning blaster. Teach Volume Up, Volume Down and Mute. Add Power On and Standby if the handset has separate buttons for them. Point the blaster at the stereo during use. Learned stereos appear alongside network stereos in **Your stereos**. [Infrared setup and blaster compatibility](docs/infrared-wake.md)

## Optional infrared wake

An IR blaster, such as a BroadLink RM mini 3, sends the same infrared signal as your handheld remote. It lets the phone wake a receiver that has dropped off the home network in standby. If Wi-Fi power-on already works for you, choose **Continue without a blaster**. You can add a blaster later under **Power → Infrared wake** on eligible models. [Blaster instructions](docs/infrared-wake.md) · [Standby behavior by model](docs/standby-wake.md)

## Personalize your remote

Open the Duo to see your equipment beside the same remote you use on the cover screen. The remote keeps your volume rocker, favorite inputs, widget order and More controls page. In flat portrait and tabletop layouts, the scene sits above the controls. Select TV to light the screen, Phono to spin the record, or CD to move the tray. Volume presses send notes up from the speakers, and mute or pause settles their cones. Commands also flash a small light on the selected stereo. Tap the illustrated equipment for its settings. The free version places its banner below the controls, clear of the hinge.

The folded and unfolded remote share the same saved widget arrangement and favorite inputs.

Touch and hold a front-page widget until it lifts, then drag it into place and release. Available positions appear as outlines. Release over a full row, or on either side of Power or Sound mode to share a row. Release outside the outlines to cancel. For Volume, start on its label to keep the rocker free for volume adjustments. You can also tap **Edit** or hold an empty area, then tap a widget and its destination. Widgets jiggle unless Reduce Motion is on. Choose a control with **+**, then tap an outline to place it. Tap **−** on a control to send it to **More controls**. Hold a control on that second page and start dragging to choose its position on the front. You can also add it with a tap while editing.

When iPhone Duo shows its side toolbar, tap the pencil to edit or the gear to open Settings. In Settings, **×** closes the panel, **+** adds a stereo, and the gear opens actions such as **Rename stereo** and **Customize remote**. Setup, infrared learning, and purchase options also use the side toolbar. While editing the remote, **+** adds a control and the checkmark finishes editing.

Changes save as you go. Tap **Done** to use the remote. While editing, **•••** lets you undo this editing session, restore the recommended layout, or open **Select quick inputs**. To choose up to three sources directly from Inputs, hold the widget and release in place. Drag during the same hold to move it.

The front page fits the current screen and text size. All remaining widgets share one vertically scrollable **More controls** page. Use the footer to switch pages, or swipe up from the front page outside the rocker. At the top of **More controls**, swipe down to return. With VoiceOver, adjust **Remote page**. Tap the receiver portrait and choose **Rename stereo** to name it in Otoha, or **Use default name** to restore its advertised name with the serial suffix trimmed. You can also check the connection, manage saved devices or configure infrared wake on supported models. For an HK 3700 or HK 3770, **Locate the network jack** highlights the Ethernet connection on its rear panel.

## Listening controls

On iOS 18 or later, open Otoha once with your stereo linked. In Control Center, touch and hold an empty area, tap **Add a Control**, and search for **Otoha Remote**. Add **Volume Down**, **Volume Up**, or **Mute** to send a command over home Wi-Fi. Each volume tap moves a compatible receiver by one step. Control Center uses the last stereo whose remote you opened. **Open Volume** opens its volume page. If you removed that stereo and several remain, open a remote to choose a new target. On Wi-Fi Aura and Onyx, use **Mute** to silence the speaker and **Open Volume** to set a level or unmute.

The following controls describe the HK 3770. Other models use their own source list and supported controls. Wi-Fi Aura and Onyx offer a requested absolute speaker level, discrete mute and unmute, and standby.

- **Volume** moves one step when you tap **−** or **+**. Move the orange grip up for louder or down for quieter, and hold it there to keep adjusting. Push it farther for faster repeats. Return to center or lift your thumb to stop. With VoiceOver, swipe up or down on **Volume rocker** for a single step. On Aura and Onyx, choose a percentage with the rocker or the level slider, then tap **Set** to send it.
- **Harman Volume** defaults to the observed HK 3770 cycle **High → Off → Low → High**. Open **Sound mode → Sync with receiver** and tap the mode shown on the receiver’s display. If your receiver follows a different order, adjust **Mode after Off** before tapping the displayed mode. Otoha remembers the cycle order and last tracked mode for each receiver across app launches and reconnections. Choosing a named mode sends the required number of spaced presses. Sync again if another remote changes the mode or Otoha reports an interrupted press.
- **Phono and TV** are the default quick inputs. Press **More** in the input bank to see the remaining inputs, including CD, Bluetooth, radio, USB/iPod and network sources. An orange light marks the last quick input requested through Otoha. The receiver has no confirmed source readback.
- **Power** offers network wake, standby, and the receiver’s sleep timer. A closed network control port prevents an IP wake. A BroadLink RM mini can wake the receiver from standby with its discrete infrared On command.

## Ads, purchases and friend codes

Connect your first device and tap **Done** on its layout. A sheet on the finished remote lets you continue free with banner ads or remove them for life. Free users choose whether to allow ad measurement in Apple’s permission dialog. A verified lifetime purchase, restoration, or friend code disables ad requests and advertising measurement prompts. **More choices** contains code redemption and purchase restoration. On ordinary visits, **Go ad-free** appears in the banner space for five seconds, then fades to the partner ad when one is available. Tap it for purchase options or close it early. Once seven days have passed since the last purchase sheet, the larger choice appears on the next eligible visit. Choosing **Continue free with ads** goes straight back to the remote and its regular ad space. You can revisit **Ads & purchases** in remote Settings or open it yourself from **Setup options** before linking a device. The US price is $7.99 once. Other storefronts show their local price.

### Try it in the iPhone simulator

Open `ios/Otoha.xcodeproj` in Xcode, select the **Otoha** scheme and an iPhone simulator, and press **⌘R**. A fresh install opens **Connect your stereo**. Complete pairing and layout to see **Your remote is ready**. To test only StoreKit without a stereo, open **Setup options → Ads & purchases**. The scheme uses local transactions with no charge.

1. Tap **Remove ads for life** and confirm the displayed price in the Xcode purchase sheet. Settings shows **Lifetime ad-free access is active**.
2. Keep that transaction, open **Ads & purchases → More choices**, and tap **Restore purchases**.
3. To try a friend code, delete the simulator’s **Lifetime Ad-Free** transaction in Xcode under **Debug → StoreKit → Manage Transactions**. Relaunch Otoha and open **Ads & purchases → More choices → Redeem a code**. Choose **Friends and family** and confirm the free offer. [Apple’s guide to testing offer codes](https://developer.apple.com/documentation/storekit/supporting-offer-codes-in-your-app)

### Release setup

The unpublished Otoha app is priced at $0.00. The **Lifetime Ad-Free** non-consumable uses product ID `com.zkatancik.otoha.lifetime_no_ads`, a US base price of $7.99, and Apple’s equivalent storefront prices. The purchase draft includes its English description and review screenshot. Submit the first in-app purchase with the app version when it is ready for review. [App Store Connect purchase record](https://appstoreconnect.apple.com/apps/6841102676/distribution/iaps/6841105332)

Release builds use Otoha’s AdMob **Remote footer** banner. Debug builds use Google’s fixed-banner test IDs. To enable production ad serving, complete the publisher payment profile, link the public App Store listing when available, and add Otoha’s public privacy policy URL to the saved European consent draft before publishing it. Complete applicable regional messages and App Store privacy disclosures. [Otoha ad units](https://admob.google.com/v2/apps/9773509580/adunits/list) · [Google’s consent setup](https://developers.google.com/admob/ios/privacy)

### Give someone lifetime ad-free access

Open the **Friends and family** offer in App Store Connect. Choose **Create One-Time Use Codes**, pick an expiry and download the batch. Apple currently issues at least 500 codes per batch. Keep the file private and give one distinct code to each person, including yourself. The first person to redeem a code claims it. The expiry is the deadline to claim it. The recipient keeps ad-free access and can restore it with the same App Store account. [Manage Otoha’s friend codes](https://appstoreconnect.apple.com/apps/6841102676/distribution/iaps/6841105332/offer-codes/4ff54bd9-8907-4453-b3a9-0922cd6efe79)

Apple enables production codes once the app is **Ready for Distribution** and the purchase is **Approved**. Before release, use **Create Sandbox Codes** for sandbox accounts. For local testing, run the **Otoha** scheme in Xcode or run its StoreKit tests with **Product → Test**. [Apple’s offer-code guide](https://developer.apple.com/help/app-store-connect/manage-in-app-purchases/create-offer-codes-for-in-app-purchases/)

## Build and distribution

The iOS target requires iOS 17 or later and builds with Xcode 27.1 or newer. For a computer-free installation, distribute the signed iPhone app through TestFlight or the App Store. This source checkout does not provide a public install link.

The standard build uses Bonjour for supported players and blasters, plus individually addressed discovery for SSDP, eISCP and BroadLink on home networks of up to 1,022 hosts per subnet. Local Network permission is sufficient. Each receiver must identify itself and answer its control connection before the phone saves it. Each phone keeps its own saved stereos and their settings.

For larger networks, receivers that only send multicast announcements, and Global Caché blaster discovery, build with `-xcconfig ios/Multicast.xcconfig`. This enables multicast SSDP, broadcast discovery and Global Caché beacons. Apple must grant the signing team Multicast Networking for that configuration. [Apple’s local networking requirements](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)

See [production diagnostics and patch releases](docs/production-diagnostics.md) for error reporting, incident investigation and App Store updates.

See [receiver protocol notes](docs/receiver.md) for handset framing and known device behavior.

## License

Otoha’s original source code, including its build scripts and tests, is source-available under the [PolyForm Perimeter License 1.0.0](LICENSE). You can build the app for your own stereo, modify it and share fixes under the license. Providing a competing product based on this code requires separate permission. That includes publishing a substitute remote app, whether paid, ad-supported or free.

Otoha reserves rights in its original visual assets, including the app icon, illustrations, 3D models, screenshots and promotional videos. Reuse of those assets requires separate permission unless otherwise permitted by law. The code license grants no trademark rights in the Otoha name or logo.

Third-party materials retain their own licenses. Bundled notices include those for [Instrument Sans](ios/Otoha/Fonts/InstrumentSans-LICENSE.txt), [Barlow Semi Condensed](ios/Otoha/Fonts/BarlowSemiCondensed-LICENSE.txt), [Three.js](ios/Otoha/ModelViewer/Three-LICENSE.txt) and [Draco](ios/Otoha/ModelViewer/Draco-LICENSE.txt).
