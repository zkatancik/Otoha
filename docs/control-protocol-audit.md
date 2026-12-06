# Receiver and player control by input

Checked December 5, 2026 against the 476 labels shipped in Supported Devices.
Those labels include regional names, bundles, optional modules and one learned-handset category.
Look up a label in the [model index](standby-and-command-research.md#model-index) for its evidence, then use the family sections below for the commands Otoha sends and the limits of the verification.

## Onkyo TX-8270

Otoha could reach the TX-8270 through either its native receiver interface or an advertised network player.
Its eISCP master-volume commands adjust the main room across receiver inputs.
A UPnP MediaRenderer can expose a separate level for network playback.
Onkyo’s command workbook explicitly includes main-zone `MVLUP` and `MVLDOWN` for this model.
Its published receiver-information response identifies TV/TAPE as selector 20 and NET as 2B. [TX-8270 receiver capture](https://github.com/mkulesh/onpc/blob/81b55c2dd24b6f288ceb61a9777796e8a233cf7e/doc/ISCP/ReceiverInformation/TX-8270.xml) · [Manufacturer command workbook](https://github.com/mkulesh/onpc/blob/81b55c2dd24b6f288ceb61a9777796e8a233cf7e/doc/ISCP/ISCP_AVR_153.xlsx)

The shipped app could link the network renderer when setup received an SSDP description and missed eISCP discovery.
Reopening that saved room or pressing Control Center Volume then used the renderer again.
On the dual-interface fixture, the previous code changed the player register from 60 to 61 and left the TV amplifier at 20.
The corrected path changed the amplifier from 20 to 21 and left the player at 60.
Input transitions and readbacks here are simulated.
The customer's original saved profile, output configuration and firmware are unknown. [Two-interface fixture](../test/native/receiver_routing_fixture.py) · [App and Control Center regression](../test/native/ReceiverRoutingCheck.swift)

When the receiver supplies the loudspeakers, use TV/TAPE for HDMI ARC, the selected digital input for an optical cable, or the HDMI input connected to the cable box.
Compare what the receiver's volume display does on NET and the TV input.
When the TV's own speakers or a Zone 2 amplifier produce the sound, their volume control determines what the listener hears. [Connecting the TV](https://support.onkyousa.com/hc/en-us/articles/8144541746708-TX-8270-Connecting-a-TV) · [TX-8270 audio selection](https://support.onkyousa.com/hc/en-us/articles/8267058345620-TX-8270-Audio-Video-Select) · [HDMI output and standby settings](https://support.onkyousa.com/hc/en-us/articles/8274256987284-TX-8270-Harware-Settings)

## Model coverage

- **258 receiver labels.** The audit covers five Harman XML dialects across 72 labels, Yamaha Extended Control on 108 MusicCast labels, Denon/Marantz receiver HTTP on 20 models, and eISCP on 58 Onkyo, Integra, Pioneer and TEAC models. It records compact-system exceptions, model command tables, readback limits and zone selection. [Receiver evidence and results](receiver-control-audit.md)
- **146 player labels.** The audit covers BluOS HTTP/XML on 73 labels, Bose SoundTouch HTTP on 44, and HEOS TCP on 29. It explains when TV audio passes through the selected output, fixed-volume behavior, group transport, and restrictions on physical sources. [Player evidence and results](player-control-audit.md)
- **34 renderer labels.** The audit covers 26 UPnP AV and eight OpenHome listings, including Sonos, IKEA, Sony, WiiM, LUMIN and Linn. It records individual Sonos service captures, source-specific actions, unity gain and the limits of renderer-volume readback. [Renderer evidence and results](renderer-control-audit.md)
- **38 infrared entries.** The 37 emitter labels and one learned-handset category use the routes below. The model-level research lists product IDs, connector positions, accessory requirements, firmware conditions and which keys Otoha can learn. [Infrared model evidence](infrared-compatibility-research.md)

## Infrared control

Learned Volume Up, Volume Down and Mute replay the original handset through a linked BroadLink, IRKit or Nature Remo.
They control the component at which the emitter is aimed.
The HK 3700/3770 discrete On preset and learned network-receiver wake are separate operations.
Power-only emitters do not provide a general TV-volume remote. [Handset implementation](../ios/Otoha/IRHandset.swift) · [Power and learning fixtures](../test/native/InfraredExpansionCheck.swift)

- **BroadLink, 14 retail labels.** Comparing the native registry with python-broadlink found 53 of 53 product IDs matched the expected ordinary or extended IR packet format, including both variants sold as RM mini 3. Native fixtures exercise local discovery, authentication, capture and replay on both formats. The project previously observed a physical HK 3770 wake through an RM4 mini. [Pinned registry](https://github.com/mjg59/python-broadlink/blob/730853e5faf2cf979596662faf9def2b1f8fee6d/broadlink/__init__.py) · [Local IR implementation](https://github.com/mjg59/python-broadlink/blob/730853e5faf2cf979596662faf9def2b1f8fee6d/broadlink/remote.py) · [Physical wake record](standby-wake.md#verifying-another-unit)
- **IRKit and seven Nature Remo labels.** Both use local HTTP `/messages`. IRKit raw pulses use half-microsecond units, while Remo’s `us` payload uses microseconds. IRKit needs offline-capable firmware. Remo learning must distinguish a new capture from a stale one. The native fixtures check the headers, formats, learning behavior and emitted timings. [IRKit device API](https://getirkit.com/en/) · [Nature local API](https://developer.nature.global/en/) · [Exact Remo model identifiers](infrared-compatibility-research.md#nature-and-global-caché-names)
- **Global Caché, 11 labels.** iTach, Flex and Global Connect IR use the Unified TCP API. GC-100 uses its model-specific IR module. Otoha checks the first emitter connector before sending and expects a matching transmission acknowledgment. Discovery needs the multicast build. The fixtures cover learned wake on module 1 and preset wake on GC-100 modules 2 and 4. [Global Caché Unified TCP API](https://www.globalcache.com/files/docs/api-gc-unifiedtcp.pdf) · [Connector map and evidence](infrared-compatibility-research.md#nature-and-global-caché-names)
- **Tasmota and ESPHome, two labels each.** Their listed hardware requires working IR firmware and the documented setup. Tasmota sends the NEC preset through local HTTP after checking the configured GPIO. ESPHome invokes the configured power button through the local web API. The fixtures cover timing conversion and both supported forms of the ESPHome button URL. [Tasmota IR commands](https://tasmota.github.io/docs/IR-Remote/) · [ESPHome web API](https://esphome.io/web-api/) · [Emitter configuration](infrared-compatibility-research.md#configuring-an-esphome-emitter)

## Verification boundaries

An exact-model capture identifies the protocol and what one firmware reported.
A fixture verifies Otoha's choice of endpoint, bytes, target and response handling under specified conditions.
A physical display or listening observation establishes what actually changed in that installation.
The project's receiver hardware evidence is for the HK 3770, including the recorded native heartbeat and independent renderer readings.
A fresh SSDP search during this sweep did not identify the HK 3770.
For other products, the linked family audits identify which claims come from manufacturer documentation, owner captures, protocol fixtures or inference. [HK 3770 hardware observations](receiver.md#checks-on-the-connected-receiver)

Run `python3 test/native/check.py` from the app repository for the integrated fixture suite.
To include the pinned external capture replays in the same run, point `OTOHA_ISCP_CAPTURES` at onpc's `doc/ISCP/ReceiverInformation`, `OTOHA_DENON_CAPTURES` at denonavr's `tests/xml`, and `OTOHA_SONOS_CAPTURES` at sonos-api-docs' `generator/sonos-docs/data`.
The receiver and renderer reports link the source revisions.
