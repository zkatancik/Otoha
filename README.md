# Otoha

Otoha turns your iPhone into a Wi-Fi remote for a compatible Harman Kardon receiver or speaker. [Check your stereo model](docs/device-compatibility.md).

![The HK 3770 remote, a half-row placement preview beside Sound mode, and the quick-input picker](design/remote-preview.jpg)

[Watch Playback move to the top of the remote](design/remote-in-use.mp4).

## Get connected

1. Turn on your stereo and connect it to your home router. Use a network cable if the stereo requires one. Join the same home Wi-Fi on your iPhone.
2. Open Otoha. The setup guide marks the front display of an example HK 3770. Choose **Network** to locate its Ethernet jack. Tap **Find my stereo** and allow local network access when prompted.
3. Select your stereo by name and tap **Connect to stereo**. Otoha checks that it answers. On eligible models, choose **Connect an IR blaster** for optional standby wake or **Continue without a blaster**.
4. Your remote opens with the recommended controls ready to arrange. Tap **Done** to start using it.

Otoha remembers your stereo. To switch, open **Remote options (•••) → Settings → Search for devices**, select a device, and tap **Connect to stereo**. If it’s missing, check that it’s on, join the same home Wi-Fi, and allow Otoha under **Settings → Privacy & Security → Local Network** on your iPhone.

## Optional infrared wake

An IR blaster, such as a BroadLink RM mini 3, sends the same infrared signal as your handheld remote. It lets the phone wake a receiver that has dropped off the home network in standby. If Wi-Fi power-on already works for you, choose **Continue without a blaster**. You can add a blaster later under **Power → Infrared wake** on eligible models. [Blaster instructions](docs/infrared-wake.md) · [Standby behavior by model](docs/standby-wake.md)

## Personalize your remote

Touch and hold a control or an empty area to start editing, or tap **Edit**. Movable controls jiggle unless Reduce Motion is on. Drag a front-page control to another control’s position, or tap the two controls in order. A dashed half-row beside Power or Sound mode shows where its partner fits. Tap the outline or drop the partner there. The **+** button lists the controls you can add for this stereo. Tap **−** on a control to send it to **More controls**. While editing that second page, tap a control to bring it to the front.

On the folded iPhone Duo, Edit and the options menu sit below the status indicators on the right. Open the Duo to use the toolbar in the right pane.

Changes save as you go. Tap **Done** to use the remote. While editing, **•••** lets you undo this editing session, restore the recommended layout, or open **Select quick inputs**. You can also hold the Inputs widget to choose up to three sources. Use its upper-right grip to drag it while editing.

The front page fits the current screen and text size. All remaining widgets share one vertically scrollable **More controls** page. Use the footer to switch pages, or swipe up from the front page outside the rocker. At the top of **More controls**, swipe down to return. With VoiceOver, adjust **Remote page**. Tap the receiver portrait and choose **Rename stereo** to name it in Otoha, or **Use default name** to restore its advertised name with the serial suffix trimmed. You can also check the connection, switch stereos or configure infrared wake on supported models. For an HK 3700 or HK 3770, **Locate the network jack** highlights the Ethernet connection on its rear panel.

## Listening controls

On iOS 18 or later, open Otoha once with your stereo linked. In Control Center, touch and hold an empty area, tap **Add a Control**, and search for **Otoha**. Add **Volume Down**, **Volume Up**, or **Mute** to send a command over home Wi-Fi. Each volume tap moves a compatible receiver by one step. **Open Volume** goes straight to the remote’s volume page. On Wi-Fi Aura and Onyx, use **Mute** to silence the speaker and **Open Volume** to set a level or unmute.

The following controls describe the HK 3770. Other models use their own source list and supported controls. Wi-Fi Aura and Onyx offer a requested absolute speaker level, discrete mute and unmute, and standby.

- **Volume** moves one step when you tap **−** or **+**. Move the silver grip up for louder or down for quieter, and hold it there to keep adjusting. Push it farther for faster repeats. Return to center or lift your thumb to stop. With VoiceOver, swipe up or down on **Volume rocker** for a single step. On Aura and Onyx, choose a percentage with the rocker or the level slider, then tap **Set** to send it.
- **Harman Volume** defaults to the observed HK 3770 cycle **High → Off → Low → High**. Open **Sound mode → Sync with receiver** and tap the mode shown on the receiver’s display. If your receiver follows a different order, adjust **Mode after Off** before tapping the displayed mode. Otoha remembers the cycle order and last tracked mode for each receiver across app launches and reconnections. Choosing a named mode sends the required number of spaced presses. Sync again if another remote changes the mode or Otoha reports an interrupted press.
- **Phono and TV** are the default quick inputs. Press **More** in the input bank to see the remaining inputs, including CD, Bluetooth, radio, USB/iPod and network sources. “Last requested” identifies a command sent through Otoha. The receiver has no confirmed source readback.
- **Power** offers network wake, standby, and the receiver’s sleep timer. A closed network control port prevents an IP wake. A BroadLink RM mini can wake the receiver from standby with its discrete infrared On command.

## Build and distribution

The iOS target requires iOS 17 or later and builds with Xcode 27.1 or newer. For a computer-free installation, distribute the signed iPhone app through TestFlight or the App Store. This source checkout does not provide a public install link.

The standard build uses local, individually addressed SSDP discovery requests and BroadLink discovery on home networks of up to 1,022 hosts per subnet. Local Network permission is sufficient. Each receiver must identify itself and answer its control connection before the phone saves it. Each phone keeps its own linked stereo and settings.

For larger networks, receivers that only send multicast announcements, and Global Caché iTach discovery, build with `-xcconfig ios/Multicast.xcconfig`. This enables multicast SSDP, BroadLink broadcast discovery, and iTach beacons. Apple must grant the signing team Multicast Networking for that configuration. [Apple’s local networking requirements](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy)

See [production diagnostics and patch releases](docs/production-diagnostics.md) for error reporting, incident investigation and App Store updates.

See [receiver protocol notes](docs/receiver.md) for handset framing and known device behavior.
