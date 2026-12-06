# Which volume does a renderer control?

Otoha lists 34 UPnP AV and OpenHome products.
A phone can change a streamer's output level while the TV plays through a different input on a downstream amplifier.
A successful SOAP request establishes communication with one service on one player.
Even a matching volume readback describes the level at that service.
The physical effect on the TV path depends on the selected room, input, output mode and wiring. [UPnP RenderingControl, §§2.4.29–30](https://upnp.org/specs/av/UPnP-av-RenderingControl-v1-Service.pdf#page=35) · [OpenHome Volume](https://wiki.openhome.org/wiki/Av:Developer:VolumeService)

## Sonos and IKEA SYMFONISK · 15 captured models

The published S2 service descriptions for all 15 contain player RenderingControl, `GetVolume`, `SetRelativeVolume`, `GetOutputFixed`, `GetMute` and `SetMute`.
Each also advertises AVTransport Play, Pause, Next, Previous and `GetCurrentTransportActions`.
These are device-specific action lists and endpoints.
The recordings span Sonos software versions 63.2–95.0 and contain no room audio or TV-input responses. [Pinned device records](https://github.com/svrooij/sonos-api-docs/tree/ece20b10b007af68df6f10087f855b5d13773720/generator/sonos-docs/data) · [Recorded SOAP arguments](https://sonos.svrooij.io/services/rendering-control)

- **Beam S14 and Amp S16** can receive TV audio via HDMI ARC. **Ray S36 and Playbar S9** use optical TV audio. Select the home theater room to control the volume heard there. [Sonos TV connection requirements](https://support.sonos.com/en-us/article/tv-requirements-for-sonos-home-theater-speakers)
- **Play:1 S1, Play:3 S3, Play:5 S6, One S13/S18, One SL S38, Era 100 S39 and SYMFONISK Bookshelf S21/S33** expose player-volume controls. A bonded surround belongs to a home theater room. A group has its own coordinator and separate group-volume semantics. Otoha addresses the selected renderer. [Surround setup](https://support.sonos.com/en-us/article/add-surround-speakers-to-a-sonos-home-theater) · [Sonos player and group volume](https://docs.sonos.com/docs/volume)
- **Move S17 and Roam S27** also expose the player controls. A portable speaker that has shut down in battery saver needs its power button. [Sonos portable power settings](https://support.sonos.com/en/article/battery-settings-for-portable-sonos-products)

Otoha reads the selected player's Master volume before a rocker press and sends a signed one-point relative adjustment when the level can move.
At 0 or 100, a press farther in the same direction completes without a write.
The returned `NewVolume` must move in the requested direction and a subsequent `GetVolume` must match it.
This accepts a relative step when another remote adjusted the room after the initial read.
If the first readback is stale, Otoha reads once more after 200 ms.
Another controller changing the level between those reads can leave the press unconfirmed.
The observed value is the player’s logical 0–100 level.
A configured Sonos volume limit can reduce the maximum audible output while preserving that scale. [Sonos player volume adjustment](https://docs.sonos.com/reference/playervolume-setrelativevolume-playerid) · [Sonos volume limits](https://support.sonos.com/en-us/article/setting-a-volume-limit-on-sonos-products)
When the output reports fixed volume, Otoha leaves volume adjustment to the amplifier and retains mute when offered.
Legacy UPnP in Sonos Connection Security must be enabled.
For grouped playback, choose the room controlling the queue. [Sonos local connection settings](https://support.sonos.com/en-us/article/adjust-connection-security-settings) · [Sonos fixed volume and mute](https://docs.sonos.com/reference/playervolume-setrelativevolume-playerid) · [Local client implementation](https://github.com/SoCo/SoCo/blob/master/soco/core.py)

## Sony · five owner-tested network renderers

An integration author operated a DLNA controller with **STR-DN2010, SA-NS300, SA-NS310, SA-NS400 and SA-NS410**, including renderer volume during network playback.
Sony documents the receiver’s HDMI ARC and CEC capabilities and describes network audio control as music and party playback.
An STR-DN2010 owner separately reported using Sony's AV remote on iPhone.
Sony Developer World could not identify a matching version of the receiver control API for that model.
The available material supports the UPnP renderer path for music and leaves STR-DN2010 main-amplifier volume on HDMI unconfirmed. [Owner's five-device report](https://community.symcon.de/t/upnp-dlna-for-ips-basics-and-first-how-to/32033) · [STR-DN2010 features](https://www.sony.co.uk/electronics/support/audio-components-receivers-amplifiers/str-dn2010/specifications) · [Sony developer response](https://techforum.developer.sony.com/topic/125/str-dn2010-api)

**SA-NS300 and SA-NS400** require reachable networking for renderer commands.
**SA-NS310 and SA-NS410** distinguish the external Audio In source from network playback and offer a network-standby mode.
No named Sony capture here records an Otoha volume change on the line input.
External Control and controller authorization are relevant to the STR-DN2010. [Sony network audio controls](https://www.sony.com/electronics/support/speakers-wireless-speakers/sa-ns310/articles/00019133) · [SA-NS310/410 manual](https://pro.sony/s3/cms-static-content/operation-manual/4425672211.pdf) · [Sony model and standby evidence](standby-and-command-research.md#upnp-av-and-openhome)

## WiiM · six manufacturer-documented renderers

Each of the six current manuals identifies its device as a DLNA digital media renderer.
The integration author's WiiM client sends the same SOAP Master SetVolume command used by Otoha.
A WiiM Pro owner captured that command and its response.
Linkplay's own SDK uses the HTTP player-volume setter, UPnP Master SetMute and UPnP transport, with transport directed to the group leader when needed.
The two interfaces expose different additional features, including input selection in the HTTP API. [WiiM SOAP implementation](https://github.com/shumatech/wiimplay/blob/ca9507803266b454b9072faa8556ba70f5931817/wiimdev/wiim.go#L159) · [WiiM Pro trace](https://community.openhab.org/t/upnp-binding-already-exposed-and-exception-when-using-wz-wiim-pro/161084) · [Linkplay SDK](https://github.com/Linkplay2020/wiim/blob/f5aee3ce038e1719e038584b0aaf4cd3538a912d/src/wiim/wiim_device.py#L1579) · [WiiM HTTP protocol](https://www.wiimhome.com/pdf/HTTP%20API%20for%20WiiM%20Products.pdf)

- **Mini** accepts analog input and sends audio to another sound system. Use the output device's volume control when the Mini is fixed. [Mini manual](https://www.wiimhome.com/langPdf/en/wiim_mini.pdf)
- **Pro and Pro Plus** have analog and optical inputs. Optical TV audio routed through the WiiM differs from a TV plugged directly into the receiver. Both manuals describe fixed output and an external amplifier's level control. [Pro manual](https://www.wiimhome.com/langPdf/en/wiim_pro.pdf) · [Pro Plus manual](https://www.wiimhome.com/langPdf/en/wiim_pro_plus.pdf)
- **Amp and Ultra** accept HDMI ARC TV audio. The Amp can drive passive speakers and the Ultra feeds another output device. WiiM documents per-input volume memory on the Amp and ARC input behavior on both. Exact SOAP behavior across ARC modes and firmware awaits an owner trace. [Amp manual](https://www.wiimhome.com/langPdf/en/wiim_amp.pdf) · [Ultra manual](https://www.wiimhome.com/langPdf/en/wiim_ultra.pdf) · [ARC behavior](https://faq.wiimhome.com/en/support/solutions/articles/72000637914-introduction-to-wiim-devices-hdmi-arc-behaviors) · [Amp firmware changes](https://wiim.freshdesk.com/en/support/solutions/articles/72000617766-wiim-amp-firmware-release-note)
- **Sound** has built-in amplification and an AUX input. Its manual identifies DLNA playback and the physical analog input independently. [Sound manual](https://www.wiimhome.com/langPdf/en/wiim_sound.pdf)

For a generic renderer Otoha reads the permitted volume range, step and current Master level.
After an absolute adjustment it checks for the requested level, with one extra read if the two values differ.
A renderer still reporting the original level produces an error with input and output-mode guidance.
This catches an acknowledged write with no reported change on any of these players.
A source change between requests and an external amplifier’s actual listening level remain outside that observation. [Native sender](../ios/Otoha/UPnPPlayer.swift)

## Linn and LUMIN · eight OpenHome products

OpenHome Volume controls the product's output, and its advertised VolumeLimit bounds the level.
Versions 2–4 of the Volume service also define a boolean `UnityGain` action.
The OpenHome reference implementation disables volume adjustment for a source with unity gain.
Otoha checks this at setup and again on each volume press, including on products with a secondary UPnP RenderingControl service. [Published v2 service](https://github.com/openhome/ohNetGenerated/blob/22feef5262ed28432783c9bf16bdeb31d4c8bb18/OpenHome/Net/Service/Upnp/OpenHome/Volume2.xml) · [Active source handling](https://github.com/openhome/ohPipeline/blob/f6dddeb3a55a4cbb8eee6980038c337d2fddf38e/OpenHome/Av/VolumeManager.cpp#L460)

OpenHome Playlist controls an on-device queue.
Play can switch to that source and wake a reachable player.
Pause and skip do not imply control of a TV program. [Volume service](https://wiki.openhome.org/wiki/Av:Developer:VolumeService) · [Playlist service](https://wiki.openhome.org/wiki/Av:Developer:PlaylistService) · [Product sources](https://wiki.openhome.org/wiki/Av:Developer:ProductService)

- **Linn Sneaky DS and Akurate DSM** appear in named OpenHome device examples. The Akurate DSM is an integrated network player and preamp with physical inputs. Identity examples alone give no command or physical-volume result on an individual input. [OpenHome examples](https://wiki.openhome.org/wiki/Av:Developer:Eriskay:DeviceService) · [Akurate DSM specifications](https://small.linncdn.com/product-catalogue/documents/Linn_Akurate_DSM_Product_Information.pdf)
- **LUMIN D3, T3X and X2** are network music players with DACs. **U2 MINI, U2 and U2X** are digital transports feeding external DACs. LUMIN documents OpenHome playlist support and a separate UDP command set available from firmware 7.0. Otoha qualifies OpenHome Volume and Playlist independently, so a playlist can work on a fixed-output system. TV audio sent directly to another component has its own volume path. [LUMIN model lineup](https://luminmusic.com/downloads/LUMIN-Family-Brochure-Nov-2025.pdf#page=2) · [LUMIN protocol](https://luminmusic.com/LUMIN-network-control-protocol.pdf) · [U2X output controls](https://luminmusic.com/lumin-u2x.html)

## Verification

The regression fixture connects through IP lookup, links a player, and exercises the remote and Control Center sender.
It switches a linked renderer from music to a simulated TV input that reports an empty transport-action list.
Volume remains usable, Next produces a source-specific failure without sending a skip, and Next works again after switching back.
A fixed-output transition rejects volume and permits independent mute.
A Sonos fixture returns a contradictory `NewVolume`, acknowledges an ignored write, leaves the level unchanged, and delays a readback on a successful adjustment.
The command log checks the adjustment and number of writes, including zero writes at the 0 and 100 endpoints.
A separate renderer acknowledges an absolute volume adjustment while continuing to report its old level.
OpenHome coverage exercises both relative steps, mute, unmute and four playlist actions. [Fixture](../test/native/player_fixture.py) · [App and Control Center checks](../test/native/PlayerCheck.swift)

For each of the 15 Sonos/IKEA captures, the native remote also ran against a local fixture built from that model’s recorded control URLs, service types, description URLs and action names.
The fixture supplied synthetic device nesting, identity, output mode, SOAP responses and TV/music transitions.
The published JSON omits numeric range metadata, so the Sonos tests used the advertised relative-volume action.
All runtime observations in this section are software fixtures.
The 34 named models have the individual evidence identified above.
Listening-room observations of TV, line-in, fixed output, grouped stereo or downstream amplification require a physical configuration or a field capture that includes that source.
