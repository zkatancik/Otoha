# Player control while listening to TV or music

The shipping directory contains 73 BluOS, 44 SoundTouch and 29 HEOS model labels.
The model references below establish platform membership and configuration requirements.
The command checks use local fixtures with the production Swift senders.
The physical outcome on each of these 146 models is unverified.
[Shipping model directory](supported-devices.md) · [Model-by-model manufacturer references](standby-and-command-research.md#bluos-players)

## BluOS

All 73 entries use the local BluOS HTTP/XML API.
Bonjour advertises the service port with `_musc._tcp` or `_musp._tcp`.
The driver identifies one output using its `/SyncStatus` player identifier and port.
A CI 580, for example, serves four outputs at one address on ports 11000, 11010, 11020 and 11030.
A group member can proxy playback and `/Status` to the primary.
`/Volume?db=1&tell_slaves=0` and its negative counterpart address only the selected output.
The sender reads that player's volume before a step and compares its dB and percentage with the write response, including the remembered gain of a muted output.
It accepts partial steps at configured limits and treats an outward press at 0 or 100 percent as already satisfied.
When the dB reading stays unchanged inside that range, the app reports that the level stayed the same and may be at its configured limit.
When a player returns only percentages, a one-decibel step can round to the same integer, so that reply confirms receipt but cannot establish movement. [BluOS volume response, §3](https://bluesoundprofessional.com/wp-content/uploads/2025/06/BluOS-Custom-Integration-API_v1.7.pdf#page=20)

The suite replays ten recorded BluOS 4.16.6 identity responses through setup for the NAD C 658, the two-zone NAD CI-S2, the PULSE SOUNDBAR+ (P430) and the PULSE FLEX 2i (P125).
Five recorded volume responses from the NAD models exercise zero volume, mute and unchanged settings on the addressed zone.
The owner captured these states separately.
The test supplies the command transitions and online status. [Recordings and provenance](https://github.com/tbaur/homebridge-bluos/tree/a90f1e6d30aeca5c2c1ce228b29322fef70d3e4f/tests/fixtures) · [App replay](../test/native/bluos_captures.py)
A level of −1 identifies fixed output.
BluOS documents volume control for optical, HDMI and other sources connected to the selected player.
A TV connected directly to another component uses the gain control on that audio path. [BluOS API §§1–4, 8](https://bluesoundprofessional.com/wp-content/uploads/2025/06/BluOS-Custom-Integration-API_v1.7.pdf) · [BluOS external inputs](https://support.bluos.net/hc/en-us/articles/360041519713-Connecting-External-Inputs)

- **Bluesound, 32 labels.** PULSE CINEMA P530, CINEMA MINI P431, POWERNODE N331/N330, POWERNODE EDGE N230, NODE ICON N530, NODE N132/N130, NODE X N131 and PULSE SOUNDBAR+ P430 have eARC.
  POWERNODE 2i N225v2 and SOUNDBAR 2i P425 have ARC.
  The N225 label without HDMI is a separate configuration.
  For the other NODE, POWERNODE, PULSE and VAULT models, use the connectors on that generation and the output mode returned by the player.
  The NODE family can lock its output at maximum for an external amplifier or DAC. [Bluesound HDMI models](https://support1.bluesound.com/hc/en-us/articles/14176440004119-Choosing-the-Right-HDMI-Cable-Bluesound-Recommendations-and-Connection-Guide) · [NODE model-by-model audio settings](https://support1.bluesound.com/hc/en-us/articles/4416756684183-How-do-I-manage-the-Audio-Settings-on-Bluesound-NODE) · [Full catalog](supported-devices.md#bluos-music-players)
- **NAD, 21 labels.** The C 389, C 399 and C 3050 entries require MDC2 BluOS-D.
  C 3030S, C 658, C 700/V2, M10/V2/V3, M33/V2 and M66 run the shared API, subject to current input and settings.
  Firmware 4.16.16 addressed M66 volume inconsistencies during Analog Direct input changes.
  M50 and M50.2 are music players in a separate signal chain.
  CI 580/V2, CI 720/V2, CI-S2 and CI-SA2-120 are installation products for which the advertised player and output matter. [BluOS release notes](https://support.bluos.net/hc/en-us/articles/9987422664471-BluOS-4-18-18-and-previous-software-versions) · [NAD M50.2 outputs](https://nadelectronics.com/products/m50-2-digital-music-player) · [BluOS multiport identification](https://bluesoundprofessional.com/wp-content/uploads/2025/06/BluOS-Custom-Integration-API_v1.7.pdf#page=11)
- **Bluesound Professional, nine labels, and Monitor Audio IMS-4.** B100S, B160S, B170S, B400S, BCS300 and BSP125/200/500/1000 use the advertised player control endpoint.
  B400S and IMS-4 each serve four listening zones.
  Use the zone feeding the room's speakers or amplifier. [BluOS release notes](https://support.bluos.net/hc/en-us/articles/9987422664471-BluOS-4-18-18-and-previous-software-versions) · [B400S output specifications](https://www.bluesoundprofessional.com/wp-content/uploads/2019/06/Bluesound-Professional-B400S-Data-Sheet.pdf#page=2) · [IMS-4 specifications](https://www.monitoraudio.com/en/us/product-ranges/streamers-and-amplifiers/ims-4/)
- **PSB Alpha iQ, iQ1 and iQ2, and DALI SOUND HUB.** Link the PSB speaker system's player.
  PSB documents physical TV audio via eARC on iQ1/iQ2.
  The DALI catalog entry requires its NPM-2i module for BluOS.
  DALI's optional HDMI input module is a separate accessory. [PSB iQ1/iQ2](https://www.psbspeakers.com/blogs/news/psb-debuts-the-iq-series-true-all-in-one-streaming-speakers) · [Alpha iQ](https://www.psbspeakers.com/products/alpha-iq-streaming-powered-speakers-with-bluos) · [DALI SOUND HUB manual](https://8572466.fs1.hubspotusercontent-eu1.net/hubfs/8572466/Downloads/Manuals/EQUI/SOUND_HUB_manual_EN.pdf#page=4)
- **Roksan and Cyrus, three labels each.** The Attessa Streaming Amplifier, Caspian 4G Streaming Amplifier and Caspian 4G Streaming Pre-Amplifier have integrated BluOS.
  With Cyrus 40 ST, Classic STREAM and Stream-XR, establish whether the TV audio actually passes through the streamer or enters the separate amplifier.
  A volume acknowledgment from the streamer alone cannot establish a change on another amplifier input. [Roksan Caspian connectivity](https://www.roksan.com/en/us/caspian-series-4g-overview/connectivity/) · [Attessa](https://www.roksan.com/en/us/product-ranges/attessa-series-1g/attessa-streaming-amplifier/) · [40 ST](https://cyrusaudio.com/products/40-st/) · [Classic STREAM](https://cyrusaudio.com/products/classic-stream/) · [Stream-XR](https://cyrusaudio.com/products/stream-xr/)

The BluOS fixture moves a linked player from its queue to a group playing an optical input.
The remote and Control Center can still change its variable output.
Queue navigation checks the current stream URL.
Play accepts a streaming state, and Pause and Mute require the corresponding state in the response.
The fixture also changes the output to fixed while the remote remains open and then replaces the player at its saved address.
The wire log checks that the original player receives no additional write after either change. [BluOS sender](../ios/Otoha/BluOSPlayer.swift) · [Player fixture](../test/native/player_fixture.py) · [Remote and Control Center checks](../test/native/PlayerCheck.swift)

## HEOS

All 29 entries use Denon's local TCP 1255 CLI for player-level control.
Identify the local member of the household with its reported IP or matching serial and address each write by signed player ID.
The source can change on the front panel between pairing and a button press.
Player volume up/down uses `step=1` and checks the echoed PID and step regardless of playback state.
Group members retain their individual variable volume.
Fixed-level output delegates gain to the connected amplifier.
A HEOS Link can be configured separately for external AVR control, including IR or IP.
Direct AVR control is the appropriate route when the TV uses another AVR input. [Denon CLI §§2, 4.2](https://assets.denon.com/documentmaster/us/heos_cli_protocolspecification-version_04062020.pdf) · [HEOS Link external control](https://manuals.denon.com/HEOSLINK/ALL/EN/download.php?filename=%2FHEOSLINK%2FALL%2FEN%2Fpdf%2FHEOSLINK_ALL_EN.pdf#page=42) · [HEOS Link output levels](https://manuals.denon.com/HEOSLink/ALL/EN/DRDZSYxbcncoxc.php)

- **Denon Home and HEOS speakers.** Home 150, 150 NV, 200, 250, 350, 400 and 600, HEOS 1/3/5/7, 5 HS2 and 7 HS2 use the selected player within the household.
  A speaker playing music independently and a TV feeding another room are separate targets. [Denon HEOS lineup](https://www.denon.com/en-us/denon-heos.html) · [Original HEOS 5 identity and other player captures](heos.md#product-evidence)
- **TV audio systems and amplifiers.** Home Amp, Home Sound Bar 550, PMA-900HNE, HEOS Amp/Amp HS2, AVR, Bar, HomeCinema/HomeCinema HS2 and Marantz MODEL M1, 40n and 60n can be addressed as players when the live identity and control probes succeed.
  The type of TV connection depends on the model.
  HomeCinema HS2 and MODEL 40n document HDMI-CEC volume when the TV sends its audio to the unit. [HomeCinema HS2 HDMI settings](https://manuals.denon.com/HEOSHCHS2/ALL/EN/DRDZSYrknjtbnr.php) · [MODEL 40n HDMI settings](https://manuals.marantz.com/MODEL40N/NA/EN/DRDZSYpbitlijz.php) · [Model-specific references](standby-and-command-research.md#heos-players)
- **Distribution and external components.** HEOS Drive and Marantz MODEL M4 need the selected room's PID even when outputs share the chassis address.
  A chassis-wide renderer can inherit a HEOS room only when the household report identifies exactly one local zone.
  An unavailable sibling still counts when resolving the room.
  HEOS Link and Link HS2 feed a separate receiver.
  An older Link record without IP or serial needs additional local identity evidence before a write. [Drive and Link captures](heos.md#product-evidence) · [MODEL M4 zone specifications](https://www.marantz.com/on/demandware.static/-/Library-Sites-marantz_northamerica_shared/default/dw9c7261b6/archive-downloads/Marantz_Infosheet_MODEL_M4.pdf) · [HEOS Link HS2 external control](https://manuals.denon.com/HeoslinkHS2/all/en/OBAOSYrugvdvxs.php)

Denon lists Play and Stop for the physical-input source (ID 1027).
Its transport table also limits Pause or Previous on particular stations.
Otoha reads the selected player's current media before Pause, Next or Previous and can explain a known source restriction before writing.
Other providers and firmware can reject a command through their own CLI result.
The synthetic HEOS Drive fixture changes a zone from a queue to a physical input after pairing, keeps its Control Center volume usable, checks all three disallowed keys, and then exercises grouping and identity rejection. [Denon CLI v1.17 §§1.1, 2.1.3, 4.2.5](https://github.com/mkulesh/onpc/blob/81b55c2dd24b6f288ceb61a9777796e8a233cf7e/doc/Denon/HEOS-CLI-v1.17.pdf) · [HEOS sender](../ios/Otoha/HEOSPlayer.swift) · [Fixture and expected wire commands](../test/native/heos_fixture.py)

## Bose SoundTouch

Bose lists all 44 catalog names for its SoundTouch app.
The control advertisement is `_soundtouch._tcp`, conventionally on TCP 8090.
The separate `_raop._tcp` service advertises AirPlay.
The Web API offers a device-level target volume, mute key, current source and available inputs.
Readiness of `PRODUCT:TV` is a per-unit property.
The source selector sends that pair only when the device lists it as ready. [Bose model and adapter list](https://support.bose.co.uk/article/stjc-speakerht2-download-the-bose-soundtouch-app-for-compatible-products---ka08c000000hgwkaau) · [Bose Web API §§6.2, 12.2–3, 12.12](https://assets.bosecreative.com/m/496577402d128874/original/SoundTouch-Web-API.pdf)

- **14 accessory-dependent systems.** CineMate 120/130/220/520, Lifestyle 135/235/525/535 Series II and III, and VideoWave III 46/55 need Bose's accessory SoundTouch adapter.
  The API and reachable inputs depend on the connected combination. [Bose accessory requirements](https://support.bose.co.uk/article/stjc-speakerht2-download-the-bose-soundtouch-app-for-compatible-products---ka08c000000hgwkaau)
- **16 other home-theater or component systems.** Lifestyle 550/600/650, Lifestyle SoundTouch 135/235/525/535, SoundTouch 120/130/220/520, 300 Soundbar, Soundbar System, Acoustimass 3 II and Stereo JC/JC II are in Bose's list.
  Test for a ready TV input on the actual console or soundbar.
  Bose records firmware fixes to SoundTouch 300 app power and volume control. [Bose model list](https://support.bose.co.uk/article/stjc-speakerht2-download-the-bose-soundtouch-app-for-compatible-products---ka08c000000hgwkaau) · [Bose firmware changes](https://support.bose.com/article/cmsp-stwla-adapterlk-software-and-firmware-versions---ka08c000001bufsaaa?language=en_US)
- **14 speakers, amplifiers and adapters.** SoundTouch 10, 20 and 30 (each 20/30 in original, II and III), Portable/Portable II, SA-4/SA-5, Wave SoundTouch Music System/IV and Wireless Link Adapter expose their own endpoints.
  Wireless Link requires the external sound system to be listening to the input fed by the adapter.
  A TV routed independently to that sound system needs its own amplifier control. [Bose model list](https://support.bose.co.uk/article/stjc-speakerht2-download-the-bose-soundtouch-app-for-compatible-products---ka08c000000hgwkaau) · [Wireless Link connections](https://assets.bose.com/content/dam/Bose_DAM/Web/consumer_electronics/global/accessories/speakers/soundtouch_wireless_link_adapter/pdf/soundtouch_wireless_link_adapter_acc_PDF_ownersguide_ML.pdf)

The fixture issues the same device-targeted volume command on AirPlay and a ready TV input.
Otoha reads back the target volume on the same identified device after each adjustment, allowing one more read when the first still shows the previous setting.
The regression covers an acknowledged TV volume write that the speaker ignored, an update visible on the second read and a physical volume that is still moving toward the target.
Mute also checks the reported mute state after the press and release, including when the speaker acknowledges both and leaves mute unchanged.
An unconfirmed press issues just one write from either the app or Control Center.
It checks both supported power-state endpoint spellings, a disabled HDMI input, an error inside an HTTP-success response and a replaced device ID.
The fixture identifies itself as a Lifestyle 650 and uses synthetic input availability. [SoundTouch sender](../ios/Otoha/SoundTouchPlayer.swift) · [Wire fixture](../test/native/soundtouch_fixture.py)
