# Receiver controls on TV and music inputs

Checked December 5, 2026.
The four receiver families account for 258 shipping directory labels, including regional and package names.
The model index lists each label and its source, and the earlier command review links individual manuals and receiver captures.
The checks below distinguish a documented wire command, an observed receiver description, a local replay, and the effect on the physical amplifier. [Model index](standby-and-command-research.md#model-index)

## Onkyo TX-8270

Use the receiver's eISCP main-zone master volume on both the TV/TAPE and NET inputs.
The manufacturer's v1.53 workbook, sheet `CMND(MAIN)`, TX-8270 Ethernet column EY, marks `MVLUP`, `MVLDOWN`, `MVLQSTN`, `AMTTG`, `PWR01` and `PWR00` supported.
It marks the separate one-decibel operations `UP1` and `DOWN1` unsupported.
The 2017 receiver-information record reports a main zone with maximum volume 82 and eleven enabled selectors, including TV/TAPE (`20`), CBL/SAT (`01`) and NET (`2B`).
Zone 2 reports maximum volume zero, and the Zone 2 workbook column EO also marks volume steps unsupported.
Otoha sends its main-zone volume operation without changing input.
The workbook's COMMUNICATION sheet describes spontaneous status messages when a setting changes.
When switching sources or setting power, Otoha waits for the requested value if an earlier state arrives first on the connection.
For a rocker press, Otoha reads the starting level with `MVLQSTN` and waits for the level to move in the requested direction or stay at a known endpoint.
An earlier or opposite level can precede the confirming report on the same stream.
The TX-8270 advertises half steps, so its maximum of 82 maps to wire level `A4`.
The TX-NR676 advertises whole steps, so the same maximum maps to `52`.
For a mute toggle, Otoha reads `AMTQSTN` and waits for the opposite state.
A receiver that declines the initial query can still acknowledge a single relative write with a valid status.
That acknowledgment alone cannot establish direction, and an unchanged level at an unreported user cap cannot confirm movement.
The replay injects each ordering into both published model descriptions and checks that Otoha emits each write once. [Volume scaling in the reference controller](https://github.com/mkulesh/onpc/blob/81b55c2dd24b6f288ceb61a9777796e8a233cf7e/app/src/main/java/com/mkulesh/onpc/fragments/AudioControlManager.java#L279-L284)
The published capture has a redacted MAC and contains no recording of a volume change on either input. [Command workbook](https://github.com/mkulesh/onpc/blob/81b55c2dd24b6f288ceb61a9777796e8a233cf7e/doc/ISCP/ISCP_AVR_153.xlsx) · [TX-8270 device record](https://github.com/mkulesh/onpc/blob/81b55c2dd24b6f288ceb61a9777796e8a233cf7e/doc/ISCP/ReceiverInformation/TX-8270.xml)

For the reported TV symptom, check whether the receiver's displayed master level changes and which speakers are producing the sound.
ARC can play TV audio through the receiver's attached speakers.
Audio TV Out and HDMI Standby Through can instead feed the television's speakers.
When the TV owns the audible level, a change to the receiver's master level cannot establish a change to the TV speaker level. [Onkyo TX-8270 HDMI settings](https://support.onkyousa.com/hc/en-us/articles/8274256987284-TX-8270-Harware-Settings)

## Other eISCP receivers

The catalog's 35 Onkyo, seven Integra, 15 Pioneer and one TEAC labels each have a named NRI payload from a receiver.
The native replay presses the app's buttons and checks 2,195 writes against the published main-zone selector lists.
It exercises 683 model/input pairs and records each rocker press against the fixture's selected input.
The three zero-volume descriptions are Onkyo NS-6130, NS-6170 and TEAC NT-503.
The remaining 55 advertise a positive main-zone maximum.
For the 31 labels explicitly covered by the manufacturer's main-command worksheets, the annotated command review identifies the supported power, mute and relative volume operations by exact model.
The remaining device descriptions identify the eISCP family and selectors.
The complete replay found 553 distinct model/command pairs marked supported and one marked conditional (European DAB on the TX-8390).
Another 413 pairs have no entry in the supplied model tables.
The selected input, volume, power and mute states in these tests come from the simulator.
On some older Pioneer models the manufacturer specifies its separate CI text protocol. [Per-model workbook and standby evidence](standby-and-command-research.md#onkyo-integra-pioneer-and-teac-eiscp) · [58 original captures](https://github.com/mkulesh/onpc/tree/81b55c2dd24b6f288ceb61a9777796e8a233cf7e/doc/ISCP/ReceiverInformation) · [Pioneer protocol workbooks](https://github.com/mkulesh/onpc/tree/81b55c2dd24b6f288ceb61a9777796e8a233cf7e/doc/ISCP/PioneerLegacy)

## Yamaha MusicCast

Yamaha's compatibility table contains 101 of the 108 shipping labels.
Yamaha identifies the other seven in its AVENTAGE and network stereo receiver listings.
The same Extended Control interface addresses the main zone on a receiver, an amp or a speaker.
Otoha reads the actual unit's functions, inputs and API version before constructing the remote.
Before writing it checks the identity at the saved address, so a replacement Yamaha cannot receive the press.
Yamaha specifies that the current zone status can temporarily disable volume (bit 0 of `disable_flags`) or mute (bit 1), even when the zone advertises both functions.
The app and Control Center now check those bits at the time of the press, explain an unavailable output control, and resume sending when the output mode permits it.
On API versions before 1.17, the device ID can be absent.
Otoha identifies those units using the documented hardware addresses in system/getNetworkStatus and reads the current main-zone level for a bounded absolute step.
A published capture with 28 main-zone inputs and synthetic modern/legacy MusicCast fixtures exercise parsing and control.
The catalog establishes MusicCast membership for each model, while individual TV inputs, output modes and firmware remain device dependent. [Yamaha compatibility table](https://my.yamaha.com/en/audio/home-audio/explore/musiccast/compatibility.html) · [AVENTAGE receivers](https://usa.yamaha.com/audio/home-audio/products/musiccast/) · [R-N1000A, R-N800A and R-N600A](https://usa.yamaha.com/audio/home-audio/news/2023/yamaha-introduces-six-new-hi-fi-products.html) · [R-N2000A](https://usa.yamaha.com/products/audio_visual/hifi_components/r-n2000a/) · [Yamaha Extended Control specification, zone status](https://forum.iobroker.net/assets/uploads/files/1540_yxc_api_spec_basic.pdf) · [Recorded capabilities](device-compatibility.md)

## Denon and Marantz

The 20 shipping model labels have 22 usable Deviceinfo records.
Otoha rechecks the model and MAC on each write using the device description.
The local receiver interface uses main-zone power on multizone AVRs, master volume and mute, and model-specific input selection over the identified HTTP endpoint on port 80 or 8080.
Main-zone volume also addresses a TV Audio input fed into that amplifier.
The DRA-N4 documents single-system power commands `PWON` and `PWSTANDBY`, and a DRA-N4 owner reports using both via the same HTTP direct-command endpoint.
Otoha now uses these on the compact DRA-N4 and the single-system Marantz M-CR510/610.
A Marantz M-CR510 owner verified standby and recovered network wake after restoring the receiver's network-control setting.
The M-CR610 power mapping is an inference from the related single-system controls and the exact model's status capture. [20 model records and manuals](standby-and-command-research.md#denon-and-marantz-receiver-control) · [D&M DRA-N4 protocol, p. 7](https://static-eu.insales.ru/files/1/3770/2330298/original/DNP-730_DRA-N4_RCD-N9_PROTOCOL_Ver1_0_1.pdf#page=7) · [DRA-N4 owner HTTP commands](https://github.com/bansieau/DRA-N4-API) · [M-CR510 owner's test](https://github.com/home-assistant/core/issues/22102#issuecomment-517494384) · [M-CR610 captured status](https://github.com/ol-iver/denonavr/blob/a8209c44f036661b2ec3e908510464f7904263a2/tests/xml/M-RC610-formMainZone_MainZoneXmlStatus.xml)

On older multizone receivers, the fallback power check reads the explicit main-zone power field before consulting the general power field.
The NR1604 capture includes both fields.
A fixture keeps the chassis powered by Zone 2 while toggling the main zone independently. [NR1604 captured main-zone status](https://github.com/ol-iver/denonavr/blob/a8209c44f036661b2ec3e908510464f7904263a2/tests/xml/NR1604-formMainZone_MainZoneXml.xml)

The Melody models advertise numeric AUX names in Deviceinfo and lettered codes in the matching function-rename response.
For example, the M-CR610's Digital In advertises AUX4 and its control name is AUXD.
Otoha maps analog inputs to AUXB/C and the optical input to AUXD while retaining the saved numeric favorite IDs.
An M-CR610 owner also recorded the SIAUXB, SIAUXC and SIAUXD input events on the physical unit. [M-CR610 serial trace](https://scriptkiller.de/en/a61/computer_electronics/hacking_the_marantz_m-cr610_/)
HTTP direct-command selection is inferred from these model-specific mappings.
The fixture verifies the bytes emitted for the analog and optical inputs, and the archive replay checks the mappings on both M-CR510 data sets and the M-CR610.
An HTTP acknowledgment alone leaves actual input switching unverified. [M-CR510 capture](https://github.com/ol-iver/denonavr/blob/a8209c44f036661b2ec3e908510464f7904263a2/tests/xml/M-CR510-AppCommand-update.xml) · [M-CR610 capture](https://github.com/ol-iver/denonavr/blob/a8209c44f036661b2ec3e908510464f7904263a2/tests/xml/M-RC610-AppCommand-update.xml) · [D&M control commands, p. 7](https://community.symcon.de/uploads/short-url/p4hVmhswD4onoJ6gPrSdZOSeRFH.pdf#page=7)

## Harman Kardon

All 72 shipping Harman labels resolve to five case-sensitive TCP 10025 frames.
The stock handset tables and each receiver family's descriptor or announcement determine the request target and the XML element. [Receiver and retail package identities](device-compatibility.md#products-and-evidence) · [Transport and identification evidence](device-compatibility.md#what-the-network-can-establish)

- **HK 3700/3770** use `POST avr` with an `avr` body. Physical HK 3770 heartbeat and front-panel observations are recorded in the project. A second owner's implementation reports the amplifier level moving independently of the DLNA volume register. The additional AM, Radio and STB selections on the 3770 come from that owner's mapping. [Project observations](receiver.md#checks-on-the-connected-receiver) · [HK 3770 owner's source map](https://github.com/wongy123/harman-kardon-stereo-receiver/blob/cf38559ae2a9034518530d842e096b2ef5584f28/custom_components/hk37xx/const.py)
- **AVR** receivers use `POST AVR` with an `avr` body. Stock AVR 161 firmware accepted two volume steps spaced at 600 ms and lost one of two spaced at 100 ms in an owner's test. Otoha paces handset writes on the non-S 161/1610 and its aliases, including volume rocker and Control Center writes in each process. Heartbeat uses its own read-only path. The 170 silent-heartbeat exception and S-generation differences have separate evidence. [Stock AVR 161 timing observation](https://github.com/delphiki/avr161-custom-fw/blob/6a20d16a0e7e0415a78faeba1f25e15c95e8123d/firmware/re/NOTES.md) · [AVR model exceptions](standby-and-command-research.md#harman-kardon)
- **BDS 275/277/575/577 and their G3 packages** use `POST HK_APP` with a `bds` body. The signed 4.5 app's G3 ControlLayout uses discrete mute and unmute actions. Otoha exposes both on the remote and uses mute-on from Control Center. **Later BDS 235/535/280/580 and S packages** use `POST BDS` with a `bds` body and their own handset table. The same key can have different capitalization between generations. [Signed HK Remote app](https://www.apkmirror.com/apk/harman-consumer-inc/harman-kardon-remote/harman-kardon-remote-4-5-release/harman-kardon-remote-4-5-android-apk-download/) · [BDS 577 owner capture](https://homematic-forum.de/forum/viewtopic.php?t=18971&start=10)
- **Wi-Fi Aura, Aura Plus and original Onyx** use `POST MM` with an `mm` body. These models use a requested absolute speaker level, discrete mute and a standby command. The Aura Plus capture demonstrates this interface on one unit. Bluetooth-only Studio editions have separate hardware. [Aura Plus owner implementation](https://github.com/vakintosh/hk_aura_protocol_analysis) · [Exact Harman model evidence](device-compatibility.md#products-and-evidence)

## Repeating the checks

Run `python3 test/native/conformance.py` on macOS with Xcode to check the pinned captures and manufacturer tables.
Use `--report` with a CSV path for the scope of each model's checks. [Run instructions](control-protocol-audit.md#running-the-hardware-free-checks)
The eISCP replay supplies synthetic MAC and status replies where the published captures omit a MAC.
The Denon/Marantz replay also checks that the six HTML responses are rejected.
The eISCP check records writes to its local receiver simulator. [eISCP fixture](../test/native/iscp_fixture.py) · [Receiver HTTP fixture](../test/native/network_audio.py)
